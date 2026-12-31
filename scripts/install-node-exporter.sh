#!/usr/bin/env bash
# Install node_exporter as a systemd service. Run this on the machine to monitor.
# Running it again upgrades or reconfigures the existing install.
set -euo pipefail

version=""
port=9100
allow=""
uninstall=0

usage() {
  cat <<'EOF'
Usage: sudo bash install-node-exporter.sh [options]
  --version X.Y.Z     node_exporter version, or "latest". Without this option the script
                      asks; when there is no terminal to ask on, it installs the latest
  --port N            port to listen on (default 9100)
  --allow-from IP     IP (or CIDR) of the monitoring machine, the one running Prometheus,
                      not of this server. Adds a ufw/firewalld rule that lets it reach
                      the port. Needs an active firewall; existing rules are kept
  --uninstall         remove node_exporter (firewall rules are kept)
EOF
}
die() { echo "Error: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case $1 in
    --uninstall) uninstall=1; shift; continue ;;
    -h|--help) usage; exit 0 ;;
  esac
  [[ $# -ge 2 ]] || die "unknown option or missing value: $1"
  case $1 in
    --version) version=${2#v} ;;
    --port) port=$2 ;;
    --allow-from) allow=$2 ;;
    *) die "unknown option $1" ;;
  esac
  shift 2
done

check_version() { [[ $version == latest || $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must be \"latest\" or look like 1.13.1"; }
[[ -z $version ]] || check_version
[[ $port =~ ^[0-9]+$ ]] || die "port must be a number"
[[ -z $allow || $allow =~ ^[0-9./]+$ ]] || die "--allow-from must be an IPv4 address or CIDR"
[[ $(uname -s) == Linux ]] || die "this script supports Linux only"
[[ $EUID -eq 0 ]] || die "run as root, for example with sudo"
[[ -d /run/systemd/system ]] || die "systemd is required"

if (( uninstall )); then
  systemctl disable --now node_exporter 2>/dev/null || true
  rm -f /etc/systemd/system/node_exporter.service /usr/local/bin/node_exporter
  systemctl daemon-reload
  if id node_exporter >/dev/null 2>&1; then userdel node_exporter; fi
  echo "node_exporter removed."
  exit 0
fi

case $(uname -m) in
  x86_64) arch=amd64 ;;
  aarch64|arm64) arch=arm64 ;;
  armv7l) arch=armv7 ;;
  armv6l) arch=armv6 ;;
  *) die "unsupported CPU: $(uname -m)" ;;
esac

if command -v curl >/dev/null; then
  fetch() { curl -fsSL --retry 3 -o "$2" "$1"; }
elif command -v wget >/dev/null; then
  fetch() { wget -q -O "$2" "$1"; }
else
  die "curl or wget is required"
fi

if [[ -z $version && -t 0 ]]; then
  read -rp "node_exporter version to install (Enter = latest): " version
  version=${version#v}
fi
version=${version:-latest}
check_version

tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
releases=https://github.com/prometheus/node_exporter/releases
if [[ $version == latest ]]; then
  # The checksum list of the latest release names the version in every file name.
  fetch "$releases/latest/download/sha256sums.txt" "$tmp/latest.txt" || die "could not look up the latest version"
  version=$(sed -n 's/.* node_exporter-\([0-9.]*\)\.linux-amd64\.tar\.gz$/\1/p' "$tmp/latest.txt")
  [[ -n $version ]] || die "could not look up the latest version"
fi
name=node_exporter-$version.linux-$arch
url=$releases/download/v$version

echo "Downloading node_exporter $version ($arch) ..."
fetch "$url/$name.tar.gz" "$tmp/$name.tar.gz" || die "could not download version $version. Does it exist? See $releases"
fetch "$url/sha256sums.txt" "$tmp/sha256sums.txt"
(cd "$tmp" && grep " $name.tar.gz\$" sha256sums.txt | sha256sum -c --quiet -) || die "checksum mismatch, nothing was installed"
tar -xzf "$tmp/$name.tar.gz" -C "$tmp"

id node_exporter >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin node_exporter
install -m 0755 "$tmp/$name/node_exporter" /usr/local/bin/node_exporter

cat > /etc/systemd/system/node_exporter.service <<EOF
[Unit]
Description=Prometheus Node Exporter
After=network-online.target
Wants=network-online.target

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter --web.listen-address=:$port
Restart=on-failure
RestartSec=5
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=read-only

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --quiet node_exporter
systemctl restart node_exporter

if [[ -n $allow ]]; then
  if command -v ufw >/dev/null && [[ $(ufw status) == *"Status: active"* ]]; then
    ufw allow from "$allow" to any port "$port" proto tcp
  elif command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
    rule="rule family=ipv4 source address=$allow port port=$port protocol=tcp accept"
    firewall-cmd --quiet --permanent --add-rich-rule="$rule"
    firewall-cmd --quiet --add-rich-rule="$rule"
  else
    echo "Warning: no active ufw or firewalld, so --allow-from changed nothing. Anyone who can reach this machine can read port $port." >&2
  fi
fi

for _ in 1 2 3 4 5 6 7 8 9 10; do
  if systemctl is-active --quiet node_exporter && fetch "http://127.0.0.1:$port/metrics" /dev/null 2>/dev/null; then
    echo "node_exporter $version is running on port $port."
    exit 0
  fi
  sleep 1
done
journalctl -u node_exporter -n 20 --no-pager >&2 || true
die "node_exporter did not start"
