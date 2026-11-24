#!/usr/bin/env bash
# Tail + poll an in-progress kernel log, or start a live kernel build.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOG="${1:-$ROOT/tmp/android-tv-kernel-build.log}"

if [[ "${2:-}" == "--run" ]]; then
  exec bash "$ROOT/scripts/android-tv-build-live.sh" kernel
fi

echo "Watching: $LOG  (start build: $0 --run)"
echo "--- full log on stdout; poll lines on stderr when using android-tv-build-live.sh ---"
touch "$LOG"
exec tail -f "$LOG"