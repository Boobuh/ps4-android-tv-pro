#!/usr/bin/env bash
# K1-a: neocine 5.4 bzImage + Android probe init + android-pro bootargs/vram=4096.
# Opt-in only. Does not contaminate release sources under releases/release-1.0/kernel/baikal/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"
# shellcheck source=lib/atv-boot-profile.sh
source "$ROOT/scripts/lib/atv-boot-profile.sh"

KEEP="${ATV_R2_KEEP:-$ROOT/tmp/android-tv-r2-neocine-b239-keep}"
ASSETS="$ROOT/build/android-tv-assets"
[[ -f "$KEEP/bzImage-baikal" ]] || {
	echo "Missing neocine keep kernel: $KEEP/bzImage-baikal" >&2
	exit 1
}

mkdir -p "$ASSETS"
# Canonical Pro bootargs + 4096 VRAM (android-pro contract for loader G2 path).
ATV_BOOT_PROFILE=android-pro atv_boot_profile_sync_assets "$ROOT"
# Proven Baikal 5.4 family (feeRnt neocine) — sole K1-a kernel axis.
cat "$KEEP/bzImage-baikal" >"$ASSETS/bzImage-baikal"
# Drop any R2 leftover short initrd; probe rebuild happens in docker-release.
if [[ ! -f "$ASSETS/initramfs.cpio.xz" ]]; then
	echo "Missing $ASSETS/initramfs.cpio.xz — restore full Android initrd before K1-a" >&2
	exit 1
fi

echo "K1-a assets prepared:"
echo "  kernel=$(wc -c <"$ASSETS/bzImage-baikal")B (neocine keep)"
echo "  bootargs=$(wc -c <"$ASSETS/bootargs.txt")B vram=$(cat "$ASSETS/vram.txt")MB"
echo "  Next: ATV_K1A_NEOCINE_PROBE=1 ATV_INITRAMFS_PROBE=1 ATV_ALLOW_R2_REFERENCE=1 ATV_BOOT_PROFILE=k1a \\"
echo "        bash scripts/android-tv-docker-release.sh"
