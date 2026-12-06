#!/usr/bin/env bash
# Regenerate build/android-tv-package/boot-inputs.h from build/android-tv-assets/ (no Orbis compile).
# Full build-release.py in Docker still rebuilds boot-payload.bin; this fixes CRC/asset-ID drift after kernel sync.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export ROOT
python3 <<'PY'
import hashlib, os, zlib
from pathlib import Path

root = Path(os.environ["ROOT"])
assets = root / "build/android-tv-assets"
build = root / "build/android-tv-package"
if not assets.is_dir():
    raise SystemExit(f"Missing {assets}")
build.mkdir(parents=True, exist_ok=True)

boot_inputs = []
for prefix, name in [
    ("KERNEL", "bzImage"),
    ("KERNEL_BAIKAL", "bzImage-baikal"),
    ("INITRD", "initramfs.cpio.xz"),
    ("BOOTARGS", "bootargs.txt"),
    ("VRAM", "vram.txt"),
]:
    path = assets / name
    if not path.is_file():
        raise SystemExit(f"Missing asset: {path}")
    data = path.read_bytes()
    boot_inputs += [
        f"#define ATV_{prefix}_BYTES {len(data)}ULL",
        f"#define ATV_{prefix}_CRC32 0x{zlib.crc32(data) & 0xFFFFFFFF:08x}U",
    ]

def sha256_file(path: Path) -> bytes:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.digest()

asset_set = hashlib.sha256()
asset_ids = []
for entry in sorted(assets.iterdir()):
    if not entry.is_file():
        continue
    digest = sha256_file(entry)
    asset_set.update(entry.name.encode() + b"\0" + digest)
    hex32 = digest.hex()[:32]
    asset_ids.append(f'{{"{entry.name}","{hex32}"}}')
boot_inputs.append(f'#define ATV_ASSET_SET_ID "{asset_set.hexdigest()[:32]}"')
boot_inputs.append("#define ATV_ASSET_IDS {" + ",".join(asset_ids) + "}")

out = build / "boot-inputs.h"
out.write_text("\n".join(boot_inputs) + "\n")
print(f"Wrote {out}")
print(boot_inputs[3], boot_inputs[5], sep="\n")
PY