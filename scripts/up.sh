#!/usr/bin/env bash
# Start (or update) Prometheus + Grafana on this machine.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

docker compose version >/dev/null 2>&1 || { echo "Docker with the compose plugin is required: https://docs.docker.com/engine/install/" >&2; exit 1; }
docker info >/dev/null 2>&1 || { echo "Cannot talk to Docker. Is it running, and may this user use it?" >&2; exit 1; }

if [[ ! -f .env ]]; then
  password=$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')
  (umask 077; sed "s/^GRAFANA_PASSWORD=.*/GRAFANA_PASSWORD=$password/" .env.example > .env)
  echo "Created .env with a random Grafana password."
fi

docker compose up -d --wait

port=$(docker compose port grafana 3000 | sed 's/.*://')
echo
echo "Grafana:  http://localhost:$port   (user and password are in .env)"
echo "Next:     ./scripts/node.sh add <name> <ip>"
