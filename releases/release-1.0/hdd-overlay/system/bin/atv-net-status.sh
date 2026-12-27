#!/system/bin/sh
# Per-boot network proof (read-only: changes nothing). User rule: with LAN and
# Wi-Fi both up, LAN is the default and Wi-Fi only the fallback. After boot,
# log which network Android uses as default, which ones are validated, the
# Private DNS mode and Wi-Fi power-save (atv-wifi-powersave keeps it off for
# Bluetooth). No SSID, address or MAC goes to the logs.
# Kill switch: setprop persist.atv.net_status 0. Universal, bounded, never fails.
L() { sh /system/bin/atv-log atv-net "$@"; }
[ "$(getprop persist.atv.net_status)" = 0 ] && { L 'status check disabled (persist.atv.net_status=0)'; exit 0; }
def() { dumpsys connectivity 2>/dev/null | awk '/Active default network:/ {print $4; exit}'; }
n=0; until [ -n "$(def)" ] && [ "$(def)" != none ] || [ $n -ge 90 ]; do sleep 3; n=$((n+3)); done
d=$(dumpsys connectivity 2>/dev/null)
id=$(echo "$d" | awk '/Active default network:/ {print $4; exit}')
deft=$(echo "$d" | grep -m 1 "NetworkAgentInfo{network{$id}" | sed -n 's/.*ni{\([A-Za-z]*\) .*/\1/p')
eth=$(echo "$d" | grep -c 'NetworkAgentInfo{.*ni{Ethernet CONNECTED.*IS_VALIDATED')
wifi=$(echo "$d" | grep -c 'NetworkAgentInfo{.*ni{WIFI CONNECTED.*IS_VALIDATED')
v=PROBLEM
case "$eth/$deft" in
 0/WIFI) v='OK (Wi-Fi fallback: no validated LAN)' ;;
 0/*) ;;
 */Ethernet) v='OK (LAN first)' ;;
esac
ps=$(iw dev wlan0 get power_save 2>/dev/null | sed 's/^Power save: //')
L "network check $v: default=${deft:-none}, validated LAN=$eth Wi-Fi=$wifi, private DNS=$(settings get global private_dns_mode 2>/dev/null), wlan0 power-save=${ps:-n/a}"
exit 0
