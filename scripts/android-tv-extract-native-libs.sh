#!/usr/bin/env bash
# Unpack an app's native libraries into its own lib/<arch> folder, as Android
# does for apps that allow extraction. Needed for ARM apps that ship
# extractNativeLibs=false AND load their libraries with Facebook SoLoader
# (React Native, e.g. Discord): under ARM translation SoLoader only searches
# <apk>!/lib/x86 and the empty lib/arm folder, so the app crashes on start with
# "couldn't find DSO to load: libreactnative.so" (2026-12-27). Apps that load
# with System.loadLibrary work from inside the APK; leave them alone.
# An app update reinstalls the app and empties the folder: run this again.
#   bash scripts/android-tv-extract-native-libs.sh <package>      (e.g. com.discord)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_ANDROID_HOST:-10.0.1.6}"
ADB="${ADB:-$ROOT/tools/dl-platform-tools/platform-tools/adb}"
pkg="${1:-}"
log() { printf '[%s] >>> native-libs: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
[[ $pkg =~ ^[A-Za-z0-9_.]+$ ]] || { echo "usage: $0 <package>" >&2; exit 2; }
"$ADB" connect "$HOST:5555" >/dev/null 2>&1 || true
sh_() { "$ADB" -s "$HOST:5555" shell "$1"; }
out=$(sh_ "P=$pkg"'
D=$(pm path $P 2>/dev/null | head -n 1 | sed "s/^package://"); D=${D%/*}
[ -n "$D" ] || { echo "ERROR not installed"; exit 0; }
for l in $D/lib/*; do
 [ -d "$l" ] || continue
 case ${l##*/} in arm) abi=armeabi-v7a ;; arm64) abi=arm64-v8a ;; *) abi=${l##*/} ;; esac
 for a in $D/*.apk; do unzip -l "$a" 2>/dev/null | grep -q "lib/$abi/.*\.so" && unzip -o -j -q "$a" "lib/$abi/*.so" -d "$l"; done
 chown system:system "$l"/*.so 2>/dev/null; chmod 644 "$l"/*.so 2>/dev/null
 echo "OK ${l##*/} ($abi): $(ls "$l" | wc -l) libraries"
done
restorecon -R $D/lib >/dev/null 2>&1
am force-stop $P')
while IFS= read -r line; do log "$pkg: $line"; done <<<"$out"
[[ $out == *ERROR* ]] && exit 1
exit 0
