#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_common.sh"
docker compose down -v --remove-orphans
docker compose up -d --wait
echo "Lab reset: http://${DEMO_BIND}:3000"
