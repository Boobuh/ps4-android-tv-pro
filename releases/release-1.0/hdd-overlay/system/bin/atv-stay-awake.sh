#!/system/bin/sh
# Keep the Android TV display on and never let it sleep (b311). On this console turning
# the display off (KEYCODE_SLEEP) hangs system_server and the watchdog restarts the
# framework (BAIKAL-WHAT-WORKS, 2026-12-28), and there is no working pad/remote input yet
# to wake it, so a screen-off is a dead end. One-shot at boot_completed: stay on while
# powered, no screen-off timeout, no sleep. Kill switch: setprop persist.atv.stayawake 0.
# Universal, never fails.
L() { sh /system/bin/atv-log atv-stay-awake "$@"; }
W() { sh /system/bin/atv-log -w atv-stay-awake "$@"; }
[ "$(getprop persist.atv.stayawake)" = 0 ] && { L 'stay-awake disabled (persist.atv.stayawake=0)'; exit 0; }
put() {
	o=$(settings get "$1" "$2" 2>/dev/null)
	if settings put "$1" "$2" "$3" 2>/dev/null; then L "$1/$2: ${o:-unset} -> $3"; else W "could not set $1/$2 (was ${o:-unset})"; fi
}
# stay_on_while_plugged_in bitmask 7 = AC | USB | wireless; screen-off timeout to the max;
# sleep timeout off. Together the framework never drives the display off on its own.
put global stay_on_while_plugged_in 7
put system screen_off_timeout 2147483647
put secure sleep_timeout -1
exit 0
