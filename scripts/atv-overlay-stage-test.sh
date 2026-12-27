#!/usr/bin/env bash
# Prove the HDD-overlay staging candidates on the running console (the one
# procedure; releases/release-1.0/hdd-overlay-staging/README.md). Read-mostly:
# copies the staged scripts to /data/local/tmp/atv-stage, points them at the
# staged logger, runs each once, and prints what they logged. Nothing is
# installed into /system and no module is loaded. atv-bt-recover may switch
# Bluetooth on, which is what it is for.
#   bash scripts/atv-overlay-stage-test.sh [boot-report|bt-recover|wifi-handoff|dns-autofix|all]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_ANDROID_HOST:-10.0.1.6}"
ADB="${ADB:-$ROOT/tools/dl-platform-tools/platform-tools/adb}"
STAGE="$ROOT/releases/release-1.0/hdd-overlay-staging/system/bin"
T=/data/local/tmp/atv-stage
what="${1:-all}"
log() { printf '[%s] >>> stage-test: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
case "$what" in
	boot-report|wifi-handoff|bt-recover|dns-autofix|all) ;;
	*) echo "usage: $0 [boot-report|bt-recover|wifi-handoff|dns-autofix|all]" >&2; exit 2 ;;
esac

"$ADB" connect "$HOST:5555" >/dev/null 2>&1 || true
"$ADB" -s "$HOST:5555" root >/dev/null 2>&1 || true
sleep 2
"$ADB" connect "$HOST:5555" >/dev/null 2>&1 || true
"$ADB" -s "$HOST:5555" shell "rm -rf $T && mkdir -p $T"
for f in "$STAGE"/*; do "$ADB" -s "$HOST:5555" push "$f" "$T/" >/dev/null; done
"$ADB" -s "$HOST:5555" shell "sed -i 's#/system/bin/atv-log#$T/atv-log#g' $T/*.sh"

run() {
	log "running $1"
	"$ADB" -s "$HOST:5555" shell "sh $T/$1" || log "$1 exited non-zero"
}
# bash 3.2 on macOS: no ';;&' fall-through, so plain ifs
if [[ $what == boot-report || $what == all ]]; then run atv-boot-report.sh; fi
if [[ $what == wifi-handoff || $what == all ]]; then run atv-wifi-handoff.sh; fi
if [[ $what == bt-recover || $what == all ]]; then run atv-bt-recover.sh; fi
if [[ $what == dns-autofix || $what == all ]]; then run atv-dns-autofix.sh; fi
log "logcat lines from the staged scripts:"
"$ADB" -s "$HOST:5555" shell "logcat -d -s atv-boot atv-wifi atv-bt atv-dns | tail -n 60"
