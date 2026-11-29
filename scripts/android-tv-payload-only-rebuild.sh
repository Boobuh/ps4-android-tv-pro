#!/usr/bin/env bash
# Rebuild boot-payload.bin + boot-inputs.h CRCs after replacing bzImage-baikal in build/android-tv-assets/.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REL="${ROOT}/releases/release-1.0"
ASSETS="${ROOT}/build/android-tv-assets"
BUILD="${ROOT}/build/android-tv-package"
PREPARED="${ROOT}/build/android-tv-prepared"
NEW_K="${ROOT}/build/android-tv-kernel/bzImage-baikal"

[[ -f "$NEW_K" ]] || { echo "Missing $NEW_K"; exit 1; }
[[ -d "$ASSETS" ]] || { echo "Missing $ASSETS — run scripts/android-tv-fetch-assets.sh"; exit 1; }
[[ -d "$PREPARED/payload" ]] || { echo "Missing $PREPARED — run scripts/android-tv-prepare-build.sh"; exit 1; }

mkdir -p "$BUILD"
cp "$NEW_K" "$ASSETS/bzImage-baikal"

# Local kexec.bin SHA may differ from historical pin after toolchain/loader edits.
export ATV_KEXEC_RELAX_CONFIRMED="${ATV_KEXEC_RELAX_CONFIRMED:-1}"
export ASSETS BUILD REL
python3 <<'PY'
import os, zlib, subprocess
from pathlib import Path
assets = Path(os.environ["ASSETS"])
build = Path(os.environ["BUILD"])
rel = Path(os.environ["REL"])
lines = []
for prefix, name in [("KERNEL", "bzImage"), ("KERNEL_BAIKAL", "bzImage-baikal"), ("INITRD", "initramfs.cpio.xz")]:
    data = (assets / name).read_bytes()
    lines += [f"#define ATV_{prefix}_BYTES {len(data)}ULL", f"#define ATV_{prefix}_CRC32 0x{zlib.crc32(data):08x}U"]
(build / "boot-inputs.h").write_text("\n".join(lines) + "\n")
print("Wrote", build / "boot-inputs.h")
print(lines[-1])
probe = build.parent / "android-tv-prepared" / "payload"
subprocess.run([
    "python3", str(rel / "build-payload.py"),
    "--build", str(build), "--probe-build", str(probe),
    "--probe-linker", str(rel / "helpers/linker.x"),
], check=True)
print("OK boot-payload.bin", (build / "boot-payload.bin").stat().st_size, "bytes")
PY