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
# What changed in the Bluetooth app's saved components since boot (b304):
# Android killed the stack for a "package change" on b301 and b302.
b=/data/misc/atv/bt-components.boot.txt
sh /system/bin/atv-bt-components /data/misc/atv/package-restrictions.boot > $b
if [ -s $b ]; then
 ch=$(sh /system/bin/atv-bt-components | awk -v f=$b 'BEGIN {while ((getline l < f) > 0) old[l] = 1}
  {new[$0] = 1; if (!($0 in old)) a = a " now(" $0 ")"} END {for (l in old) if (!(l in new)) r = r " was(" l ")"; print a r}' | sed 's/com\.android\.bluetooth\.//g')
 L "Bluetooth app components since boot:${ch:- unchanged}"
else
 L 'Bluetooth app components since boot: no boot snapshot'
fi
# On a problem, say why in a second line (b303; b301 and b302 ended OFF after
# Android killed the stack for a "package change" and every restart aborted).
if [ "$v" = PROBLEM ]; then
 mask() { sed -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/<addr>/g'; }
 crashes=$(echo "$d" | sed -n 's/^Bluetooth crashed \([0-9]*\) time.*/\1/p' | head -n 1)
 stop=$(timeout 10 logcat -d -b events 2>/dev/null | grep 'am_kill.*com\.android\.bluetooth' | tail -n 1 | sed 's/.*,\([^],]*\)\]$/\1/' | mask)
 abort=$(timeout 10 logcat -d -b crash 2>/dev/null | awk '/Cmdline: com\.android\.bluetooth/ {b=1} b && /Abort message:/ {m=$0; n++; b=0} END {sub(/.*Abort message: /, "", m); print n+0 " abort(s), last: " m}' | mask)
 L "why: stack crashed ${crashes:-0} time(s); last stop by Android: ${stop:-none}; $abort"
 # Timeline, seconds from the stack's first ON (b306; b305: ON, user unlocked
 # +5.0 s, the app's own MAP/OPP/PBAP unlock handlers +14.3 s, killed for
 # "change com.android.bluetooth" 75 ms later).
 tl=$(timeout 10 logcat -d -b main -b system -b events 2>/dev/null | awk '
  function t(x, a) {split(x, a, ":"); return a[1] * 3600 + a[2] * 60 + a[3]}
  !on && /BluetoothManagerService: MESSAGE_BLUETOOTH_STATE_CHANGE: TURNING_ON > ON/ {on = t($2)}
  on && !un && /BluetoothManagerService: MESSAGE_USER_UNLOCKED/ {un = t($2)}
  on && !ap && /Bluetooth(Opp|Map|Pbap)Service: Unlocked userId/ {ap = t($2)}
  on && !ki && /am_kill.*com\.android\.bluetooth/ {ki = t($2); sub(/.*,/, "", $0); sub(/\]$/, "", $0); why = $0}
  END {
   if (!on) {print "stack never reached ON"; exit}
   r = "stack ON +0.0 s"
   if (un) r = r sprintf("; user unlocked +%.1f s", un - on)
   if (ap) r = r sprintf("; Bluetooth app unlock handlers +%.1f s", ap - on)
   if (ki) r = r sprintf("; killed (%s) +%.1f s", why, ki - on)
   print r
  }' | mask)
 L "timeline: ${tl:-no Bluetooth events in the logs}"
fi
exit 0
