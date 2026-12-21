# Android Pro boot-profile sync + contamination gates (single source of truth).
# shellcheck shell=bash

atv_boot_profile_id() {
	echo "${ATV_BOOT_PROFILE:-android-pro}"
}

# Release profiles (never R2): android-pro = 6.15 Android kernel; android-pro-54 =
# K1 track (5.4 neocine-mts + Android options). Each contract names its sources.
ATV_BOOT_RELEASE_PROFILES="android-pro android-pro-54"

atv_boot_profile_is_release() {
	local id="${1:?profile id}" p
	for p in $ATV_BOOT_RELEASE_PROFILES; do
		[[ "$p" == "$id" ]] && return 0
	done
	return 1
}

atv_boot_profile_contract() {
	local root="${1:?repo root}"
	echo "${root}/releases/release-1.0/kernel/baikal/boot-profile.$(atv_boot_profile_id).json"
}

atv_boot_profile_source() {
	local root="${1:?repo root}" key="${2:?bootargs|vram}"
	python3 - "$(atv_boot_profile_contract "$root")" "$key" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["sources"][sys.argv[2]])
PY
}

atv_boot_profile_bootargs_src() {
	local root="${1:?repo root}"
	echo "${root}/$(atv_boot_profile_source "$root" bootargs)"
}

atv_boot_profile_vram_src() {
	local root="${1:?repo root}"
	echo "${root}/$(atv_boot_profile_source "$root" vram)"
}

# Strip comment lines; emit one cmdline + trailing newline into assets/bootargs.txt.
atv_boot_profile_write_bootargs() {
	local src="${1:?}"
	local dst="${2:?}"
	grep -v '^[[:space:]]*#' "$src" | tr -d '\n' >"$dst"
	echo >>"$dst"
}

# Sync canonical android-pro bootargs + vram into asset trees. Never copies R2.
atv_boot_profile_sync_assets() {
	local root="${1:?repo root}"
	local profile
	profile="$(atv_boot_profile_id)"
	if ! atv_boot_profile_is_release "$profile"; then
		echo "ERROR: ATV_BOOT_PROFILE=$profile — release sync only allows: $ATV_BOOT_RELEASE_PROFILES" >&2
		echo "  R2 kits are quarantined under experiments/r2-neocine/" >&2
		return 1
	fi

	local assets="${root}/build/android-tv-assets"
	local package_assets="${root}/build/android-tv-package/assets"
	local bootargs_src vram_src
	bootargs_src="$(atv_boot_profile_bootargs_src "$root")"
	vram_src="$(atv_boot_profile_vram_src "$root")"
	[[ -f "$bootargs_src" ]] || {
		echo "ERROR: missing canonical bootargs: $bootargs_src" >&2
		return 1
	}
	[[ -f "$vram_src" ]] || {
		echo "ERROR: missing canonical vram: $vram_src" >&2
		return 1
	}

	mkdir -p "$assets"
	atv_boot_profile_write_bootargs "$bootargs_src" "$assets/bootargs.txt"
	# Avoid xattr noise on shared volumes: plain redirect.
	tr -d '\n' <"$vram_src" >"$assets/vram.txt"

	# Drop R2/fragment leftovers that break expected_assets equality.
	rm -f "$assets"/bootargs.baikal*.txt "$assets"/vram.baikal-pro*.txt

	if [[ -d "$package_assets" ]]; then
		atv_boot_profile_write_bootargs "$bootargs_src" "$package_assets/bootargs.txt"
		tr -d '\n' <"$vram_src" >"$package_assets/vram.txt"
		rm -f "$package_assets"/bootargs.baikal*.txt "$package_assets"/vram.baikal-pro*.txt
	fi

	echo "boot-profile sync: $profile → assets (bootargs=$(wc -c <"$assets/bootargs.txt")B vram=$(cat "$assets/vram.txt")MB)"
}

# Fail closed on R2/neocine contamination in release assets.
atv_boot_profile_assert_clean() {
	local root="${1:?repo root}"
	local profile
	profile="$(atv_boot_profile_id)"
	if ! atv_boot_profile_is_release "$profile"; then
		if [[ "${ATV_ALLOW_R2_REFERENCE:-}" == 1 ]]; then
			echo "boot-profile assert: skipped (ATV_BOOT_PROFILE=$profile ATV_ALLOW_R2_REFERENCE=1)"
			return 0
		fi
		echo "ERROR: non-android profile without ATV_ALLOW_R2_REFERENCE=1" >&2
		return 1
	fi

	python3 - "$root" "$(atv_boot_profile_contract "$root")" <<'PY'
import json, sys
from pathlib import Path

root = Path(sys.argv[1])
contract = json.loads(Path(sys.argv[2]).read_text())
assets = root / "build/android-tv-assets"
errs: list[str] = []

def need(path: Path) -> bytes:
    if not path.is_file():
        errs.append(f"missing {path.relative_to(root)}")
        return b""
    return path.read_bytes()

bootargs = need(assets / "bootargs.txt")
vram_raw = need(assets / "vram.txt")
kernel = need(assets / "bzImage-baikal")
initrd = need(assets / "initramfs.cpio.xz")

# --- vram ---
try:
    vram = int(vram_raw.decode().strip())
except Exception:
    vram = -1
    errs.append(f"vram.txt not an int: {vram_raw!r}")
if vram != int(contract["vram_mb"]):
    errs.append(f"vram.txt={vram} want {contract['vram_mb']} for profile {contract['id']}")

# --- bootargs ---
args = bootargs.decode(errors="replace").strip()
if len(bootargs) < int(contract["bootargs_min_bytes"]):
    errs.append(f"bootargs too short ({len(bootargs)}B < {contract['bootargs_min_bytes']}) — looks like R2 rescue cmdline")
for tok in contract["bootargs_must_contain"]:
    if tok not in args:
        errs.append(f"bootargs missing required token: {tok}")
for tok in contract["bootargs_must_not_contain"]:
    if tok in args:
        errs.append(f"bootargs contains forbidden token: {tok}")

# --- kernel identity (bzImage embeds version string) ---
for tok in contract["kernel_must_contain"]:
    if tok.encode() not in kernel:
        errs.append(f"bzImage-baikal missing marker {tok!r} (wrong kernel for profile {contract['id']})")
for tok in contract["kernel_must_not_contain"]:
    if tok.encode() in kernel:
        errs.append(f"bzImage-baikal contains {tok!r} — kernel family not allowed in profile {contract['id']}")

# --- initramfs size (full Android; probe opts out via env) ---
import os
probe = os.environ.get("ATV_INITRAMFS_PROBE") == "1"
if not probe and initrd and len(initrd) < int(contract["initramfs_min_bytes"]):
    errs.append(
        f"initramfs.cpio.xz too small ({len(initrd)}B) — R2/neocine or probe cpio in Android assets"
    )

# --- stray basenames ---
forbid = set(contract.get("forbid_asset_basenames") or [])
if assets.is_dir():
    for p in assets.iterdir():
        if p.name in forbid:
            errs.append(f"forbidden leftover in assets: {p.name}")

# --- package tree mirror when present ---
pkg = root / "build/android-tv-package/assets"
if pkg.is_dir():
    for name in ("bootargs.txt", "vram.txt"):
        a, b = assets / name, pkg / name
        if a.is_file() and b.is_file() and a.read_bytes() != b.read_bytes():
            errs.append(f"package/assets/{name} != android-tv-assets/{name}")
    for p in pkg.iterdir():
        if p.name in forbid:
            errs.append(f"forbidden leftover in package/assets: {p.name}")

if errs:
    print("ERROR: Android Pro boot-profile contamination gate failed:", file=sys.stderr)
    for e in errs:
        print(f"  - {e}", file=sys.stderr)
    print("  Fix: source scripts/lib/atv-boot-profile.sh && atv_boot_profile_sync_assets <repo>", file=sys.stderr)
    print("  R2 kits: experiments/r2-neocine/README.md", file=sys.stderr)
    raise SystemExit(1)
print(f"boot-profile assert: {contract['id']} clean")
PY
}
