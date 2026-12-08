#!/usr/bin/env bash
# Embed releases/release-1.0/runtime-r2/init into build/android-tv-assets/initramfs.cpio.xz
# (R2 neocine rescue). b237+: HDD bootstrap/kernel logs under /user/app/ps4-android/logs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"
INIT_SRC="$ROOT/releases/release-1.0/runtime-r2/init"
ASSETS="$ROOT/build/android-tv-assets"
XZ="$ASSETS/initramfs.cpio.xz"
[[ -f "$INIT_SRC" ]] || { echo "Missing $INIT_SRC"; exit 1; }
[[ -f "$XZ" ]] || { echo "Missing $XZ"; exit 1; }

python3 - "$INIT_SRC" "$XZ" <<'PY'
import lzma, pathlib, sys, zlib

init_path = pathlib.Path(sys.argv[1])
xz_path = pathlib.Path(sys.argv[2])
new_init = init_path.read_bytes()
if not new_init.startswith(b"#!/bin/sh"):
    raise SystemExit("init must be a shell script")
raw = lzma.decompress(xz_path.read_bytes())

def emit_entry(buf: bytearray, name_s: str, mode: int, payload: bytes) -> None:
    name_b = name_s.encode() + b"\0"
    while len(buf) & 3:
        buf.append(0)
    h = bytearray(b"070701")

    def hex8(v: int) -> None:
        h.extend(f"{v:08x}".encode())

    hex8(0)
    hex8(mode)
    hex8(0)
    hex8(0)
    hex8(1)
    hex8(0)
    hex8(len(payload))
    hex8(0)
    hex8(0)
    hex8(0)
    hex8(0)
    hex8(len(name_b))
    hex8(0)
    buf.extend(h)
    buf.extend(name_b)
    while len(buf) & 3:
        buf.append(0)
    buf.extend(payload)
    while len(buf) & 3:
        buf.append(0)

out = bytearray()
off = 0
replaced = False
while True:
    nxt = raw.find(b"070701", off)
    if nxt < 0:
        break
    off = nxt
    header = raw[off : off + 110]
    namesize = int(header[94:102], 16)
    filesize = int(header[54:62], 16)
    name_off = off + 110
    name = raw[name_off : name_off + namesize].split(b"\0", 1)[0].decode("ascii", "replace")
    data_off = (name_off + namesize + 3) // 4 * 4
    next_off = (data_off + filesize + 3) // 4 * 4
    if name in ("init", "./init"):
        mode = int(header[14:22], 16)
        emit_entry(out, name, mode, new_init)
        replaced = True
    else:
        out.extend(raw[off:next_off])
    if name == "TRAILER!!!":
        break
    off = next_off

if not replaced:
    raise SystemExit("failed to replace ./init in cpio")

filt = [{"id": lzma.FILTER_LZMA2, "preset": 9}]
data = lzma.compress(bytes(out), format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, filters=filt)
raw2 = lzma.decompress(data)
if b"atv_r2_hdd_log" not in raw2:
    raise SystemExit("patched init missing atv_r2_hdd_log")
xz_path.write_bytes(data)
print(f"Updated {xz_path} size={len(data)} crc32={zlib.crc32(data) & 0xffffffff:#x}")
PY

bash "$ROOT/scripts/android-tv-verify-hdd-only.sh" "$XZ"
echo "Done. Package with ATV_SKIP_INITRAMFS_REPACK=1 ATV_SKIP_INITRAMFS_PIN=1"
