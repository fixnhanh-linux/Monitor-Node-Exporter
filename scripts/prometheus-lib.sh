# shellcheck shell=bash
# Shared by node.sh and attach-prometheus.sh, for a Prometheus installed on this machine.

# write_job <file> <name> <host:port> <group>
write_job() {
  cat > "$1" <<EOF
# Managed by Monitor-Node-Exporter (scripts/node.sh)
scrape_configs:
  - job_name: "Node-Exporter-$2"
    static_configs:
      - targets: ["$3"]
        labels:
          # The dashboards and alert rules of this repo look for job="node".
          job: "node"
          node: "$2"
          group: "$4"
EOF
  chmod 644 "$1"
}

# check_config <config directory>: prints promtool's errors, if any
check_config() { promtool check config "$1/prometheus.yml" >/dev/null; }

reload_prometheus() {
  systemctl kill -s HUP --kill-who=main prometheus
  sleep 1
  systemctl is-active --quiet prometheus
}
