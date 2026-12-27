#!/system/bin/sh
# Kernel log through the one emitter while Android starts (b306, roadmap T11,
# ps4-linux-pro "quiet raw console + replay through emit"). From atv-console
# on, the console drew error-level kernel lines raw (printk 4). Now the raw
# console is quiet (printk 1: emergencies only) and the same lines are drawn
# in the emitter's format by `atv-log -k`, until Android's boot animation
# starts; then the console level goes back. Same lines, same drawing cost
# (about 3.6 ms a line), so the HDMI failsafe budget is unchanged. Bounded
# (240 s, the start script's own limit). Kill switch: setprop
# persist.atv.kmsg_relay 0 (then the console stays at printk 4 as in b305).
# Before post-fs-data the kernel and the frozen start script draw raw: that
# needs boot files (bootargs, initramfs) and is a separate boot experiment.
L() { sh /system/bin/atv-log atv-boot "$@"; }
[ "$(getprop persist.atv.kmsg_relay)" = 0 ] && { L 'kernel log relay off (persist.atv.kmsg_relay=0)'; exit 0; }
[ -n "$(getprop init.svc.bootanim)" ] && exit 0  # the screen is Android's already
K=/proc/sys/kernel/printk
was=$(cut -f1 $K 2>/dev/null)
from=$(awk '{printf "%d", $1 * 1000000}' /proc/uptime)
timeout 240 cat /dev/kmsg 2>/dev/null | sh /system/bin/atv-log -k "$from" >/dev/null 2>&1 &  # $! = the awk relay (exec)
pid=$!
{ echo 1 > $K; } 2>/dev/null
n=0
while [ -z "$(getprop init.svc.bootanim)" ] && kill -0 $pid 2>/dev/null && [ $n -lt 480 ]; do sleep 0.5; n=$((n+1)); done
kill $pid 2>/dev/null
{ echo "${was:-4}" > $K; } 2>/dev/null
L "kernel log relay done after $((n / 2)) s (console level back to ${was:-4})"
exit 0
