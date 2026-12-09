#!/usr/bin/env bash
# K1-a/K1-b: neocine 5.4 bzImage + Android probe init (probe built in docker-release).
# Opt-in only. Does not contaminate releases/release-1.0/kernel/baikal/ sources.
#
#   K1-a (default): android-pro bootargs + vram=4096
#   K1-b:           R2 keep bootargs + vram=1024  (sole axis vs K1-a)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"
# shellcheck source=lib/atv-boot-profile.sh
source "$ROOT/scripts/lib/atv-boot-profile.sh"

KEEP="${ATV_R2_KEEP:-$ROOT/tmp/android-tv-r2-neocine-b239-keep}"
ASSETS="$ROOT/build/android-tv-assets"
MODE="${ATV_K1_MODE:-a}"
[[ -f "$KEEP/bzImage-baikal" ]] || {
	echo "Missing neocine keep kernel: $KEEP/bzImage-baikal" >&2
	exit 1
}

mkdir -p "$ASSETS"
case "$MODE" in
a)
	ATV_BOOT_PROFILE=android-pro atv_boot_profile_sync_assets "$ROOT"
	;;
b)
	[[ -f "$KEEP/bootargs.txt" && -f "$KEEP/vram.txt" ]] || {
		echo "Missing R2 keep bootargs/vram under $KEEP" >&2
		exit 1
	}
	# Working R2 cmdline/vram (b239) — sole K1-b axis vs K1-a android-pro args.
	grep -v '^[[:space:]]*#' "$KEEP/bootargs.txt" | tr -d '\n' >"$ASSETS/bootargs.txt"
	echo >>"$ASSETS/bootargs.txt"
	tr -d '\n' <"$KEEP/vram.txt" >"$ASSETS/vram.txt"
	if [[ -d "$ROOT/build/android-tv-package/assets" ]]; then
		cp -f "$ASSETS/bootargs.txt" "$ROOT/build/android-tv-package/assets/bootargs.txt"
		cp -f "$ASSETS/vram.txt" "$ROOT/build/android-tv-package/assets/vram.txt"
	fi
	;;
*)
	echo "Unknown ATV_K1_MODE=$MODE (use a|b)" >&2
	exit 2
	;;
esac

cat "$KEEP/bzImage-baikal" >"$ASSETS/bzImage-baikal"
if [[ ! -f "$ASSETS/initramfs.cpio.xz" ]]; then
	echo "Missing $ASSETS/initramfs.cpio.xz — restore full Android initrd before K1" >&2
	exit 1
fi

echo "K1-${MODE} assets prepared:"
echo "  kernel=$(wc -c <"$ASSETS/bzImage-baikal")B (neocine keep)"
echo "  bootargs=$(wc -c <"$ASSETS/bootargs.txt")B vram=$(cat "$ASSETS/vram.txt")MB"
echo "  Next: ATV_K1A_NEOCINE_PROBE=1 ATV_K1_MODE=${MODE} ATV_INITRAMFS_PROBE=1 ATV_ALLOW_R2_REFERENCE=1 \\"
echo "        ATV_BOOT_PROFILE=k1${MODE} bash scripts/android-tv-docker-release.sh"
