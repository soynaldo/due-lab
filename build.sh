#!/usr/bin/env bash
set -euo pipefail
PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec systemd-run --user --scope --quiet -p MemoryMax=2G -p MemorySwapMax=0 python3 "$PROJECT_DIR/scripts/workflow.py" fit --project "$PROJECT_DIR" "$@"
