#!/usr/bin/env bash
# 検査。テストの一覧は tests/checklist.txt、実行は scripts/run_checks.py（check.ps1 と同じ）。
#   全体検査：bash scripts/check.sh
#   簡易検査：bash scripts/check.sh --quick [--since <版>]
set -euo pipefail
test -n "${GCW_DESIGN_DOCUMENT:-}" && test -f "$GCW_DESIGN_DOCUMENT" || {
    echo 'GCW_DESIGN_DOCUMENT must point to the current design document.' >&2
    exit 1
}
cd "$(dirname "$0")/.."
python tests/test_client_processes.py
python scripts/run_checks.py "$@"
