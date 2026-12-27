#!/system/bin/sh
# Hand the console's Wi-Fi radio to Android (roadmap T15), without changing the
# frozen initramfs or kernel. mwifiex lacks WIPHY_FLAG_NETNS_OK, so the frozen
# start script's own `iw phy set netns` fails; atv_wifi_netns.ko sets the flag on
# the live wiphy, then the radio moves from the host namespace
# (/dev/atv-host-netns, as the Bluetooth HAL uses) into Android init's namespace.
# Universal: picks whatever Wi-Fi interface the host namespace has. Non-fatal.
say() { sh /system/bin/atv-log atv-wifi "$@"; }  # the one overlay logger
[ "$(getprop persist.atv.wifi_handoff)" = 0 ] && { say 'Wi-Fi handoff disabled (persist.atv.wifi_handoff=0)'; exit 0; }
# Signal bars: wificond needs TX_FAILED, which mwifiex leaves out for a client.
# Permanent module (hooks new radios itself); already loaded is fine.
# Loaded = its /sys/module folder (b306: reading /proc/modules at boot failed
# once with "Invalid argument" while another step loaded a module).
[ -d /sys/module/atv_wifi_stainfo ] ||
 insmod /system/lib/modules/atv/atv_wifi_stainfo.ko ||
 say 'atv_wifi_stainfo.ko failed to load; Wi-Fi works, signal shows as unknown'
H=/dev/atv-host-netns
if ip link show wlan0 >/dev/null 2>&1; then say 'wlan0 already in Android'; exit 0; fi
[ -e "$H" ] || { say 'host network namespace not available; Wi-Fi stays off'; exit 0; }
# Reload so the flag lands on the current wiphy (a card reset creates a new one).
rmmod atv_wifi_netns 2>/dev/null
insmod /system/lib/modules/atv/atv_wifi_netns.ko ||
 { say 'atv_wifi_netns.ko failed to load; Wi-Fi stays off'; exit 0; }
radio=$(nsenter --net=$H -- iw dev 2>/dev/null | awk '$1 == "Interface" && $2 !~ /^p2p/ {print $2; exit}')
[ -n "$radio" ] || { say 'no Wi-Fi interface in the host namespace; Wi-Fi stays off'; exit 0; }
phy=$(nsenter --net=$H -- iw dev "$radio" info 2>/dev/null | awk '$1 == "wiphy" {print $2}')
nsenter --net=$H -- ip link set "$radio" down 2>/dev/null
if [ -n "$phy" ] && nsenter --net=$H -- iw "phy#$phy" set netns 1; then
 [ "$radio" = wlan0 ] || ip link set "$radio" name wlan0
 ip link set wlan0 up
 say "Wi-Fi ($radio on radio $phy) handed to Android"
else
 say "Wi-Fi ($radio on radio ${phy:-unknown}) could not be handed to Android"
fi
exit 0
