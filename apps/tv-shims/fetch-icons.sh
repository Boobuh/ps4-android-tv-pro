#!/usr/bin/env bash
# Render the real launcher icons of the shim targets ON the console (Android's own
# adaptive-icon rendering) -> tools/tv-shims/icons/<target>.png (gitignored; app
# logos are not committed). Then run build.sh to put them on the banners.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HOST="${PS4_ANDROID_HOST:-10.0.1.6}"; ADB="${ADB:-$ROOT/tools/dl-platform-tools/platform-tools/adb}"
mkdir -p "$ROOT/build/tv-shims" "$ROOT/tools/tv-shims/icons"
docker run --rm -i --platform linux/amd64 -v "$ROOT":/w -w /w ubuntu:24.04 bash -s <<'INNER'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update </dev/null >/dev/null
apt-get -qq install -y aapt apksigner zipalign dalvik-exchange android-sdk-platform-23 default-jdk-headless </dev/null >/dev/null 2>&1
JAR=/usr/lib/android-sdk/platforms/android-23/android.jar; K=/w/tools/tv-shims/shim.keystore; PW=/w/tools/tv-shims/shim.pass
T=$(mktemp -d); mkdir -p $T/classes
javac -nowarn --release 8 -cp $JAR -d $T/classes apps/tv-shims/icondump/src/org/androidtvps4/icondump/Dump.java 2>&1 | grep -v "^warning" || true
dalvik-exchange --dex --output=$T/classes.dex $T/classes
aapt package -f -M apps/tv-shims/icondump/AndroidManifest.xml -I $JAR -F $T/u.apk
(cd $T && aapt add u.apk classes.dex >/dev/null) && zipalign -f 4 $T/u.apk $T/a.apk
apksigner sign --ks "$K" --ks-pass file:"$PW" --out /w/build/tv-shims/icondump.apk $T/a.apk
INNER
targets=$(grep -v '^#' "$ROOT/apps/tv-shims/targets.tsv" | cut -f3 | paste -sd, -)
"$ADB" connect "$HOST:5555" >/dev/null
"$ADB" -s "$HOST:5555" install -r --no-incremental "$ROOT/build/tv-shims/icondump.apk" >/dev/null
"$ADB" -s "$HOST:5555" shell "am start -W -n org.androidtvps4.icondump/.Dump --es pkgs $targets >/dev/null; sleep 2"
for t in ${targets//,/ }; do
	"$ADB" -s "$HOST:5555" shell "cat /data/data/org.androidtvps4.icondump/files/$t.png" > "$ROOT/tools/tv-shims/icons/$t.png"
	echo "icon $t: $(wc -c < "$ROOT/tools/tv-shims/icons/$t.png") bytes"
done
"$ADB" -s "$HOST:5555" uninstall org.androidtvps4.icondump >/dev/null
