#!/system/bin/sh
# Fresh Wi-Fi/Bluetooth firmware on every boot (roadmap T5, proven live on b299,
# 2026-12-27). Our loader never powers the Marvell 88W8897 off before Linux (the
# stock loader's wlanbt(2)), and the kernel's resetBtWlan() only sends ON, so
# Linux inherits Orbis's running firmware: btmrvl fails ("module_cfg_cmd(f1)
# failed") and Bluetooth never starts. Power-cycle the chip through the EMC
# (ICC major 5 minor 0: OFF, 1 s, ON), then reset the card so mwifiex and btmrvl
# download Linux's own firmware. Then switch the controller's power-save off:
# btmrvl turns it on during setup, and while it is on a DualSense cannot pair
# (AUTHENTICATION_REQUESTED -> COMMAND_DISALLOWED, link timeout; off: bonded
# first try, and it stays off across Bluetooth off/on).
# Strict order, no heal: init runs this with exec_start at post-fs-data and
# waits for it, then the Wi-Fi handoff (same card), and only then starts the
# framework, so Android's Bluetooth stack only ever sees the finished
# controller (atv-bt-power.rc). Every wait is bounded, so boot cannot hang.
# Never touches the SD host (unbinding sdhci-pci oopses the 5.4 kernel).
# Kill switch: setprop persist.atv.bt_power 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-bt "$@"; }
[ "$(getprop persist.atv.bt_power)" = 0 ] && { L 'power-cycle disabled (persist.atv.bt_power=0)'; exit 0; }
H=/dev/atv-host-netns
D=/sys/kernel/debug
hci() { nsenter --net=$H -- /system/bin/atv-hci "$@" 2>&1; }  # HCI sockets exist only there
fw() { grep -h driver_version $D/mwifiex/*/info 2>/dev/null | head -n 1 | sed 's/.*(\(.*\)).*/\1/'; }
radio() { nsenter --net=$H -- iw dev 2>/dev/null | grep -q Interface; }
[ -d $D/mwifiex ] || mount -t debugfs debugfs $D 2>/dev/null
[ -e $H ] || { L 'host network namespace missing; Wi-Fi/Bluetooth left as they are'; exit 0; }
rst=
for f in $D/mwifiex/*/reset; do [ -e "$f" ] && { rst=$f; break; }; done
[ -n "$rst" ] || { L 'no mwifiex card reset in debugfs; Wi-Fi/Bluetooth left as they are'; exit 0; }
# The kernel registers /dev/icc's major, but Android has no node for it.
if [ ! -c /dev/icc ]; then
 major=$(awk '$2 == "icc" {print $1}' /proc/devices)
 [ -n "$major" ] || { L 'no icc in /proc/devices; Wi-Fi/Bluetooth left as they are'; exit 0; }
 mknod -m 600 /dev/icc c "$major" 0 || { L 'mknod /dev/icc failed; Wi-Fi/Bluetooth left as they are'; exit 0; }
fi
L "before: Wi-Fi firmware $(fw), $(hci ready)"
r=$(timeout 10 /system/bin/atv-wlanbt-power boot 2>&1 | tr '\n' ' ')
L "chip power-cycle: $r"
echo 1 > "$rst" 2>/dev/null || L "card reset ($rst) failed"
# The old controller goes away, then the new one comes up with fresh firmware.
n=0; while hci ready >/dev/null && [ $n -lt 10 ]; do sleep 1; n=$((n+1)); done
n=0; until hci ready >/dev/null || [ $n -ge 30 ]; do sleep 1; n=$((n+1)); done
w=0; until radio || [ $w -ge 20 ]; do sleep 1; w=$((w+1)); done
L "after ${n}s: Wi-Fi firmware $(fw), $(hci ready)"
radio || L 'no Wi-Fi interface after the card reset; the Wi-Fi handoff will report it'
hci ready >/dev/null || exit 0
for c in $D/bluetooth/hci*/config; do
 [ -e "$c/psmode" ] || continue
 st=${c%/config}/status/curpsmode
 for try in 1 2 3; do
  echo 0 > "$c/psmode"; echo 1 > "$c/pscmd"; sleep 1
  [ "$(cat "$st" 2>/dev/null)" = 0 ] && break
 done
 L "controller power-save: curpsmode=$(cat "$st" 2>/dev/null) after $try write(s) (0 = off, pairing needs it)"
done
exit 0
