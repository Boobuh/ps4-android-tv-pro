#!/usr/bin/env bash
# The one build procedure for the booting Baikal Pro line (K1 5.4 kernel,
# profile android-pro-54). Every PKG for the console comes from this script.
#   bash scripts/atv-build-k1.sh
# The boot initramfs is frozen: only the exact bytes pinned in
# scripts/atv-boot-limits.env ship (b292/b293 proved that any changed
# initramfs can die before /init). PS4 additions go to the HDD inside
# ndk-translation.tar.gz (scripts/atv-hdd-overlay.py). The guards in
# android-tv-build-live.sh stop the build on a bad stamp or size.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source scripts/atv-boot-limits.env
mkdir -p tmp
INITRD=build/android-tv-assets/initramfs.cpio.xz
echo "== frozen initramfs"
if [[ "$(shasum -a 256 "$INITRD" | cut -d' ' -f1)" != "$ATV_FROZEN_INITRD_SHA256" ]]; then
	[[ "$(shasum -a 256 "$ATV_FROZEN_INITRD_REF" | cut -d' ' -f1)" == "$ATV_FROZEN_INITRD_SHA256" ]] || {
		echo "ERROR: frozen initramfs reference $ATV_FROZEN_INITRD_REF missing or changed" >&2; exit 3; }
	cp "$ATV_FROZEN_INITRD_REF" "$INITRD"
	echo "restored frozen initramfs from $ATV_FROZEN_INITRD_REF"
fi
echo "initramfs frozen OK: $ATV_FROZEN_INITRD_SHA256 ($ATV_FROZEN_INITRD_BYTES B)"
echo "== HDD overlay"
python3 scripts/atv-hdd-overlay.py
echo "== release (kernel $ATV_KNOWN_GOOD_KERNEL)"
ATV_KERNEL_ART="$ROOT/$ATV_KNOWN_GOOD_KERNEL" ATV_BOOT_PROFILE=android-pro-54 ATV_SKIP_INITRAMFS_REPACK=1 \
	bash scripts/android-tv-build-live.sh >tmp/android-tv-release-live.log 2>&1 || {
	grep -E 'ERROR' tmp/android-tv-release-live.log | tail -5 >&2; exit 1; }
grep -E 'stamp OK|size OK' tmp/android-tv-release-live.log
echo "== diff vs known-good"
bash scripts/atv-diff-vs-known-good.sh
id=$(sed -n 's/^#define ATV_BUILD_ID "1\.1-\(.*\)"$/\1/p' releases/release-1.0/source/build-id.h)
# The release step empties build/android-tv-dist on every run (b295's copy was lost
# that way), so each named PKG is kept in build/pkg-archive (hard link, no extra space).
mkdir -p build/pkg-archive
cp build/android-tv-dist/Android-TV-for-PS4.pkg "build/pkg-archive/Android-TV-$id.pkg"
ln -f "build/pkg-archive/Android-TV-$id.pkg" "build/android-tv-dist/Android-TV-$id.pkg"
echo "PKG: build/android-tv-dist/Android-TV-$id.pkg (kept in build/pkg-archive)"
