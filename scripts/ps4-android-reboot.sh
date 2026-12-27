#!/usr/bin/env bash
# The one way to reboot Android back to Orbis (docs/BAIKAL-WHAT-WORKS.md).
#
# Guardrail (b296 try 1, 2026-12-27): a soft reboot after live hardware
# experiments carried a dirty console state (deadlocked ps4-cec, reset Marvell
# card) into the next launch, and Linux died before /init with byte-identical
# boot files. The same bytes booted after a full power-off. So this script
# REFUSES to soft-reboot while experiment traces are present; the next boot test
# then needs a full power-off (hold the power button until the console is off).
#
#   bash scripts/ps4-android-reboot.sh           # check, unmount, reboot if clean
#   bash scripts/ps4-android-reboot.sh --check   # only report the state
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_ANDROID_HOST:-10.0.1.6}"
ADB="${ADB:-$ROOT/tools/dl-platform-tools/platform-tools/adb}"
CHECK_ONLY=0; [[ "${1:-}" == --check ]] && CHECK_ONLY=1

"$ADB" connect "$HOST:5555" >/dev/null
"$ADB" -s "$HOST:5555" root >/dev/null 2>&1 || true
sleep 2
"$ADB" connect "$HOST:5555" >/dev/null
# Every check prints "DIRTY: <reason>" or nothing. Keep in step with
# tests/unit/test_baikal_rules.py::test_reboot_guard_checks.
state=$("$ADB" -s "$HOST:5555" shell '
for m in cec ps4_cec; do grep -q "^$m " /proc/modules && echo "DIRTY: experimental module $m loaded"; done
for p in /proc/[0-9]*; do
 s=$(awk "/^State:/{print \$2}" $p/status 2>/dev/null); c=$(cat $p/comm 2>/dev/null)
 case "$c" in atv-*) [ "$s" = D ] && echo "DIRTY: $c stuck in D state";; esac
done
# From b301 every boot resets the card once (atv-bt-power, the standard boot step):
# only a reset beyond that one is an experiment.
n=$(dmesg | grep -c "Resetting per request"); b=0
[ "$(getprop init.svc.atv-bt-power)" = stopped ] && b=1
[ "$n" -gt "$b" ] && echo "DIRTY: Wi-Fi/BT card was reset this session ($n resets, $b by the boot step)"
[ -e /dev/atv-dirty ] && echo "DIRTY: $(cat /dev/atv-dirty)"
grep -q " /data/local/tmp/ps4u " /proc/mounts && echo "MOUNTED: Orbis drive"
true' 2>&1 | tr -d '\r')

if grep -q '^MOUNTED' <<<"$state"; then
	echo "Orbis drive is mounted in Android: unmounting first"
	"$ADB" -s "$HOST:5555" shell 'sync; umount /data/local/tmp/ps4u' >/dev/null
fi
if grep -q '^DIRTY' <<<"$state"; then
	grep '^DIRTY' <<<"$state"
	echo "REFUSED: soft reboot would carry this state into the next launch."
	echo "Do a full power-off instead: hold the PS4 power button until it switches off, then start it."
	exit 3
fi
echo "Console state clean."
[[ "$CHECK_ONLY" == 1 ]] && exit 0
"$ADB" -s "$HOST:5555" shell 'sync; reboot' >/dev/null 2>&1 || true
echo "Reboot sent; Orbis + GoldHEN FTP normally return in ~1 min."
