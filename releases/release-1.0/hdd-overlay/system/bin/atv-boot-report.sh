#!/system/bin/sh
# Boot diagnostics that survive (roadmap T5/T15). Later SELinux audit lines
# push the kernel's boot messages out of the ring buffer, so at post-fs-data,
# while they are still there, the Bluetooth / Wi-Fi / SDIO / firmware lines go
# to logcat (copied to the HDD as running.log) and /data/local/tmp. Non-fatal.
[ "$(getprop persist.atv.boot_report)" = 0 ] && exit 0  # kill switch
R=/data/local/tmp/atv-boot-report.txt
{
 echo "kernel $(uname -r), boot id $(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
 dmesg 2>/dev/null | grep -v 'audit:' | grep -iE 'btmrvl|bluetooth|hci[0-9]|mwifiex|mmc[0-9]|sdio|wlan|firmware|wlanbt|atv_wifi' | head -n 200
 # loaded or built-in modules through sysfs (reading the modules list failed at boot on b305)
 m=; for d in /sys/module/atv_* /sys/module/btmrvl* /sys/module/mwifiex*; do [ -e "$d" ] && m="$m ${d##*/}"; done
 echo "modules:${m:- none}"
 for d in /sys/bus/sdio/devices/*; do
  [ -e "$d/vendor" ] && echo "sdio $(basename "$d") $(cat "$d/vendor"):$(cat "$d/device") driver=$(basename "$(readlink "$d/driver" 2>/dev/null)" 2>/dev/null)"
 done
} > $R 2>&1
sh /system/bin/atv-log -c -s atv-boot < $R
# Android's saved package state as it booted (b304), a plain copy: atv-bt-status
# decodes and compares it after boot (system/bin/atv-bt-components).
mkdir -p /data/misc/atv 2>/dev/null
cp -f /data/system/users/0/package-restrictions.xml /data/misc/atv/package-restrictions.boot 2>/dev/null
exit 0
