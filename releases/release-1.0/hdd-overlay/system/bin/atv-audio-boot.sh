#!/system/bin/sh
# Apply the saved audio-output choice at boot (roadmap T31), the init half of the
# picker. atv-audio-out is the one source of truth for routing; this step only
# re-applies persist.atv.audio.out once, at sys.boot_completed, so the console comes
# up on the chosen output out of the box (default HDMI: the stock path, untouched).
#
# No heal, no fallback, no watcher: it runs exactly once. Pads connect after boot (on
# a PS button), so when a pad output is the saved choice the pad is not up yet and
# atv-audio-out behaves as documented -- its router finds no DualSense and exits, the
# saved choice is kept, and the pad output takes effect when the picker is run again
# with a pad connected. There is no connect hook on this platform (no property and no
# init trigger fires on a Bluetooth HID connect; the bluetooth.* props are cache keys,
# not a stable connection state), and a polling watcher would be a heal, so re-applying
# after a pad connects stays a user (later, Settings-UI T31) action, not a boot service.
#
# late_start + oneshot: nothing in the boot path waits on it and it runs long after the
# fragile early-boot window, so it cannot touch the HDMI failsafe budget.
#
# Kill switch (same-build A/B): setprop persist.atv.audioboot 0 skips this step and
# leaves hal.audio.out as it is (the stock HDMI path at boot).
L() { sh /system/bin/atv-log atv-audio-boot "$@"; }
PICKER=${ATV_AUDIO_OUT:-/system/bin/atv-audio-out}

if [ "$(getprop persist.atv.audioboot)" = 0 ]; then
	L "boot audio apply disabled (persist.atv.audioboot=0): leaving hal.audio.out as is"
	exit 0
fi
if [ ! -f "$PICKER" ]; then
	L "no picker at $PICKER: leaving hal.audio.out as is"
	exit 0
fi
sel=$(getprop persist.atv.audio.out)
[ -n "$sel" ] || sel=hdmi
L "applying saved audio output at boot: $sel"
# The picker is the one place that routes; apply the saved choice once. Detach stdin
# so a backgrounded router (pad output) never holds this one-shot step open.
sh "$PICKER" </dev/null
exit 0
