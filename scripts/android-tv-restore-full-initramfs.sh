#!/usr/bin/env bash
# Restore full (non-probe) initramfs into build/android-tv-assets and sync SHA pins.
# Probe builds strip Android paths; full repack-runtime then raises Invalid snapshot path.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"

ASSETS="$ROOT/build/android-tv-assets"
FULL="$ASSETS/initramfs.cpio.xz"
META="$ROOT/tmp/android-tv-initramfs-backup"
BACKUP="$META/initramfs.cpio.xz.android-full"
REL="$ROOT/releases/release-1.0"
STAMP="$META/.initramfs-probe-b178"

[[ -f "$BACKUP" ]] || {
	echo "Missing full initramfs backup: $BACKUP" >&2
	echo "Need a pre-probe copy under tmp/android-tv-initramfs-backup/" >&2
	exit 1
}

mkdir -p "$ASSETS" "$META"
cp -p "$BACKUP" "$FULL" 2>/dev/null || cp "$BACKUP" "$FULL"  # shared /Users/Shared owner differs
rm -f "$STAMP"

python3 - "$FULL" "$REL/runtime-inputs.json" "$REL/runtime/manifest.json" <<'PY'
import hashlib, json, sys
from pathlib import Path

full, inputs_path, manifest_path = map(Path, sys.argv[1:])
data = full.read_bytes()
sha = hashlib.sha256(data).hexdigest()

for path in (inputs_path, manifest_path):
    doc = json.loads(path.read_text())
    doc["initramfs_sha256"] = sha
    if path.name == "runtime-inputs.json":
        doc["initramfs_bytes"] = len(data)
        # Probe leaves expanded_* pointing at the stripped tree; clear so repack rewrites.
        doc.pop("expanded_sha256", None)
        doc.pop("expanded_bytes", None)
        doc.pop("changed_entries", None)
    path.write_text(json.dumps(doc, indent=2) + "\n")
print(f"Restored full initramfs {len(data)} bytes sha256={sha}")
print(f"Updated {inputs_path}")
print(f"Updated {manifest_path}")
PY

echo "OK $FULL"
echo "Next: bash scripts/android-tv-repack-initramfs-docker.sh   # if runtime/ text changed"
echo "  or: ATV_SKIP_INITRAMFS_REPACK=0 bash scripts/android-tv-build-live.sh release"
