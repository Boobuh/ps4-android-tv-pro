#!/system/bin/sh
# Fast, reliable DNS out of the box. Home routers often answer Android's
# parallel lookups slowly or drop one (3-7 s per name, timeouts), and Google
# sign-in then fails with a generic "Something went wrong" (2026-12-27). If the
# user never chose a Private DNS setting and dns.google answers over DNS-over-
# TLS (port 853), use it. A user's own choice is never overridden. If this
# script set dns.google earlier and port 853 is blocked on the current network,
# it undoes its own setting (strict mode would otherwise break all DNS).
# Marker: settings global atv_dns_autofix=1. Universal, non-fatal, once per boot.
L() { sh /system/bin/atv-log atv-dns "$@"; }
mode=$(settings get global private_dns_mode 2>/dev/null)
ours=$(settings get global atv_dns_autofix 2>/dev/null)
if [ "$ours" != 1 ]; then
 case "$mode" in
  null|'') ;;
  *) L "Private DNS chosen by the user ($mode); leaving it"; exit 0 ;;
 esac
fi
# Wait for a network (Ethernet or Wi-Fi) for up to 120 s.
i=0
until ip route get 8.8.8.8 >/dev/null 2>&1 || [ $i -ge 120 ]; do sleep 2; i=$((i+2)); done
reach=
for host in 8.8.8.8 8.8.4.4; do
 echo | timeout 5 toybox nc $host 853 >/dev/null 2>&1 && { reach=$host; break; }
done
if [ -n "$reach" ]; then
 settings put global private_dns_specifier dns.google
 settings put global private_dns_mode hostname
 settings put global atv_dns_autofix 1
 L "DNS-over-TLS to dns.google reachable ($reach:853); Private DNS is dns.google"
elif [ "$ours" = 1 ]; then
 settings delete global private_dns_mode
 settings delete global private_dns_specifier
 settings delete global atv_dns_autofix
 L 'dns.google:853 blocked on this network; removed the dns.google setting this script made'
else
 L 'dns.google:853 not reachable on this network; DNS left unchanged'
fi
exit 0
