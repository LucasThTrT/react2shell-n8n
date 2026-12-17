# Sourced by the other scripts: move to the lab folder and load .env if present.
LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$LAB_DIR"
if [ -f .env ]; then set -a; . ./.env; set +a; fi
DEMO_BIND="${DEMO_BIND:-127.0.0.1}"
