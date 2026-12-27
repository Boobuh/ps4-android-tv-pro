#!/system/bin/sh
# Bluetooth recovery (roadmap T5). When the stack fails at boot (no working HCI
# device yet), Android waits 90 minutes before it retries. This waits until the
# kernel's hci0 has finished its setup (debugfs hci_version appears only then),
# and if Bluetooth should be on but is not, switches it on, at most 3 times.
# Respects a user who turned Bluetooth off (bluetooth_on=0). Universal, non-fatal.
L() { sh /system/bin/atv-log atv-bt "$@"; }
D=/sys/kernel/debug
[ -d $D/bluetooth ] || mount -t debugfs debugfs $D 2>/dev/null
i=0
until [ -e $D/bluetooth/hci0/hci_version ] || [ $i -ge 120 ]; do sleep 1; i=$((i+1)); done
if [ ! -e $D/bluetooth/hci0/hci_version ]; then
 if [ -e /sys/class/bluetooth/hci0 ]; then
  L "hci0 exists but never finished setup in 120 s (controller firmware not answering); Bluetooth stays off"
 else
  L 'no Bluetooth controller (hci0) after 120 s; Bluetooth stays off'
 fi
 exit 0
fi
L "hci0 ready after ${i} s (HCI version $(cat $D/bluetooth/hci0/hci_version 2>/dev/null))"
[ "$(settings get global bluetooth_on 2>/dev/null)" = 0 ] && { L 'Bluetooth switched off by the user; leaving it off'; exit 0; }
for try in 1 2 3; do
 if dumpsys bluetooth_manager 2>/dev/null | grep -qE '^ +state: ON'; then
  L "Bluetooth is on (check $try)"
  exit 0
 fi
 L "Bluetooth is not on; enabling (try $try of 3)"
 cmd bluetooth_manager enable >/dev/null 2>&1
 sleep 15
done
dumpsys bluetooth_manager 2>/dev/null | grep -qE '^ +state: ON' && L 'Bluetooth is on' || L 'Bluetooth still off after 3 tries'
exit 0
