#!/system/bin/sh
# Kernel messages off the HDMI text console while Android starts (b302).
# The bootargs say console=tty0 loglevel=7 ignore_loglevel, so the kernel draws
# every log line on the HDMI framebuffer console (fbcon, 240x67) and the writer
# waits for it: about 3.6 ms a line. bpfloader's 4,174 verifier lines alone held
# init for 15.7 s (b280, b301; 0.25 s on b278, which had no fbcon), and that ate
# the frozen start script's 45 s HDMI failsafe: b301 rebooted at 86.68 s with
# no first frame. From post-fs-data (init runs every post-fs-data action before
# load_bpf_programs) only warnings and errors are drawn. Nothing is lost:
# kernel.log is the ring buffer, saved as before, and the start script's own
# progress lines go straight to the tty. The frozen androidtv-ps4.rc lowers the
# console further (printk 1) at boot completion, as before.
# Kill switch: setprop persist.atv.console_quiet 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-boot "$@"; }
[ "$(getprop persist.atv.console_quiet)" = 0 ] && { L 'HDMI console left verbose (persist.atv.console_quiet=0)'; exit 0; }
P=/sys/module/printk/parameters/ignore_loglevel
K=/proc/sys/kernel/printk
now() { echo "ignore_loglevel=$(cat $P 2>/dev/null) printk=$(tr '\t' ' ' < $K 2>/dev/null)"; }
was=$(now)
{ echo N > $P; } 2>/dev/null
{ echo 4 > $K; } 2>/dev/null
L "HDMI console: warnings and errors only while Android starts (was $was, now $(now))"
exit 0
