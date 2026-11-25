#!/usr/bin/env bash
# Fail if initramfs or launcher still reference USB log export (HDD-only policy).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INITRD="${1:-$ROOT/build/android-tv-assets/initramfs.cpio.xz}"
FORBIDDEN=(usb-report AndroidTV-PS4-logs 'plug in a FAT' 'plug in a USB stick')
FAIL=0

if [[ ! -f "$INITRD" ]]; then
  echo "Missing $INITRD — run a release build first"
  exit 1
fi

python3 - "$INITRD" <<'PY'
import lzma, sys
raw = lzma.decompress(open(sys.argv[1], "rb").read())
needles = [b"usb-report", b"AndroidTV-PS4-logs", b"plug in a FAT", b"plug in a USB"]
bad = [n.decode() for n in needles if n in raw]
if bad:
    print("FAIL: initramfs contains USB log export:", ", ".join(bad))
    sys.exit(1)
if b"GoldHEN FTP" not in raw and b"app/ps4-android/logs" not in raw:
    print("WARN: initramfs missing HDD log path hints")
print("OK: initramfs is HDD-only (no USB log export)")
PY

SRC="$ROOT/releases/release-1.0/runtime/usr/sbin/androidtv-ps4-start"
for needle in "${FORBIDDEN[@]}"; do
  if grep -Fq "$needle" "$SRC" 2>/dev/null; then
    echo "FAIL: $SRC mentions $needle"
    FAIL=1
  fi
done
[[ "$FAIL" -eq 0 ]] || exit 1
echo "OK: androidtv-ps4-start source is HDD-only"