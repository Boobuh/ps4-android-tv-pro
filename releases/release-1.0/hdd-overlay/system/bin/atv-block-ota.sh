#!/system/bin/sh
# Block the Google TV system OTA (b314). One-shot at boot_completed: a ported, hacked
# /system must not be overwritten by an automatic system update (it would undo the port
# and can leave the box unbootable). This sets the AOSP global flag
# "ota_disable_automatic_update" = 1 — a plain, REVERSIBLE setting (not a pm-disable of any
# package, so GMS/Play and every app keep working). If the update client does not honour
# the flag, nothing is lost; it never touches package state. To allow updates again:
# setprop persist.atv.blockota 0 (re-enables on the next boot) or
# `settings put global ota_disable_automatic_update 0` by hand.
# Kill switch (same-build A/B): setprop persist.atv.blockota 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-block-ota "$@"; }
W() { sh /system/bin/atv-log -w atv-block-ota "$@"; }
if [ "$(getprop persist.atv.blockota)" = 0 ]; then
	o=$(settings get global ota_disable_automatic_update 2>/dev/null)
	if [ "$o" = 1 ]; then
		if settings put global ota_disable_automatic_update 0 2>/dev/null; then
			L 'OTA block disabled (persist.atv.blockota=0): automatic updates re-enabled'
		else W 'persist.atv.blockota=0 but could not clear ota_disable_automatic_update'; fi
	else
		L 'OTA block disabled (persist.atv.blockota=0); automatic updates already allowed'
	fi
	exit 0
fi
o=$(settings get global ota_disable_automatic_update 2>/dev/null)
if [ "$o" = 1 ]; then
	L 'system OTA already blocked (ota_disable_automatic_update=1)'
elif settings put global ota_disable_automatic_update 1 2>/dev/null; then
	L "system OTA blocked (ota_disable_automatic_update: ${o:-unset} -> 1)"
else
	W 'could not set ota_disable_automatic_update (settings unavailable)'
fi
exit 0
