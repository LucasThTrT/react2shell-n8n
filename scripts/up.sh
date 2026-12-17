#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_common.sh"
docker compose up -d --wait
echo "Lab is up: http://${DEMO_BIND}:3000"
