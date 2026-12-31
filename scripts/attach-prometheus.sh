#!/usr/bin/env bash
# Let scripts/node.sh manage nodes on a Prometheus that is already installed on this
# machine and loads its jobs from scrape_configs/*.yml. Run once, on that machine.
# It only adds files; prometheus.yml and the existing jobs are not touched.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
die() { echo "Error: $*" >&2; exit 1; }

case ${1:-} in
  -h|--help) echo "Usage: sudo bash attach-prometheus.sh [config directory, default /etc/prometheus]"; exit 0 ;;
esac
dir=${1:-/etc/prometheus}
dir=${dir%/}
main=$dir/prometheus.yml
job=$dir/scrape_configs/node-exporter-managed.yml
targets=$dir/files_sd/node-exporter

[[ $dir == /* ]] || die "the config directory must be an absolute path"
[[ $EUID -eq 0 ]] || die "run as root, for example with sudo"
[[ -f $main ]] || die "$main does not exist"
command -v promtool >/dev/null || die "promtool is required to check the config before reloading"
systemctl is-active --quiet prometheus || die "the systemd service 'prometheus' is not running"
if ! grep -Eq '^[^#]*scrape_configs/\*\.yml' "$main"; then
  die "$main does not load scrape_configs/*.yml. Add these lines to it, then run this again:
scrape_config_files:
  - scrape_configs/*.yml"
fi
promtool check config "$main" >/dev/null || die "the current config already has errors (above), nothing was changed"

if [[ -e $job ]]; then
  echo "$job already exists, keeping it."
else
  mkdir -p "$targets"
  chmod 755 "$dir/files_sd" "$targets"
  cat > "$job" <<EOF
# Created by Monitor-Node-Exporter. Nodes are the files in $targets,
# managed with scripts/node.sh. Adding or removing one needs no reload.
scrape_configs:
  - job_name: node-exporter-managed
    file_sd_configs:
      - files: ["$targets/*.yml"]
        refresh_interval: 15s
    relabel_configs:
      # The dashboards and alert rules of this repo look for job="node".
      - target_label: job
        replacement: node
EOF
  chmod 644 "$job"
  if ! promtool check config "$main" >/dev/null; then
    mv "$job" "$job.failed"
    die "Prometheus rejects the new job (above). It was set aside as $job.failed and Prometheus was not reloaded"
  fi
  if [[ $(systemctl show -p CanReload --value prometheus) == yes ]]; then
    systemctl reload prometheus
  else
    systemctl kill -s HUP --kill-who=main prometheus
  fi
  sleep 2
  systemctl is-active --quiet prometheus || die "prometheus stopped after the reload, see: journalctl -u prometheus -n 50"
fi

echo "$targets" > "$root/.targets-dir"
echo "Done. scripts/node.sh now manages the nodes in $targets"
echo "Next: ./scripts/node.sh add <name> <ip>"
