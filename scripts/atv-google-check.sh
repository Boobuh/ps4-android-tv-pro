#!/usr/bin/env bash
# Google sign-in check for Android TV on the PS4 (the one procedure). Prints, on
# this computer only (never into logs or the repo):
#  - the Google Services Framework ID to register at
#    https://www.google.com/android/uncertified (needed: the build's fingerprint
#    is not a certified device, and Google may refuse sign-in until registered);
#  - Private DNS mode and the DNS resolver's error/timeout counts (slow router
#    DNS made the sign-in page fail with net::ERR_NAME_NOT_RESOLVED, shown as a
#    generic "Something went wrong");
#  - whether a Google account is signed in, and the last sign-in page error.
#   bash scripts/atv-google-check.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_ANDROID_HOST:-10.0.1.6}"
ADB="${ADB:-$ROOT/tools/dl-platform-tools/platform-tools/adb}"
D="$HOST:5555"
"$ADB" connect "$D" >/dev/null 2>&1 || true
"$ADB" -s "$D" root >/dev/null 2>&1 || true
sleep 2; "$ADB" connect "$D" >/dev/null 2>&1 || true
"$ADB" -s "$D" shell '
gsf=$(sqlite3 /data/data/com.google.android.gsf/databases/gservices.db "select value from main where name=\"android_id\";" 2>/dev/null)
echo "GSF ID (register at https://www.google.com/android/uncertified): ${gsf:-unknown}"
echo "Build fingerprint: $(getprop ro.build.fingerprint)"
echo "Private DNS: mode=$(settings get global private_dns_mode) host=$(settings get global private_dns_specifier)"
echo "DNS resolver (total, rcodes) per server:"
dumpsys dnsresolver 2>/dev/null | grep -E "^ +[0-9a-f.:\[\]]+:53 \(" | sed "s/^ */  /"
echo "Google accounts: $(dumpsys account 2>/dev/null | grep -c "type=com.google")"
e=$(logcat -d 2>/dev/null | grep -E "MinuteMaid.*Error|ERR_NAME|ERR_" | tail -1)
echo "Last sign-in page error: ${e:-none in the current log}"
' 2>&1 | grep -vE '^Mesa |^Please report|^$'
