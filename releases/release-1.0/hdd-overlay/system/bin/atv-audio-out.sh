#!/system/bin/sh
# Audio output picker (roadmap T31), the one place that routes Android's sound.
#
# NOT yet wired to boot: this build proves it as a tool only. The init service
# that applies the saved choice at boot and the Settings trigger that re-applies
# it on change are a separate, boot-tested change (guardrail: boot-file changes
# are announced, A/B'd experiments).
#
# Model: the primary audio HAL (audio.primary.x86_celadon) plays to exactly one
# card -- the PCM node in hal.audio.out. HDMI is that node by default (pcmC0D3p),
# wired straight through with no daemon in the path, so HDMI stays pristine. To
# send sound to a pad we point the HAL at the snd-aloop loopback instead and run
# atv-pad-audio's router, which drains the loopback mirror (pcmC<loop>D1c) to the
# pad speaker in real time. One source of truth for the choice:
#
#   setprop persist.atv.audio.out hdmi        (default) HAL -> HDMI, no router
#   setprop persist.atv.audio.out dualsense             HAL -> loopback -> DualSense
#   atv-audio-out                             apply persist.atv.audio.out now
#   atv-audio-out hdmi | dualsense            set it and apply in one step
#
# No heal, no fallback: the choice is applied as asked. If "dualsense" is chosen
# while no DualSense is connected, that output is silent until one is (the picker
# never silently reverts to HDMI). Simultaneous HDMI+pad is T32; the DualShock 4
# (needs 48 k -> 32 k) is T29. Universal for every Baikal console: the HDMI node
# comes from the HAL's own property and the loopback card is found by name.
L() { sh /system/bin/atv-log atv-audio-out "$@"; }
W() { sh /system/bin/atv-log -w atv-audio-out "$@"; }

PAD_AUDIO=${ATV_PAD_AUDIO:-/system/bin/atv-pad-audio}
ASOUND=${ATV_ASOUND:-/proc/asound}
HDMI_NODE=${ATV_HDMI_NODE:-$(getprop hal.audio.out.hdmi)}
[ -n "$HDMI_NODE" ] || HDMI_NODE=pcmC0D3p

# The number of the sound card named $1 (e.g. Loopback), or empty.
card_num() {
	i=0
	while [ "$i" -lt 32 ]; do
		if [ "$(cat "$ASOUND/card$i/id" 2>/dev/null)" = "$1" ]; then
			echo "$i"
			return 0
		fi
		i=$((i + 1))
	done
	return 1
}

router_running() {
	pgrep -f "$PAD_AUDIO router" >/dev/null 2>&1
}

stop_router() {
	if router_running; then
		pkill -f "$PAD_AUDIO router" 2>/dev/null
		L "router stopped"
	fi
}

# Point the HAL at $1 (idempotent). No audioserver restart and no heal: the
# primary HAL re-reads hal.audio.out when its output stream next resumes from
# standby (proven live 2026-12-28 -- the routed sound reached the new card with
# no restart), so the change takes effect within a few seconds of idle.
set_hal_out() {
	cur=$(getprop hal.audio.out)
	if [ "$cur" = "$1" ]; then
		return 0
	fi
	setprop hal.audio.out "$1"
	L "HAL output $cur -> $1 (takes effect at the next audio standby)"
}

apply_hdmi() {
	stop_router
	set_hal_out "$HDMI_NODE"
	L "output = HDMI ($HDMI_NODE)"
}

apply_dualsense() {
	loop=$(card_num Loopback)
	if [ -z "$loop" ]; then
		W "no Loopback card (snd-aloop not loaded): cannot route to a pad, leaving HDMI"
		return 1
	fi
	set_hal_out "pcmC${loop}D0p"
	if router_running; then
		L "output = DualSense (router already running)"
		return 0
	fi
	# The router's own lines go through the one logger (-s: one line per stdin line).
	"$PAD_AUDIO" router 2>&1 | sh /system/bin/atv-log -s atv-audio-router &
	L "output = DualSense (HAL -> loopback card $loop, router started)"
}

sel=${1:-$(getprop persist.atv.audio.out)}
[ -n "$sel" ] || sel=hdmi
if [ -n "$1" ]; then
	setprop persist.atv.audio.out "$1"
fi

# Kill switch (same-build A/B): setprop persist.atv.audiopicker 0 disables pad
# routing entirely and keeps the stock HDMI path, whatever persist.atv.audio.out says.
if [ "$(getprop persist.atv.audiopicker)" = 0 ]; then
	L "audio picker disabled (persist.atv.audiopicker=0): HDMI only"
	apply_hdmi
	exit 0
fi

case "$sel" in
hdmi)
	apply_hdmi
	;;
dualsense)
	apply_dualsense
	;;
*)
	W "unknown output '$sel' (want hdmi or dualsense): applying hdmi"
	apply_hdmi
	;;
esac
exit 0
