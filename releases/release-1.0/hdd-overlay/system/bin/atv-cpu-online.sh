#!/system/bin/sh
# Bring every CPU core online (b314, roadmap: optimise Mobile Legends). One-shot at
# boot_completed: the PS4 Pro has 8 Jaguar cores; if the kernel or a governor left any
# offline, MLBB and the Android framework lose threads. Writes 1 to each offline core's
# online node. cpu0 has no "online" node (can never be offline) — skipped. Read-only
# unless the online node is writable; a core already online is left untouched.
# Kill switch (same-build A/B): setprop persist.atv.cpuonline 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-cpu-online "$@"; }
W() { sh /system/bin/atv-log -w atv-cpu-online "$@"; }
[ "$(getprop persist.atv.cpuonline)" = 0 ] && { L 'CPU online step disabled (persist.atv.cpuonline=0)'; exit 0; }
CPU=${ATV_CPU_DIR:-/sys/devices/system/cpu}
total=0; already=0; brought=0; miss=
for d in "$CPU"/cpu[0-9]*; do
	on="$d/online"
	total=$((total+1))
	[ -e "$on" ] || { already=$((already+1)); continue; }   # no node => always online (e.g. cpu0)
	if [ "$(cat "$on" 2>/dev/null)" = 1 ]; then already=$((already+1)); continue; fi
	[ -w "$on" ] || { miss="$miss ${d##*/cpu}"; continue; }
	if echo 1 > "$on" 2>/dev/null; then brought=$((brought+1)); else miss="$miss ${d##*/cpu}"; fi
done
L "CPU cores: $total total, $already already online, $brought brought online${miss:+; could not online:$miss}"
exit 0
