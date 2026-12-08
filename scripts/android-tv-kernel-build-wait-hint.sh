#!/usr/bin/env bash
# Print recommended AwaitShell block_until_ms for Baikal kernel Docker builds.
# Usage:
#   bash scripts/android-tv-kernel-build-wait-hint.sh           # cold FAST=0 (default)
#   bash scripts/android-tv-kernel-build-wait-hint.sh --fast1   # incremental
#   bash scripts/android-tv-kernel-build-wait-hint.sh --json    # raw predict object
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/atv-kernel-timing.sh
source "$ROOT/scripts/lib/atv-kernel-timing.sh"

MODE=fast0
RAW=0
for arg in "$@"; do
	case "$arg" in
	--fast0 | -0 | cold) MODE=fast0 ;;
	--fast1 | -1 | incremental) MODE=fast1 ;;
	--json) RAW=1 ;;
	-h | --help)
		sed -n '2,8p' "$0"
		exit 0
		;;
	*)
		echo "Unknown arg: $arg" >&2
		exit 2
		;;
	esac
done

if [[ "$RAW" == 1 ]]; then
	python3 - "$ROOT/docs/KERNEL-BUILD-TIMING.json" "$MODE" <<'PY'
import json, sys
from pathlib import Path
path, mode = Path(sys.argv[1]), sys.argv[2]
key = "cold_fast0" if mode == "fast0" else "incremental_fast1"
d = json.loads(path.read_text())
print(json.dumps(d.get("predict", {}).get(key, {}), indent=2))
PY
	exit 0
fi

atv_kernel_timing_wait_hint "$ROOT" "$MODE"
echo
echo "Agent: start kernel build with block_until_ms=0, then AwaitShell with printed block_until_ms + poll_pattern."
