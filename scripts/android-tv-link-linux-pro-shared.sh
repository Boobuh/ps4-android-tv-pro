#!/usr/bin/env bash
# Reuse OpenOrbis + build cache from ps4-linux-pro after the repo split (one-time).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LINUX_PRO="${PS4_LINUX_PRO:-/Users/Shared/dev/ps4-linux-pro}"

mkdir -p "$ROOT/vendor"
if [[ ! -x "$ROOT/vendor/OpenOrbis/PS4Toolchain/bin/linux/PkgTool.Core" ]]; then
	[[ -d "$LINUX_PRO/vendor/OpenOrbis" ]] || {
		echo "Missing $LINUX_PRO/vendor/OpenOrbis — install OpenOrbis there first"
		exit 1
	}
	ln -sfn "$LINUX_PRO/vendor/OpenOrbis" "$ROOT/vendor/OpenOrbis"
	echo "Linked vendor/OpenOrbis → $LINUX_PRO/vendor/OpenOrbis"
fi

# Whole build/ symlink breaks Docker bind mounts (mkdir /work/build: file exists).
mkdir -p "$ROOT/build"
for d in android-tv-prepared android-tv-assets android-tv-assets-repacked android-tv-package android-tv-dist android-tv-kernel; do
	target="$LINUX_PRO/build/$d"
	[[ -e "$target" ]] || continue
	[[ -e "$ROOT/build/$d" ]] && continue
	ln -sfn "$target" "$ROOT/build/$d"
done
echo "Linked build/android-tv-* → $LINUX_PRO/build (subdir symlinks; Docker-safe)"

echo "OK: run from $ROOT — bash scripts/macos-docker-ubuntu-build-image.sh && bash scripts/android-tv-build-live.sh release"