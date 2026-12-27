# shellcheck shell=sh
# /system/vendor/brtdtv/tweaks2.sh, the PS4 HDD overlay's copy (b307), replacing the
# base image's. /system/etc/init.sh bootcomplete sources it as root after
# tweaks.sh while init waits (output to /dev/null): it must never exit, and its
# one line goes through atv-log. Kept as the image had them: CPU governor and
# zram/lowmemorykiller lines (no-ops on this kernel), swappiness, min_free_kbytes,
# renices, entropy, TCP buffers, IPv6 off, tracing off, render properties,
# max_cached_processes. Removed, with the reason:
#   - vm.dirty_ratio 80 / dirty_background_ratio 50: up to ~5 GB of unwritten
#     data, so one fsync on the loop-mounted userdata waited many seconds (T13:
#     692 % iowait, 2.5 s per key press; Bluetooth's Storage Module stop timed
#     out). atv-storage sets bounded limits at post-fs-data, the one place.
#   - sync + drop_caches right after boot: flushed all of it at once, then threw
#     away the page cache that every app was about to read again from the HDD.
#   - MTU 1000 (then a 9000 try) on the default interface: LAN is the fast path.
#   - IGMP limits (2 groups, qrv 0): mDNS and SSDP discovery need more groups.
#   - thermal trip points 99999: thermal protection stays as the kernel set it.
#   - persist.mac: no MAC address in persistent properties.
#   - Intel GPU frequency lines (no Intel GPU) and the log files it wrote in
#     /data/local/tmp (*_performance.log, *_boost.log, net_optimize.log).
#   - read-ahead 512 KB on every block device (b308): a cold app start read 3x
#     the data, ~40 % slower than 128 KB; atv-storage sets 128 KB at
#     post-fs-data, the one place. Its "noop" scheduler line never applied
#     (blk-mq calls it "none"), so the schedulers stay as the kernel sets them.

for cpu in /sys/devices/system/cpu/cpu[0-9]*; do
    echo performance > $cpu/cpufreq/scaling_governor 2>/dev/null
done

echo 10 > /proc/sys/vm/swappiness
echo 32768 > /proc/sys/vm/min_free_kbytes

if [ -e /sys/block/zram0 ]; then
    echo 1 > /sys/block/zram0/comp_algorithm 2>/dev/null
    echo 0 > /sys/block/zram0/idle 2>/dev/null
fi

if [ -e /sys/module/lowmemorykiller/parameters/minfree ]; then
    echo "15360,20480,30720,40960,51200,61440" > /sys/module/lowmemorykiller/parameters/minfree
fi

# The image's two lines as they were (one PID each; unquoted on purpose).
# shellcheck disable=SC2046
renice -n -10 `pidof surfaceflinger` 2>/dev/null
# shellcheck disable=SC2046
renice -n -10 `pidof system_server` 2>/dev/null

echo 0 > /sys/module/printk/parameters/console_suspend 2>/dev/null
echo deadline > /sys/block/sda/queue/scheduler

if [ -w /proc/sys/kernel/random/poolsize ]; then
    echo 4096 > /proc/sys/kernel/random/poolsize
fi
dd if=/dev/urandom of=/dev/null bs=1M count=5 &
dd if=/dev/urandom of=/dev/null bs=1M count=5 &
wait
if [ -x /system/bin/rngd ]; then
    rngd -r /dev/urandom &
fi
if [ -x /system/bin/haveged ]; then
    haveged -w 1024 -v 1 &
fi

echo 4096 87380 16777216 > /proc/sys/net/ipv4/tcp_rmem
echo 4096 65536 16777216 > /proc/sys/net/ipv4/tcp_wmem
echo 1 > /proc/sys/net/ipv4/tcp_window_scaling
echo 0 > /proc/sys/net/ipv4/tcp_slow_start_after_idle
echo westwood > /proc/sys/net/ipv4/tcp_congestion_control
echo 1 > /proc/sys/net/ipv4/tcp_timestamps
echo 1 > /proc/sys/net/ipv4/tcp_no_metrics_save

echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6

ifconfig | grep -q wlan0 && {
    iwpriv wlan0 set RoamDelta=10 2>/dev/null
    iwpriv wlan0 set RoamScanPeriod=120 2>/dev/null
}

for cpu_gov in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
  [ -f "$cpu_gov" ] && echo performance > "$cpu_gov"
done

echo 0 > /sys/kernel/debug/tracing/tracing_on 2>/dev/null
echo "" > /sys/kernel/debug/tracing/set_event 2>/dev/null

setprop debug.egl.hw 1
setprop debug.egl.force_msaa 0
setprop debug.mesa.glthread 1
setprop debug.hwui.renderer opengl
setprop debug.hwui.disable_vsync true
setprop debug.hwui.disable_scissor_opt true
setprop debug.hwui.skip_empty_frames true
setprop persist.vdpau.driver va_gl
setprop persist.va.driver mesa

for cpu in /sys/devices/system/cpu/cpu[0-9]*; do
  echo performance > $cpu/cpufreq/scaling_governor 2>/dev/null
  cat $cpu/cpufreq/scaling_max_freq > $cpu/cpufreq/scaling_min_freq 2>/dev/null
done

settings put global activity_manager_constants "max_cached_processes=4"

if [ -e /sys/block/zram0 ]; then
  echo 1000000000 > /sys/block/zram0/disksize
fi

sh /system/bin/atv-log atv-vendor "boot-complete tweaks done after $(awk -v a="${ATV_VT0:-0}" -v b="$(cut -d' ' -f1 /proc/uptime)" 'BEGIN {printf "%.1f", b - a}') s (no Bluetooth disable, no writeback ratios, no cache drop, no MTU, IGMP, thermal or MAC changes)"
