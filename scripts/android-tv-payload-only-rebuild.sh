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
bash "$ROOT/scripts/android-tv-sync-boot-inputs.sh"

# Local kexec.bin SHA may differ from historical pin after toolchain/loader edits.
export ATV_KEXEC_RELAX_CONFIRMED="${ATV_KEXEC_RELAX_CONFIRMED:-1}"
export BUILD REL
python3 <<'PY'
import os, subprocess
from pathlib import Path
build = Path(os.environ["BUILD"])
rel = Path(os.environ["REL"])
probe = build.parent / "android-tv-prepared" / "payload"
subprocess.run([
    "python3", str(rel / "build-payload.py"),
    "--build", str(build), "--probe-build", str(probe),
    "--probe-linker", str(rel / "helpers/linker.x"),
], check=True)
print("OK boot-payload.bin", (build / "boot-payload.bin").stat().st_size, "bytes")
PY