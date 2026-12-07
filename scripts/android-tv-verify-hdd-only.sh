#!/usr/bin/env bash
# Fail if initramfs or launcher still reference USB storage/log export (HDD-only policy).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INITRD="${1:-$ROOT/build/android-tv-assets/initramfs.cpio.xz}"
# Storage/log export phrases only — not DualShock "USB CONTROLLER" artwork or btusb.
FORBIDDEN=(
  usb-report
  AndroidTV-PS4-logs
  AndroidTV-PS4-startup-logs
  '/mnt/usb'
  'plug in a FAT'
  'plug in a USB stick'
  'exFAT USB'
  'copy logs to a USB'
)
FAIL=0

if [[ ! -f "$INITRD" ]]; then
  echo "Missing $INITRD — run a release build first"
  exit 1
fi

python3 - "$INITRD" <<'PY'
import lzma, sys
raw = lzma.decompress(open(sys.argv[1], "rb").read())
needles = [
    b"usb-report",
    b"AndroidTV-PS4-logs",
    b"AndroidTV-PS4-startup-logs",
    b"/mnt/usb",
    b"plug in a FAT",
    b"plug in a USB",
    b"exFAT USB",
    b"copy logs to a USB",
]
bad = [n.decode() for n in needles if n in raw]
if bad:
    print("FAIL: initramfs contains USB storage/log export:", ", ".join(bad))
    sys.exit(1)
if b"app/ps4-android/logs" not in raw and b"GoldHEN FTP" not in raw:
    print("WARN: initramfs missing HDD log path hints")
# Require partition-27 HDD selection language in full start script when present.
if b"androidtv-ps4-start" in raw or b"Waiting for internal PS4 disk" in raw:
    if b"partition 27" not in raw and b"/dev/" not in raw:
        print("WARN: expected internal disk / p27 hints in start script")
print("OK: initramfs is HDD-only (no USB storage/log export)")
PY

check_src() {
  local src="$1"
  [[ -f "$src" ]] || return 0
  local needle
  for needle in "${FORBIDDEN[@]}"; do
    if grep -Fq "$needle" "$src" 2>/dev/null; then
      echo "FAIL: $src mentions $needle"
      FAIL=1
    fi
  done
}

check_src "$ROOT/releases/release-1.0/runtime/usr/sbin/androidtv-ps4-start"
check_src "$ROOT/releases/release-1.0/runtime/opt/androidtv-ps4/autoboot.sh"
check_src "$ROOT/releases/release-1.0/runtime-probe/init"
[[ "$FAIL" -eq 0 ]] || exit 1
echo "OK: androidtv-ps4-start / autoboot / probe init are HDD-only"
