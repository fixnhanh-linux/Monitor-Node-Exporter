#!/usr/bin/env bash
# Add, remove and list the machines Prometheus watches.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
targets=$root/prometheus/targets
# Written by attach-prometheus.sh when an existing Prometheus is used instead of Docker.
if [[ -f $root/.targets-dir ]]; then targets=$(< "$root/.targets-dir"); fi

usage() {
  cat <<'EOF'
Usage:
  node.sh add                 asks for the name, address, port and group
  node.sh add <name> <ip|host> [--port 9100] [--group default] [--ssh user[@host]] [--ssh-port 22] [--version latest] [--allow-from ip]
  node.sh remove <name>
  node.sh list

  --ssh         also install node_exporter on the machine over SSH (needs root or sudo there)
  --version     with --ssh: node_exporter version to install, for example 1.13.1 (default latest)
  --allow-from  with --ssh: IP of this monitoring machine, not of the server being added.
                Adds a rule to the server's active ufw/firewalld that lets it reach the port

Examples:
  node.sh add web-01 192.168.1.10
  node.sh add web-01 192.168.1.10 --group production --ssh root --allow-from 192.168.1.5
EOF
}
die() { echo "Error: $*" >&2; exit 1; }
check_name() { [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "name '$1' may only contain letters, digits, dot, dash and underscore"; }

ask_and_add() {
  local name host port group
  read -rp "Name (your choice, no spaces, e.g. web-01): " name
  check_name "$name"
  read -rp "IP or host name: " host
  read -rp "Port (Enter = 9100): " port
  read -rp "Group (Enter = default): " group
  add "$name" "$host" --port "${port:-9100}" --group "${group:-default}"
}

add() {
  if [[ $# -eq 0 && -t 0 ]]; then ask_and_add; return; fi
  [[ $# -ge 2 ]] || { usage >&2; exit 1; }
  local name=$1 host=$2 port=9100 group=default ssh_to="" ssh_port=22 version="" allow=""
  shift 2
  while [[ $# -gt 0 ]]; do
    [[ $# -ge 2 ]] || die "$1 needs a value"
    case $1 in
      --port) port=$2 ;;
      --group) group=$2 ;;
      --ssh) ssh_to=$2 ;;
      --ssh-port) ssh_port=$2 ;;
      --version) version=${2#v} ;;
      --allow-from) allow=$2 ;;
      *) die "unknown option $1" ;;
    esac
    shift 2
  done
  check_name "$name"
  [[ $host =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "'$host' is not an IPv4 address or host name"
  [[ $port =~ ^[0-9]+$ ]] || die "port must be a number"
  [[ $group =~ ^[A-Za-z0-9._-]+$ ]] || die "group '$group' may only contain letters, digits, dot, dash and underscore"
  [[ -z $allow || $allow =~ ^[0-9./]+$ ]] || die "--allow-from must be an IPv4 address or CIDR"
  [[ -z $version || $version == latest || $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "--version must be latest or look like 1.13.1"
  [[ -z $version || -n $ssh_to ]] || die "--version only works together with --ssh"
  [[ -z $allow || -n $ssh_to ]] || die "--allow-from only works together with --ssh"

  if [[ -n $ssh_to ]]; then
    [[ $ssh_to == *@* ]] || ssh_to=$ssh_to@$host
    local args="--port $port --version ${version:-latest}" remote
    [[ -z $allow ]] || args+=" --allow-from $allow"
    echo "Installing node_exporter on $ssh_to ..."
    # Copy first, then run with a terminal, so sudo is able to ask for a password.
    # shellcheck disable=SC2016  # expanded on the remote machine
    remote=$(ssh -p "$ssh_port" "$ssh_to" 'f=$(mktemp) && cat > "$f" && echo "$f"' \
      < "$root/scripts/install-node-exporter.sh")
    [[ $remote =~ ^/[A-Za-z0-9/._-]+$ ]] || die "could not copy the installer to $ssh_to"
    ssh -t -p "$ssh_port" "$ssh_to" \
      "if [ \$(id -u) = 0 ]; then bash $remote $args; else sudo bash $remote $args; fi"
  fi

  mkdir -p "$targets"
  [[ -w $targets ]] || die "cannot write to $targets, run this with sudo"
  cat > "$targets/$name.yml" <<EOF
- targets: ["$host:$port"]
  labels:
    node: "$name"
    group: "$group"
EOF
  echo "Added $name ($host:$port, group $group). Prometheus picks it up within about 30 seconds."

  if ! curl -fsS -m 5 -o /dev/null "http://$host:$port/metrics" 2>/dev/null; then
    echo "Warning: http://$host:$port/metrics does not answer from here. Check that node_exporter runs and the firewall allows this machine." >&2
  fi
}

remove() {
  [[ $# -eq 1 ]] || { usage >&2; exit 1; }
  check_name "$1"
  local file=$targets/$1.yml
  [[ -f $file ]] || die "no node named '$1'"
  # Prometheus only reads *.yml, so renaming is enough, and it can be undone.
  mv -f "$file" "$file.removed"
  echo "Removed $1 (kept as $file.removed). node_exporter still runs on the machine itself."
}

list() {
  local file found=0
  for file in "$targets"/*.yml; do
    [[ -f $file ]] || continue
    (( found )) || printf '%-24s %-28s %s\n' NAME ADDRESS GROUP
    found=1
    printf '%-24s %-28s %s\n' "$(basename "$file" .yml)" \
      "$(sed -n 's/.*targets: \["\(.*\)"\].*/\1/p' "$file")" \
      "$(sed -n 's/.*group: "\(.*\)".*/\1/p' "$file")"
  done
  (( found )) || echo "No nodes yet. Add one with: node.sh add <name> <ip>"
}

case ${1:-} in
  add) shift; add "$@" ;;
  remove) shift; remove "$@" ;;
  list) list ;;
  -h|--help|help) usage ;;
  *) usage >&2; exit 1 ;;
esac
