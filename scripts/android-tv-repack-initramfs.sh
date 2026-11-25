#!/usr/bin/env bash
# Re-embed vendor/runtime changes into initramfs.cpio.xz (HDD-only logging, etc.).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/atv-repack-prereqs.sh
source "$ROOT/scripts/lib/atv-repack-prereqs.sh"
atv_repack_ensure_tools "$ROOT"
REL="${ROOT}/releases/release-1.0"
ASSETS="${ROOT}/build/android-tv-assets"
ADDITIONS="${ROOT}/build/android-tv-runtime-additions"
OUT="${ROOT}/build/android-tv-assets-repacked"

[[ -f "$ASSETS/initramfs.cpio.xz" ]] || { echo "Missing $ASSETS/initramfs.cpio.xz"; exit 1; }
[[ -d "$REL/runtime" ]] || { echo "Missing $REL/runtime"; exit 1; }

bootstrap_additions() {
  local manifest="$REL/runtime-additions.json"
  [[ -f "$manifest" ]] || return 0
  python3 - "$manifest" "$ASSETS" "$ADDITIONS" <<'PY'
import json, lzma, shutil, subprocess, sys, tarfile, tempfile
from pathlib import Path

manifest, assets, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
items = json.loads(manifest.read_text())["files"]
initrd = lzma.decompress((assets / "initramfs.cpio.xz").read_bytes())
wifi = assets / "mt7668-wifi.tar.gz"
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp) / "cpio"
    root.mkdir()
    proc = subprocess.run(
        ["cpio", "-id", "--no-absolute-filenames"],
        input=initrd,
        cwd=root,
        capture_output=True,
        check=True,
    )
    drive = {}
    if wifi.is_file():
        with tarfile.open(wifi, "r:gz") as tar:
            for m in tar.getmembers():
                if m.isfile():
                    drive[m.name] = tar.extractfile(m).read()
    for relpath, meta in items.items():
        dest = out / relpath
        if dest.is_file():
            continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        if meta.get("location") == "drive":
            data = drive.get(relpath)
        else:
            src = root / relpath
            data = src.read_bytes() if src.is_file() else None
        if data is None:
            raise SystemExit(f"missing addition blob: {relpath}")
        dest.write_bytes(data)
PY
}

rm -rf "$OUT"
mkdir -p "$OUT" "$ADDITIONS"
if [[ -z "$(find "$ADDITIONS" -type f 2>/dev/null | head -1)" ]]; then
  echo "Bootstrapping runtime additions from current assets…"
  bootstrap_additions
fi

python3 "$REL/repack-runtime.py" \
  --assets "$ASSETS" \
  --output "$OUT" \
  --runtime-tree "$REL/runtime" \
  --additions "$ADDITIONS"

cp -f "$OUT/initramfs.cpio.xz" "$ASSETS/initramfs.cpio.xz"
[[ -f "$OUT/mt7668-wifi.tar.gz" ]] && cp -f "$OUT/mt7668-wifi.tar.gz" "$ASSETS/mt7668-wifi.tar.gz"

bash "$ROOT/scripts/android-tv-verify-hdd-only.sh" "$ASSETS/initramfs.cpio.xz"

echo "Updated $ASSETS/initramfs.cpio.xz (see $REL/runtime-inputs.json)"