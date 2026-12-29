#!/system/bin/sh
# Snappier Android TV UI (b311). One-shot at boot_completed: shorten the window,
# transition and animator scales so navigation feels quicker on the box. Default 0.5x;
# setprop persist.atv.uiscale to another value (0 disables animations, 1 is stock) before
# this runs. Kill switch: setprop persist.atv.uituning 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-ui-tune "$@"; }
W() { sh /system/bin/atv-log -w atv-ui-tune "$@"; }
[ "$(getprop persist.atv.uituning)" = 0 ] && { L 'UI tuning disabled (persist.atv.uituning=0)'; exit 0; }
s=$(getprop persist.atv.uiscale)
case "$s" in ''|*[!0-9.]*) s=0.5 ;; esac
put() {
	o=$(settings get global "$1" 2>/dev/null)
	if settings put global "$1" "$s" 2>/dev/null; then L "$1: ${o:-unset} -> $s"; else W "could not set $1"; fi
}
put window_animation_scale
put transition_animation_scale
put animator_duration_scale
exit 0
