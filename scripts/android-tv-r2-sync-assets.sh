#!/usr/bin/env bash
# Opt-in: copy quarantined R2/neocine keep into build/android-tv-assets for reference tests.
# Requires ATV_ALLOW_R2_REFERENCE=1. Never used by default release.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"

if [[ "${ATV_ALLOW_R2_REFERENCE:-}" != 1 ]]; then
	echo "Refusing: set ATV_ALLOW_R2_REFERENCE=1 after reading experiments/r2-neocine/README.md" >&2
	exit 2
fi

SRC="${ATV_R2_KEEP:-$ROOT/tmp/android-tv-r2-neocine-b239-keep}"
ASSETS="$ROOT/build/android-tv-assets"
[[ -d "$SRC" ]] || { echo "Missing R2 keep: $SRC" >&2; exit 1; }
mkdir -p "$ASSETS"
for f in bzImage-baikal initramfs.cpio.xz bootargs.txt vram.txt; do
	[[ -f "$SRC/$f" ]] || { echo "Missing $SRC/$f" >&2; exit 1; }
	cat "$SRC/$f" >"$ASSETS/$f"
done
echo "R2 reference synced from $SRC → $ASSETS (NOT for Android release)"
echo "Restore Android: bash -c 'source scripts/lib/atv-boot-profile.sh && atv_boot_profile_sync_assets \"$ROOT\"'"
