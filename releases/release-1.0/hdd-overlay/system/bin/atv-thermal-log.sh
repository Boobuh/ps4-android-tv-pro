#!/system/bin/sh
# Thermal snapshot (b314, roadmap: MLBB thermal headroom). One-shot at boot_completed:
# READ-ONLY. Logs each thermal zone's type and temperature plus the amdgpu GPU temp, so a
# later MLBB frame-pacing or throttle question has a boot baseline. No watcher, no loop,
# no polling service — a single snapshot, exactly once (re-run by hand to re-sample).
# Writes nothing to the device. Kill switch: setprop persist.atv.thermallog 0.
# Universal, never fails.
L() { sh /system/bin/atv-log atv-thermal-log "$@"; }
[ "$(getprop persist.atv.thermallog)" = 0 ] && { L 'thermal snapshot disabled (persist.atv.thermallog=0)'; exit 0; }
TZ=${ATV_THERMAL_DIR:-/sys/class/thermal}
n=0
for z in "$TZ"/thermal_zone*; do
	[ -e "$z/temp" ] || continue
	t=$(cat "$z/temp" 2>/dev/null)
	ty=$(cat "$z/type" 2>/dev/null)
	# Kernel reports millidegrees C; print as C when it looks like millidegrees.
	case "$t" in
		''|*[!0-9-]*) disp="$t" ;;
		*) if [ "$t" -ge 1000 ] 2>/dev/null; then disp="$((t/1000))C"; else disp="${t}C"; fi ;;
	esac
	L "zone ${z##*/thermal_zone}: ${ty:-?} = ${disp:-unknown}"
	n=$((n+1))
done
for g in /sys/class/drm/card*/device/hwmon/hwmon*/temp1_input; do
	[ -e "$g" ] || continue
	t=$(cat "$g" 2>/dev/null)
	case "$t" in ''|*[!0-9-]*) ;; *) L "GPU hwmon: $((t/1000))C"; n=$((n+1)) ;; esac
done
[ "$n" = 0 ] && L 'no thermal zones exposed'
exit 0
