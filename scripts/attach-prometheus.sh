#!/usr/bin/env bash
# Let scripts/node.sh manage nodes on a Prometheus that is already installed on this
# machine and loads its jobs from scrape_configs/*.yml. Run once, on that machine.
# prometheus.yml and the existing jobs are not touched.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/prometheus-lib.sh
source "$root/scripts/prometheus-lib.sh"
die() { echo "Error: $*" >&2; exit 1; }

case ${1:-} in
  -h|--help) echo "Usage: sudo bash attach-prometheus.sh [config directory, default /etc/prometheus]"; exit 0 ;;
esac
dir=${1:-/etc/prometheus}
dir=${dir%/}
main=$dir/prometheus.yml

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
check_config "$dir" || die "the current config already has errors (above), nothing was changed"

# Earlier versions kept every node in one shared job. Give each its own job instead.
old_job=$dir/scrape_configs/node-exporter-managed.yml
old_targets=$dir/files_sd/node-exporter
if [[ -f $old_job ]]; then
  created=()
  for old in "$old_targets"/*.yml; do
    [[ -f $old ]] || continue
    name=$(basename "$old" .yml)
    new=$dir/scrape_configs/Node-Exporter-$name.yml
    [[ ! -e $new ]] || continue
    write_job "$new" "$name" \
      "$(sed -n 's/.*targets: \["\(.*\)"\].*/\1/p' "$old")" \
      "$(sed -n 's/.*group: "\(.*\)".*/\1/p' "$old")"
    created+=("$new")
    echo "Moving $name to its own job, Node-Exporter-$name"
  done
  mv "$old_job" "$old_job.off"
  if ! check_config "$dir"; then
    mv "$old_job.off" "$old_job"
    for new in "${created[@]}"; do mv "$new" "$new.failed"; done
    die "Prometheus rejects the new jobs (above). The old setup was put back and Prometheus was not reloaded"
  fi
  reload_prometheus || die "prometheus stopped after the reload, see: journalctl -u prometheus -n 50"
fi

echo "$dir" > "$root/.prometheus-dir"
echo "Done. scripts/node.sh now manages the Node-Exporter-*.yml files in $dir/scrape_configs"
echo "Next: bash $root/scripts/node.sh add"
