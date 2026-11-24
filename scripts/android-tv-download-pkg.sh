#!/usr/bin/env bash
# Download official Android-TV-for-PS4-1.1-b132.pkg (verify SHA256).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${ROOT}/downloads/Android-TV-for-PS4-1.1-b132.pkg"
EXPECTED_SIZE=3123380224
EXPECTED_SHA=092b97255e12e6a6fbe4049b170c3a32acf0c9ecf2b6574c46deb48d8ae67286
URL="${ATV_PKG_URL:-https://download1940.mediafire.com/5d0fd8diux8xvii/Android-TV-for-PS4-1.1-b132.pkg}"

mkdir -p "${ROOT}/downloads"
if [[ -f "$DEST" ]]; then
  size=$(wc -c < "$DEST" | tr -d ' ')
  sha=$(shasum -a 256 "$DEST" | awk '{print $1}')
  if [[ "$size" == "$EXPECTED_SIZE" && "$sha" == "$EXPECTED_SHA" ]]; then
    echo "OK $DEST"
    exit 0
  fi
  echo "Incomplete or wrong hash (size=$size sha=$sha) — re-downloading"
fi

echo "Downloading to $DEST ($(numfmt --to=iec-i --suffix=B "$EXPECTED_SIZE" 2>/dev/null || echo "$EXPECTED_SIZE bytes"))"
curl -fL --progress-bar -o "$DEST.part" "$URL"
mv "$DEST.part" "$DEST"
sha=$(shasum -a 256 "$DEST" | awk '{print $1}')
size=$(wc -c < "$DEST" | tr -d ' ')
[[ "$size" == "$EXPECTED_SIZE" ]] || { echo "Wrong size $size"; exit 1; }
[[ "$sha" == "$EXPECTED_SHA" ]] || { echo "Wrong SHA256 $sha"; exit 1; }
echo "Verified $DEST"