#!/system/bin/sh
# Network latency/throughput tuning (b314, roadmap: MLBB online + Discord/Telegram calls).
# One-shot at boot_completed: prefer the BBR congestion control when the kernel offers it
# (steadier latency under load than cubic), enable tcp_low_latency, and raise the TCP
# socket buffer maxima so high-bandwidth-delay links (Wi-Fi fallback, remote servers) are
# not throttled. Pure sysctl; applies to whichever link is active (LAN first, Wi-Fi
# fallback — this does not choose the link). Each knob is read-only unless writable and
# only changed when the desired value is supported; nothing here can drop connectivity.
# Kill switch (same-build A/B): setprop persist.atv.nettune 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-net-tune "$@"; }
W() { sh /system/bin/atv-log -w atv-net-tune "$@"; }
[ "$(getprop persist.atv.nettune)" = 0 ] && { L 'network tuning disabled (persist.atv.nettune=0)'; exit 0; }
NET=${ATV_PROC_NET:-/proc/sys/net}

set_val() {   # path value label
	p="$1"; v="$2"
	[ -e "$p" ] || { L "$3: not present, skipped"; return; }
	o=$(cat "$p" 2>/dev/null)
	[ "$o" = "$v" ] && { L "$3: already $v"; return; }
	[ -w "$p" ] || { W "$3: not writable (left $o)"; return; }
	if echo "$v" > "$p" 2>/dev/null; then L "$3: $o -> $v"; else W "$3: could not set $v (left $o)"; fi
}

# Congestion control: only switch to bbr if the kernel lists it as available.
cc="$NET/ipv4/tcp_congestion_control"
avail=$(cat "$NET/ipv4/tcp_available_congestion_control" 2>/dev/null)
if [ -e "$cc" ]; then
	case " $avail " in
		*" bbr "*) set_val "$cc" bbr "tcp_congestion_control" ;;
		*) L "bbr not offered (available: ${avail:-unknown}); leaving '$(cat "$cc" 2>/dev/null)'" ;;
	esac
fi
set_val "$NET/ipv4/tcp_low_latency" 1 "tcp_low_latency"
# 8 MiB socket-buffer ceilings (default stays as the kernel set it; only the max rises).
set_val "$NET/core/rmem_max" 8388608 "rmem_max"
set_val "$NET/core/wmem_max" 8388608 "wmem_max"
exit 0
