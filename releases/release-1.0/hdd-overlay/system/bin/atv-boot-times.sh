#!/system/bin/sh
# Per-boot timing line from the Android side (read-only, b303). init records when
# it started each service (ro.boottime.<name>, ns since boot); one line at boot
# completion shows where a boot spent its time without pulling logs from Orbis.
# The first-frame margin itself needs the HDD logs: scripts/atv-pull-boot-logs.sh.
# Kill switch: setprop persist.atv.boot_times 0. Universal, bounded, never fails.
L() { sh /system/bin/atv-log atv-boot "$@"; }
[ "$(getprop persist.atv.boot_times)" = 0 ] && { L 'boot timing line disabled (persist.atv.boot_times=0)'; exit 0; }
t=
for s in atv-bt-power atv-console bpfloader zygote surfaceflinger bootanim; do
 ns=$(getprop ro.boottime.$s)
 [ -n "$ns" ] && t="$t, $s $(awk -v n="$ns" 'BEGIN {printf "%.1f", n / 1e9}') s"
done
# The base image's /system/etc/init.sh bootcomplete is an init exec: init waits
# for it before anything else queued at boot completion starts (b302/b305: 106 s,
# 121 s), and logs how long it waited (b307: its brtdtv tweaks are lighter).
w=$(dmesg 2>/dev/null | awk '/init\.sh bootcomplete/ && /exited with status/ {for (i = 1; i < NF; i++) {if ($i == "took") t = $(i + 1); if ($i == "status") x = $(i + 1)}} END {if (t != "") printf "%.1f s (exit %s)", t, x}')
L "boot times (service start): ${t#, }; boot completed $(cut -d' ' -f1 /proc/uptime) s; init.sh bootcomplete held init ${w:-n/a}"
exit 0
