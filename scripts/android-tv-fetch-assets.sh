#!/usr/bin/env bash
# Pull Android TV boot assets from GoldHEN FTP + place under build/android-tv-assets/.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_HOST:-10.0.1.23}"
PORT="${PS4_FTP_PORT:-2121}"
OUT="${ROOT}/build/android-tv-assets"
BASE="/user/app/ps4-android"

mkdir -p "$OUT"
for f in bzImage bzImage-baikal initramfs.cpio.xz bootargs.txt vram.txt; do
  echo "GET $BASE/boot/$f"
  curl -fsS -o "$OUT/$f" "ftp://${HOST}:${PORT}/${BASE}/boot/$f"
done

# Install tree on console (not in boot/)
for f in data-gib.txt system.sfs libgallium-baseline.so ndk-translation.tar.gz bundled-apps.sfs mt7668-wifi.tar.gz; do
  echo "GET $BASE/$f"
  if curl -fsS -o "$OUT/$f" "ftp://${HOST}:${PORT}/${BASE}/$f"; then
    :
  elif [[ -f "$ROOT/downloads/android-tv/$f" ]]; then
    cp "$ROOT/downloads/android-tv/$f" "$OUT/"
    echo "STAGED $f from downloads/android-tv/"
  else
    echo "MISSING $f"
  fi
done

# linux.elf only ships inside PKG assets — use downloads/ or extract PKG
if [[ -f "$ROOT/downloads/android-tv/linux.elf" ]]; then
  cp "$ROOT/downloads/android-tv/linux.elf" "$OUT/"
elif [[ -f "$ROOT/downloads/Android-TV-for-PS4-1.1-b132.pkg" ]]; then
  echo "Need PkgTool.Core pkg_extract for linux.elf (see scripts/android-tv-extract-pkg.sh)"
else
  echo "MISSING linux.elf — extract from Android-TV PKG"
fi

ls -la "$OUT"
python3 -c "
import hashlib
from pathlib import Path
p=Path('$OUT')
for x in sorted(p.iterdir()):
    if x.is_file():
        h=hashlib.sha256(x.read_bytes()).hexdigest()
        print(f'{x.name:30} {x.stat().st_size:>12}  {h[:16]}…')
"