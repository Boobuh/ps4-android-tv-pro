#!/usr/bin/env bash
# Pull every reachable log from the PS4 and print a full inventory + diagnosis.
# Usage: PS4_HOST=10.0.1.23 bash scripts/android-tv-console-check-all-logs.sh [out-dir]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/tmp/ps4-android-tv-check-$(date +%Y%m%d-%H%M%S)}"
bash "$ROOT/scripts/android-tv-console-pull-deep.sh" "$OUT"
MANIFEST="$OUT/_manifest.txt"
if [[ -f "$MANIFEST" ]]; then
  echo ""
  echo "=== Log inventory (see $MANIFEST) ==="
  column -t -s $'\t' <"$MANIFEST" 2>/dev/null || cat "$MANIFEST"
fi
echo ""
echo "All logs live on the PS4 HDD (/user/app/ps4-android/logs). No USB stick required."
echo "Quick open:"
echo "  launcher:  $OUT/user_app_ps4-android_logs_launcher.log"
echo "  previous:  $OUT/user_app_ps4-android_logs_previous_launcher.log"
echo "  kernel:    $OUT/user_app_ps4-android_logs_kernel-tail.log"
exit 0