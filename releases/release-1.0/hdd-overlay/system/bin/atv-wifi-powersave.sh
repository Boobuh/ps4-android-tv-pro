#!/system/bin/sh
# Wi-Fi power-save off (protects Bluetooth). ps4-linux-pro proved (2026-12-22,
# 3 boots) that the shared Marvell 88W8897 firmware hangs in Wi-Fi power-save
# ("Timeout cmd id = 0xa4", "FW is in bad state"); the driver then resets the
# whole card and Bluetooth dies with "module_cfg_cmd(f1) failed". Android turns
# power-save back on after every connection, so ask Android itself to keep it
# off (forced high-performance mode), and switch it off now where iw exists.
# Kill switch: setprop persist.atv.wifi_ps_off 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-wifi "$@"; }
[ "$(getprop persist.atv.wifi_ps_off)" = 0 ] && { L 'power-save fix disabled (persist.atv.wifi_ps_off=0)'; exit 0; }
[ -e /sys/class/net/wlan0 ] || { L 'no wlan0; power-save left alone'; exit 0; }
r=$(cmd wifi force-hi-perf-mode enabled 2>&1)
L "Android high-performance Wi-Fi (power-save off): ${r:-ok}"
if command -v iw >/dev/null 2>&1; then
 iw dev wlan0 set power_save off 2>/dev/null
 L "wlan0 $(iw dev wlan0 get power_save 2>&1)"
fi
exit 0
