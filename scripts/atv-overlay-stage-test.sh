#!/usr/bin/env bash
# The one procedure to prove HDD-overlay scripts on the running console
# (releases/release-1.0/hdd-overlay-staging/README.md). Read-mostly.
#   shipped      first-boot proof of the scripts the PKG ships: what each one
#                logged, its service state, the Bluetooth controller and Wi-Fi
#                power-save state. Changes nothing.
#   dns-autofix  runs a staged candidate once from /data/local/tmp/atv-stage
#                (with the shipped logger copied next to it); nothing goes into
#                /system and no module is loaded.
#   bash scripts/atv-overlay-stage-test.sh [shipped|dns-autofix|all]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_ANDROID_HOST:-10.0.1.6}"
ADB="${ADB:-$ROOT/tools/dl-platform-tools/platform-tools/adb}"
STAGE="$ROOT/releases/release-1.0/hdd-overlay-staging/system/bin"
LOGGER="$ROOT/releases/release-1.0/hdd-overlay/system/bin/atv-log"
T=/data/local/tmp/atv-stage
TAGS="atv-boot atv-wifi atv-bt atv-dns atv-net atv-audio atv-storage atv-vendor atv-hid"
what="${1:-all}"
log() { printf '[%s] >>> stage-test: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
case "$what" in
	shipped|dns-autofix|all) ;;
	*) echo "usage: $0 [shipped|dns-autofix|all]" >&2; exit 2 ;;
esac

"$ADB" connect "$HOST:5555" >/dev/null 2>&1 || true
"$ADB" -s "$HOST:5555" root >/dev/null 2>&1 || true
sleep 2
"$ADB" connect "$HOST:5555" >/dev/null 2>&1 || true
sh_() { "$ADB" -s "$HOST:5555" shell "$1"; }

# bash 3.2 on macOS: no ';;&' fall-through, so plain ifs
if [[ $what == shipped || $what == all ]]; then
	log "service states"
	sh_ 'for s in atv-console atv-kmsg atv-logbuf atv-storage atv-hid-policy atv-bt-power atv-wifi-handoff atv-boot-report atv-wifi-powersave atv-bt-status atv-net-status atv-audio-loopback atv-boot-times; do echo "$s=$(getprop init.svc.$s)"; done'
	log "HDMI console level and overlay lines in the kernel log"
	sh_ 'echo "ignore_loglevel=$(cat /sys/module/printk/parameters/ignore_loglevel) printk=$(cat /proc/sys/kernel/printk)"; dmesg | grep " >>> atv-" | tail -n 20'
	log "Bluetooth controller"
	sh_ 'nsenter --net=/dev/atv-host-netns -- /system/bin/atv-hci ready; echo "curpsmode=$(cat /sys/kernel/debug/bluetooth/hci*/status/curpsmode)"; dumpsys bluetooth_manager | grep -E "^ +state:" | head -n 1'
	log "Wi-Fi power-save"
	sh_ 'command -v iw >/dev/null && iw dev wlan0 get power_save; dumpsys wifi | grep -iE "hi.?perf|power ?save" | head -n 5'
fi
if [[ $what == dns-autofix || $what == all ]]; then
	sh_ "rm -rf $T && mkdir -p $T"
	for f in "$STAGE"/* "$LOGGER"; do "$ADB" -s "$HOST:5555" push "$f" "$T/" >/dev/null; done
	sh_ "sed -i 's#/system/bin/atv-log#$T/atv-log#g' $T/*.sh"
	log "running atv-dns-autofix.sh"
	sh_ "sh $T/atv-dns-autofix.sh" || log "atv-dns-autofix.sh exited non-zero"
fi
log "logcat lines from the overlay scripts:"
sh_ "logcat -d -s $TAGS | tail -n 80"
