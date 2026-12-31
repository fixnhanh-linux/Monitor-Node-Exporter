#!/usr/bin/env bash
# Download a dashboard from grafana.com into dashboards/<folder>/.
# Example: ./scripts/add-dashboard.sh 1860            (Node Exporter Full)
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
id=${1:-} folder=${2:-community}

[[ $id =~ ^[0-9]+$ ]] || { echo "Usage: add-dashboard.sh <grafana.com id> [folder]" >&2; exit 1; }
[[ $folder =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "Error: invalid folder name '$folder'" >&2; exit 1; }

json=$(curl -fsSL "https://grafana.com/api/dashboards/$id/revisions/latest/download")

# Files loaded from disk skip Grafana's import dialog, so fill in the data source here.
mkdir -p "$root/dashboards/$folder"
sed -E 's/\$\{DS_[A-Za-z0-9_-]+\}/prometheus/g' <<< "$json" > "$root/dashboards/$folder/$id.json"
echo "Saved dashboards/$folder/$id.json. Grafana loads it within about 15 seconds."
