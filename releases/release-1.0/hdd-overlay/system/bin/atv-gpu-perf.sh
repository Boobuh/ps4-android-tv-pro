#!/system/bin/sh
# GPU performance profile (b314, roadmap: optimise Mobile Legends on the PS4 Pro).
# One-shot at boot_completed: force the amdgpu DPM level to "high" so the GPU holds
# its top clocks for steady game frame pacing. The console is mains-powered, so there
# is no battery trade-off (more heat only; see atv-thermal-log). Pairs with the CPU
# profile atv-game-perf. Read-only unless the DPM file is writable AND this kernel
# offers "high"; otherwise it logs the current level and leaves it alone.
# Kill switch (same-build A/B): setprop persist.atv.gpuperf 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-gpu-perf "$@"; }
W() { sh /system/bin/atv-log -w atv-gpu-perf "$@"; }
[ "$(getprop persist.atv.gpuperf)" = 0 ] && { L 'GPU performance profile disabled (persist.atv.gpuperf=0)'; exit 0; }
want=$(getprop persist.atv.gpulevel)
case "$want" in auto|low|high|manual|profile_standard|profile_peak) ;; *) want=high ;; esac
DRM=${ATV_DRM_DIR:-/sys/class/drm}
set=0; miss=; cur=
for f in "$DRM"/card*/device/power_dpm_force_performance_level; do
	[ -e "$f" ] || continue
	cur=$(cat "$f" 2>/dev/null)
	if [ ! -w "$f" ]; then miss="$miss $f"; continue; fi
	if echo "$want" > "$f" 2>/dev/null; then set=$((set+1)); else miss="$miss $f"; fi
done
if [ -z "$cur" ] && [ "$set" = 0 ] && [ -z "$miss" ]; then
	L 'no amdgpu DPM control found; leaving GPU clocks alone'
	exit 0
fi
L "GPU DPM level '$want' on $set device(s) (was '${cur:-unknown}')${miss:+; not writable:$miss}"
exit 0
