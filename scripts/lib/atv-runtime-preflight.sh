# Runtime / initramfs manifest guards (avoid opaque repack-runtime failures).
atv_runtime_preflight() {
	local root="${1:?repo root}"
	local assets="${root}/build/android-tv-assets"
	local rel="${root}/releases/release-1.0"
	local manifest="${rel}/runtime/manifest.json"
	local inputs="${rel}/runtime-inputs.json"
	local initramfs="${assets}/initramfs.cpio.xz"
	[[ -f "$manifest" && -f "$inputs" ]] || return 0
	[[ -f "$initramfs" ]] || return 0
	local asset_sha manifest_sha inputs_sha
	asset_sha="$(shasum -a 256 "$initramfs" | awk '{print $1}')"
	manifest_sha="$(python3 -c "import json;print(json.load(open('$manifest'))['initramfs_sha256'])")"
	inputs_sha="$(python3 -c "import json;print(json.load(open('$inputs'))['initramfs_sha256'])")"
	if [[ "$manifest_sha" != "$asset_sha" ]]; then
		if [[ "$inputs_sha" == "$asset_sha" ]]; then
			echo "runtime preflight: syncing manifest.initramfs_sha256 → asset (inputs already match)"
			python3 - "$manifest" "$asset_sha" <<'PY'
import json, sys
p, sha = sys.argv[1], sys.argv[2]
data = json.loads(open(p).read())
data["initramfs_sha256"] = sha
open(p, "w").write(json.dumps(data, indent=2) + "\n")
PY
			manifest_sha="$asset_sha"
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
		echo "WARNING: runtime-inputs.json initramfs_sha256 != asset (repack may rewrite inputs on success)" >&2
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