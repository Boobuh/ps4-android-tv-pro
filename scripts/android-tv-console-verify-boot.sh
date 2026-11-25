#!/usr/bin/env bash
# Pull installed boot/ from PS4 FTP and verify sizes + CRC32 vs local boot-inputs.h (this repo build).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_HOST:-10.0.1.23}"
PORT="${PS4_FTP_PORT:-2121}"
HDR="${ROOT}/build/android-tv-package/boot-inputs.h"
BID="${ROOT}/releases/release-1.0/source/build-id.h"
OUT="${ROOT}/tmp/ps4-ftp-boot-check"
REMOTE_BASE="/user/app/ps4-android"

mkdir -p "$OUT"
if [[ ! -f "$HDR" ]]; then
  echo "Missing $HDR — run a release build first" >&2
  exit 2
fi

BOOT_FILES=(bzImage bzImage-baikal initramfs.cpio.xz bootargs.txt vram.txt)
for f in "${BOOT_FILES[@]}"; do
  curl -sf --connect-timeout 5 -m 300 -o "$OUT/$f" "ftp://${HOST}:${PORT}${REMOTE_BASE}/boot/${f}"
done
curl -sf --connect-timeout 5 -m 30 -o "$OUT/package-build-id" "ftp://${HOST}:${PORT}${REMOTE_BASE}/package-build-id" || true

python3 - "$HDR" "$BID" "$OUT" <<'PY'
import re, sys, zlib
from pathlib import Path

hdr, bid_path, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
text = hdr.read_text()

def read_def(prefix):
    bm = re.search(rf"ATV_{prefix}_BYTES (\d+)ULL", text)
    cm = re.search(rf"ATV_{prefix}_CRC32 0x([0-9a-f]+)U", text)
    if not bm or not cm:
        return None, None
    return int(bm.group(1)), int(cm.group(1), 16)

build_id = None
if bid_path.is_file():
    m = re.search(r'#define ATV_BUILD_ID "([^"]+)"', bid_path.read_text())
    build_id = m.group(1) if m else None

specs = [
    ("KERNEL", "bzImage"),
    ("KERNEL_BAIKAL", "bzImage-baikal"),
    ("INITRD", "initramfs.cpio.xz"),
    ("BOOTARGS", "bootargs.txt"),
    ("VRAM", "vram.txt"),
]

fail = 0
print(f"local boot-inputs.h: {hdr}")
if build_id:
    print(f"local PKG build id: {build_id}")
stamp = out / "package-build-id"
if stamp.is_file():
    got = stamp.read_text().strip()
    print(f"console package-build-id: {got!r}")
    if build_id and got != build_id:
        print(f"MISMATCH: console stamp != local build ({build_id})")
        fail = 1
    elif build_id:
        print("OK: package-build-id matches local build-id.h")

for prefix, name in specs:
    exp_b, exp_c = read_def(prefix)
    p = out / name
    if exp_b is None:
        print(f"SKIP: no ATV_{prefix}_* in boot-inputs.h (regenerate release)")
        continue
    if not p.is_file():
        print(f"FAIL: missing ftp {name}")
        fail = 1
        continue
    data = p.read_bytes()
    crc = zlib.crc32(data) & 0xFFFFFFFF
    ok = len(data) == exp_b and crc == exp_c
    tag = "OK" if ok else "MISMATCH"
    print(f"{tag}: {name} bytes={len(data)} crc=0x{crc:08x} expected bytes={exp_b} crc=0x{exp_c:08x}")
    if not ok:
        fail = 1

if fail:
    print("\nHDD boot/ does not match this repo PKG. Install latest PKG and open Android TV once.", file=sys.stderr)
    raise SystemExit(1)
print("\nAll checked boot files match local boot-inputs.h")
PY