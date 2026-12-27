# shellcheck shell=bash
atv_boot_inputs_sync_from_assets() {
	local root="${1:?repo root}"
	# Keep bootargs/vram on android-pro before CRC snapshot (idempotent).
	# shellcheck source=atv-boot-profile.sh
	source "${root}/scripts/lib/atv-boot-profile.sh"
	atv_boot_profile_sync_assets "$root"
	bash "${root}/scripts/android-tv-sync-boot-inputs.sh"
}

# b188 postmortem: builtin/bootargs must not enable Baikal UART earlycon.
atv_baikal_no_earlycon_preflight() {
	local root="${1:?repo root}"
	local frag="${root}/releases/release-1.0/kernel/baikal-cmdline.fragment"
	local bootargs="${root}/releases/release-1.0/kernel/baikal/bootargs.baikal.txt"
	local assets_args="${root}/build/android-tv-assets/bootargs.txt"
	if grep '^CONFIG_CMDLINE=' "$frag" 2>/dev/null | grep -Eq 'earlycon=|earlyprintk|C890E000'; then
		echo "ERROR: baikal-cmdline.fragment CONFIG_CMDLINE has earlycon/earlyprintk (b188)" >&2
		return 1
	fi
	for f in "$bootargs" "$assets_args"; do
		[[ -f "$f" ]] || continue
		if grep -E 'earlycon=|earlyprintk|C890E000' "$f" | grep -v '^[[:space:]]*#' | grep -q .; then
			echo "ERROR: $f still enables UART earlycon (b188)" >&2
			return 1
		fi
	done
	echo "baikal earlycon preflight: OK"
}

# Ensure packaged boot payload CRCs match android-tv-assets (Baikal kernel + initrd).
atv_payload_assets_preflight() {
	local root="${1:?repo root}"
	local assets="${root}/build/android-tv-assets"
	local kernel="${assets}/bzImage-baikal"
	local initrd="${assets}/initramfs.cpio.xz"
	[[ -f "$kernel" && -f "$initrd" ]] || return 0
	python3 - "$kernel" "$initrd" "$root/build/android-tv-package/boot-inputs.h" <<'PY'
import re, sys, zlib
from pathlib import Path

kernel, initrd, hdr = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
k_crc = zlib.crc32(kernel.read_bytes()) & 0xFFFFFFFF
i_crc = zlib.crc32(initrd.read_bytes()) & 0xFFFFFFFF
if not hdr.is_file():
    print("payload preflight: no boot-inputs.h yet (full release will generate)")
    raise SystemExit(0)

text = hdr.read_text()
def read_crc(name):
    m = re.search(rf"ATV_{name}_CRC32 0x([0-9a-f]+)U", text)
    return int(m.group(1), 16) if m else None

k_exp = read_crc("KERNEL_BAIKAL")
i_exp = read_crc("INITRD")
errs = []
if k_exp is not None and k_exp != k_crc:
    errs.append(f"KERNEL_BAIKAL_CRC32 0x{k_exp:08x} != assets 0x{k_crc:08x}")
if i_exp is not None and i_exp != i_crc:
    errs.append(f"INITRD_CRC32 0x{i_exp:08x} != assets 0x{i_crc:08x}")
if errs:
    print("ERROR: boot-inputs.h stale vs build/android-tv-assets/", file=sys.stderr)
    for e in errs:
        print(f"  {e}", file=sys.stderr)
    print("  Run: bash scripts/android-tv-payload-only-rebuild.sh", file=sys.stderr)
    print("       or full release (build-release.py regenerates boot-inputs.h)", file=sys.stderr)
    raise SystemExit(1)
print("payload CRCs: match assets")
PY
}