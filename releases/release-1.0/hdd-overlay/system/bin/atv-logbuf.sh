#!/system/bin/sh
# Bigger Android log buffers from post-fs-data on (b303). The default 256 KiB
# main buffer rotated within minutes of boot, so the first error of the boot-time
# Bluetooth crash (b301, b302) was lost. persist.logd.size cannot do this: logd
# starts at ~45 s, before persistent properties load (~49 s). 4 MiB each for
# main, system, crash and events: at most 16 MiB of RAM, used only as filled.
# Kill switch: setprop persist.atv.logbuf 0. Universal, bounded, never fails.
L() { sh /system/bin/atv-log atv-boot "$@"; }
[ "$(getprop persist.atv.logbuf)" = 0 ] && { L 'log buffers left at their default (persist.atv.logbuf=0)'; exit 0; }
r=$(timeout 10 logcat -b main -b system -b crash -b events -G 4M 2>&1 | tr '\n' ' ')
now=$(timeout 5 logcat -b main -g 2>/dev/null | sed -n 's/.*ring buffer is \([0-9.]* [KMG]i*B\).*/\1/p' | head -n 1)
L "Android log buffers (main, system, crash, events): ${now:-unknown} each${r:+ ($r)}"
exit 0
