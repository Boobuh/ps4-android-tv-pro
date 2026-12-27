#!/system/bin/sh
# Per-boot Bluetooth proof (read-only: changes nothing, heals nothing). After
# boot completes, log one line that says whether atv-bt-power's result reached
# Android: Bluetooth on, controller ready, controller power-save off, Wi-Fi/BT
# firmware, and how many devices are paired and connected. Counts only: no
# Bluetooth address ever goes to the logs (running.log is read over FTP).
# Kill switch: setprop persist.atv.bt_status 0. Universal, bounded, never fails.
L() { sh /system/bin/atv-log atv-bt "$@"; }
[ "$(getprop persist.atv.bt_status)" = 0 ] && { L 'status check disabled (persist.atv.bt_status=0)'; exit 0; }
D=/sys/kernel/debug
dump() { dumpsys bluetooth_manager 2>/dev/null; }
# Android switches Bluetooth on by itself shortly after boot: give it 60 s.
n=0; until dump | grep -qE '^ +state: ON' || [ $n -ge 60 ]; do sleep 2; n=$((n+2)); done
d=$(dump)
state=$(echo "$d" | grep -m 1 -E '^ +state:' | awk '{print $2}')
paired=$(echo "$d" | awk '/Bonded devices:/ {b=1; next} b && /\[(BR\/EDR|LE|DUAL)\]/ {c++} b && !/\[/ {b=0} END {print c+0}')
hid=$(echo "$d" | grep -c 'BTHH_CONN_STATE_CONNECTED')
hci=$(nsenter --net=/dev/atv-host-netns -- /system/bin/atv-hci ready 2>&1)
ps=$(cat $D/bluetooth/hci*/status/curpsmode 2>/dev/null | head -n 1)
fw=$(grep -h driver_version $D/mwifiex/*/info 2>/dev/null | head -n 1 | sed 's/.*(\(.*\)).*/\1/')
v=PROBLEM
case "$state/$ps/$hci" in ON/0/*' ready '*) v=OK ;; esac
[ "$(settings get global bluetooth_on 2>/dev/null)" = 0 ] && v='OFF (switched off by the user)'
L "boot check $v: state=${state:-unknown}, $hci, power-save=${ps:-unknown} (0 = off), firmware ${fw:-unknown}, paired=$paired, connected HID=$hid"
exit 0
