#!/system/bin/sh
# Game performance profile (roadmap: optimise Mobile Legends on the PS4 Pro, 2026-12-27).
# One-shot at boot_completed: pin the CPU governor to "performance" so game frame pacing
# is steady on the 8 Jaguar cores. The console is mains-powered, so there is no battery
# trade-off. Read-only unless the governor files are writable AND this kernel actually
# offers "performance"; otherwise it logs the baseline and leaves the governor alone.
# Kill switch (same-build A/B): setprop persist.atv.gameperf 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-game-perf "$@"; }
W() { sh /system/bin/atv-log -w atv-game-perf "$@"; }
[ "$(getprop persist.atv.gameperf)" = 0 ] && { L 'game performance profile disabled (persist.atv.gameperf=0)'; exit 0; }
CPU=${ATV_CPU_DIR:-/sys/devices/system/cpu}
want=performance
av=$(cat "$CPU/cpu0/cpufreq/scaling_available_governors" 2>/dev/null)
cur=$(cat "$CPU/cpu0/cpufreq/scaling_governor" 2>/dev/null)
case " $av " in
	*" $want "*) ;;
	*) L "governor '$want' not offered (available: ${av:-none}); leaving '${cur:-unknown}'"; exit 0 ;;
esac
set=0; miss=
for g in "$CPU"/cpu*/cpufreq/scaling_governor; do
	[ -w "$g" ] || { miss="$miss ${g##*cpu}"; continue; }
	if echo "$want" > "$g" 2>/dev/null; then set=$((set+1)); else miss="$miss ${g##*cpu}"; fi
done
L "CPU governor '$want' on $set core(s) (was '${cur:-unknown}')${miss:+; not writable:$miss}"
exit 0
