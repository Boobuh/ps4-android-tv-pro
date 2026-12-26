#!/usr/bin/env bash
# Build TV home-screen shortcut APKs for phone-only apps (see targets.tsv).
# Output: build/tv-shims/<label>.apk  ·  Install: adb install -r build/tv-shims/*.apk
# Signing key: tools/tv-shims/shim.keystore (created on first run, gitignored).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "$ROOT/build/tv-shims" "$ROOT/tools/tv-shims"
docker run --rm -i --platform linux/amd64 -v "$ROOT":/w -w /w ubuntu:24.04 bash -s <<'INNER'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive  # else debconf reads stdin and eats this heredoc
apt-get -qq update </dev/null >/dev/null
apt-get -qq install -y aapt apksigner zipalign dalvik-exchange android-sdk-platform-23 default-jdk-headless python3-pil fonts-dejavu-core </dev/null >/dev/null 2>&1
JAR=/usr/lib/android-sdk/platforms/android-23/android.jar
K=/w/tools/tv-shims/shim.keystore; PW=/w/tools/tv-shims/shim.pass
[ -f "$PW" ] || head -c 24 /dev/urandom | base64 | tr -d '/+=' > "$PW"
[ -f "$K" ] || keytool -genkeypair -keystore "$K" -storepass:file "$PW" -keypass:file "$PW" -alias shim -keyalg RSA -keysize 2048 -validity 36500 -dname "CN=PS4 Android TV shims" >/dev/null 2>&1
T=$(mktemp -d); mkdir -p $T/classes
javac -nowarn --release 8 -cp $JAR -d $T/classes apps/tv-shims/src/org/androidtvps4/tvshim/Launch.java 2>&1 | grep -v "^warning" || true
dalvik-exchange --dex --output=$T/classes.dex $T/classes
# fd 3: tools inside the loop (apksigner/java) must not eat the target rows
while IFS=$'\t' read -r pkg label target rgb bg <&3; do
  [ -n "$pkg" ] || continue
  W=$T/$label; mkdir -p $W/res/drawable
  python3 - "$W/res/drawable/banner.png" "$label" "$rgb" "/w/tools/tv-shims/icons/$target.png" "/w/tools/tv-shims/wordmarks/$target.png" "${bg:-32,33,36}" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFont
import os
out, label, rgb, icon = sys.argv[1], sys.argv[2], tuple(int(x) for x in sys.argv[3].split(',')), sys.argv[4]
wordmark, bg = sys.argv[5], tuple(int(x) for x in sys.argv[6].split(','))
font = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
if os.path.isfile(icon) and os.path.isfile(wordmark):
    # Real icon + the app's own wordmark (cut from its UI by crop_wordmark.py).
    im = Image.new('RGB', (320, 180), bg)
    ic = Image.open(icon).convert('RGBA').resize((92, 92), Image.LANCZOS)
    im.paste(ic, (16, 44), ic)
    wm = Image.open(wordmark).convert('RGBA')
    scale = min(178 / wm.width, 54 / wm.height)
    wm = wm.resize((max(1, int(wm.width * scale)), max(1, int(wm.height * scale))), Image.LANCZOS)
    im.paste(wm, (124 + (180 - wm.width) // 2, 90 - wm.height // 2), wm)
elif os.path.isfile(icon) and os.path.getsize(icon) > 0:
    # Real launcher icon (rendered on the console by fetch-icons.sh) + name.
    im = Image.new('RGB', (320, 180), (32, 33, 36)); d = ImageDraw.Draw(im)
    ic = Image.open(icon).convert('RGBA').resize((112, 112), Image.LANCZOS)
    im.paste(ic, (18, 34), ic)
    size = 34
    while size > 18 and d.textlength(label, font=ImageFont.truetype(font, size)) > 320 - 148 - 12:
        size -= 2
    f = ImageFont.truetype(font, size)
    d.text((146, 90 - size * 0.62), label, font=f, fill='white')
else:
    im = Image.new('RGB', (320, 180), rgb); d = ImageDraw.Draw(im)
    f = ImageFont.truetype(font, 40)
    w = d.textlength(label, font=f); d.text(((320 - w) / 2, 62), label, font=f, fill='white')
im.save(out)
PY
  sed -e "s|@PKG@|$pkg|" -e "s|@LABEL@|$label|" -e "s|@TARGET@|$target|" apps/tv-shims/AndroidManifest.xml.in > $W/AndroidManifest.xml
  aapt package -f -M $W/AndroidManifest.xml -S $W/res -I $JAR -F $W/unsigned.apk
  (cd $T && aapt add $W/unsigned.apk classes.dex >/dev/null)
  zipalign -f 4 $W/unsigned.apk $W/aligned.apk
  apksigner sign --ks "$K" --ks-pass file:"$PW" --out /w/build/tv-shims/$label.apk $W/aligned.apk
  apksigner verify /w/build/tv-shims/$label.apk && echo "BUILT build/tv-shims/$label.apk -> $target"
done 3< <(grep -v '^#' apps/tv-shims/targets.tsv)
INNER
