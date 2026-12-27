#!/system/bin/sh
# Bluetooth self-heal (roadmap T5), ported from ps4-linux-pro's proven
# ps4-bt-heal.sh (2026-12-22): when btmrvl's first start fails
# ("module_cfg_cmd(f1) failed", hci0 never finishes setup), rebind ONLY the
# card's Bluetooth function (SDIO fn2, btmrvl_sdio). Wi-Fi (fn1) is never
# touched, and neither is the SD host: unbinding sdhci-pci oopses the 5.4
# neocine kernel (linux-pro NEVER-AGAIN). At most 3 rebinds, then the
# Bluetooth HAL is restarted and Bluetooth switched on, unless the user turned
# it off. Kill switch: setprop persist.atv.bt_heal 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-bt "$@"; }
[ "$(getprop persist.atv.bt_heal)" = 0 ] && { L 'disabled (persist.atv.bt_heal=0)'; exit 0; }
# Two triggers (after the Wi-Fi handoff, or at boot completion): run once per boot.
[ "$(getprop atv.bt_heal.ran)" = 1 ] && exit 0
setprop atv.bt_heal.ran 1
D=/sys/kernel/debug
DRV=/sys/bus/sdio/drivers/btmrvl_sdio
[ -d $D/bluetooth ] || mount -t debugfs debugfs $D 2>/dev/null
# One SDIO card: wait until the Wi-Fi handoff (same card) has finished.
i=0
while [ "$(getprop init.svc.atv-wifi-handoff)" = running ] && [ $i -lt 60 ]; do sleep 1; i=$((i+1)); done
ready() { for h in $D/bluetooth/hci*/hci_version; do [ -e "$h" ] && return 0; done; return 1; }
wait_ready() { n=0; until ready || [ $n -ge "$1" ]; do sleep 1; n=$((n+1)); done; ready; }
bt_func() {
 for f in $DRV/mmc*:*:2 /sys/bus/sdio/devices/mmc*:*:2; do
  [ -e "$f" ] && { basename "$f"; return; }
 done
}
healed=0
if wait_ready 30; then
 L "controller ready (HCI version $(cat $D/bluetooth/hci*/hci_version 2>/dev/null | head -n 1))"
else
 for try in 1 2 3; do
  fn=$(bt_func)
  [ -n "$fn" ] || { L 'no Bluetooth SDIO function (fn2) present; nothing to rebind'; exit 0; }
  L "controller not ready (try $try of 3); rebinding btmrvl_sdio on $fn"
  [ -e "$DRV/$fn" ] && echo "$fn" > $DRV/unbind 2>/dev/null
  sleep 2
  echo "$fn" > $DRV/bind 2>/dev/null || L "bind $fn failed"
  if wait_ready 20; then healed=1; L "controller back after $try rebind(s)"; break; fi
 done
 ready || { L 'controller still not ready after 3 rebinds; Bluetooth stays off until the next boot'; exit 0; }
fi
n=0; until [ "$(getprop sys.boot_completed)" = 1 ] || [ $n -ge 300 ]; do sleep 2; n=$((n+2)); done
[ "$(settings get global bluetooth_on 2>/dev/null)" = 0 ] && { L 'Bluetooth switched off by the user; leaving it off'; exit 0; }
[ $healed = 1 ] && { L 'restarting the Bluetooth HAL for the new controller'; setprop ctl.restart vendor.bluetooth-1-1; sleep 3; }
for try in 1 2 3; do
 dumpsys bluetooth_manager 2>/dev/null | grep -qE '^ +state: ON' && { L "Bluetooth is on (check $try)"; exit 0; }
 L "Bluetooth is not on; enabling (try $try of 3)"
 cmd bluetooth_manager enable >/dev/null 2>&1
 sleep 15
done
L 'Bluetooth still off after 3 tries'
exit 0
