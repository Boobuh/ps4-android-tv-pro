# shellcheck shell=bash
# Runtime / initramfs manifest guards (avoid opaque repack-runtime failures).
atv_runtime_detect_probe_initramfs() {
	# Exit 0 if asset looks like probe (stripped Android text paths).
	local root="${1:?repo root}"
	local initramfs="${root}/build/android-tv-assets/initramfs.cpio.xz"
	local stamp="${root}/tmp/android-tv-initramfs-backup/.initramfs-probe-b178"
	[[ -f "$initramfs" ]] || return 1
	[[ -f "$stamp" ]] && return 0
	python3 - "$root" "$initramfs" <<'PY'
import lzma, runpy, sys
from pathlib import Path
root, initramfs = Path(sys.argv[1]), Path(sys.argv[2])
rel = root / "releases/release-1.0"
snap = __import__("json").loads((rel / "runtime/manifest.json").read_text())
tf = snap.get("text_files") or {}
names = list(tf.keys()) if isinstance(tf, dict) else list(tf)
api = runpy.run_path(str(rel / "prepare-runtime.py"))
entries = api["unpack"](lzma.decompress(initramfs.read_bytes()))
missing = [n for n in names if n not in entries]
# Probe keeps busybox bits but drops opt/androidtv-ps4 + usr/sbin scripts.
sys.exit(0 if len(missing) >= max(3, len(names) // 2) else 1)
PY
}

atv_runtime_preflight() {
	local root="${1:?repo root}"
	local assets="${root}/build/android-tv-assets"
	local rel="${root}/releases/release-1.0"
	local manifest="${rel}/runtime/manifest.json"
	local inputs="${rel}/runtime-inputs.json"
	local initramfs="${assets}/initramfs.cpio.xz"
	[[ -f "$manifest" && -f "$inputs" ]] || return 0
	[[ -f "$initramfs" ]] || return 0

	# Probe cpio must never be treated as the full-runtime parent for repack.
	# ATV_INITRAMFS_PROBE=1 builds probe after skipping full repack (see docker-release).
	if [[ "${ATV_INITRAMFS_PROBE:-}" != 1 ]] && atv_runtime_detect_probe_initramfs "$root"; then
		if [[ "${ATV_SKIP_INITRAMFS_REPACK:-}" == 1 ]]; then
			echo "probe initramfs in assets with ATV_SKIP_INITRAMFS_REPACK=1 (packaging as-is)"
		else
			cat >&2 <<EOF
ERROR: build/android-tv-assets/initramfs.cpio.xz is a probe (stripped) initramfs.
Full repack needs the Android runtime parent, or you get:
  ValueError / Invalid snapshot path
Fix:
  bash scripts/android-tv-restore-full-initramfs.sh
Or for another probe PKG only:
  ATV_INITRAMFS_PROBE=1 bash scripts/android-tv-build-live.sh release
EOF
			exit 1
		fi
	fi

	local asset_sha manifest_sha inputs_sha
	asset_sha="$(shasum -a 256 "$initramfs" | awk '{print $1}')"
	manifest_sha="$(python3 -c "import json;print(json.load(open('$manifest'))['initramfs_sha256'])")"
	inputs_sha="$(python3 -c "import json;print(json.load(open('$inputs'))['initramfs_sha256'])")"
	if [[ "$manifest_sha" != "$asset_sha" ]]; then
		if [[ "$inputs_sha" == "$asset_sha" ]] && ! atv_runtime_detect_probe_initramfs "$root"; then
			echo "runtime preflight: syncing manifest.initramfs_sha256 → asset (inputs already match)"
			python3 - "$manifest" "$asset_sha" <<'PY'
import json, sys
p, sha = sys.argv[1], sys.argv[2]
data = json.loads(open(p).read())
data["initramfs_sha256"] = sha
open(p, "w").write(json.dumps(data, indent=2) + "\n")
PY
			manifest_sha="$asset_sha"
		elif atv_runtime_detect_probe_initramfs "$root"; then
			echo "probe initramfs SHA differs from runtime/manifest — pins stay on full parent (PROBE/SKIP)"
		else
			cat >&2 <<EOF
ERROR: runtime/manifest.json initramfs_sha256 does not match build/android-tv-assets/initramfs.cpio.xz
  manifest:  $manifest_sha
  asset:     $asset_sha
  inputs:    $inputs_sha
Fix before release:
  1) bash scripts/android-tv-repack-initramfs-docker.sh  # if runtime/ text changed
  2) Set releases/release-1.0/runtime/manifest.json initramfs_sha256 to match asset (or inputs after repack)
EOF
			exit 1
		fi
	fi
	if [[ "$inputs_sha" != "$asset_sha" ]]; then
		if [[ "${ATV_INITRAMFS_PROBE:-}" == 1 ]] || atv_runtime_detect_probe_initramfs "$root"; then
			echo "runtime-inputs.json pinned to full parent; asset is probe (expected for ATV_INITRAMFS_PROBE)"
		else
			echo "runtime-inputs.json initramfs_sha256 != asset (repack will rewrite inputs on success)"
		fi
	fi
	atv_runtime_manifest_text_files_preflight "$root"
}

atv_runtime_manifest_text_files_preflight() {
	local root="${1:?repo root}"
	local rel="${root}/releases/release-1.0"
	python3 - "$rel" <<'PY'
import hashlib, json, sys
from pathlib import Path

rel = Path(sys.argv[1])
manifest_path = rel / "runtime/manifest.json"
runtime = rel / "runtime"
manifest = json.loads(manifest_path.read_text())
text_files = manifest.get("text_files") or {}
bad: list[str] = []
for relpath, want in text_files.items():
    p = runtime / relpath
    if not p.is_file():
        bad.append(f"{relpath}: missing file under runtime/")
        continue
    got = hashlib.sha256(p.read_bytes()).hexdigest()
    if got != want:
        bad.append(f"{relpath}: manifest {want[:12]}… != disk {got[:12]}…")
if bad:
    print("ERROR: runtime/manifest.json text_files out of sync with releases/release-1.0/runtime/", file=sys.stderr)
    for line in bad:
        print(f"  {line}", file=sys.stderr)
    print("  Fix: edit runtime/ then bash scripts/android-tv-repack-initramfs-docker.sh", file=sys.stderr)
    print("       and update manifest.json text_files + initramfs_sha256 after repack", file=sys.stderr)
    sys.exit(1)
print(f"runtime text_files: OK ({len(text_files)} paths)")
PY
}