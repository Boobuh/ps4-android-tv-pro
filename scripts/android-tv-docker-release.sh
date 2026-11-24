#!/usr/bin/env bash
# prepare-build + build-release for custom bzImage-baikal (Linux amd64 Docker).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh"
# shellcheck source=lib/docker-ubuntu-build-image.sh
source "$ROOT/scripts/lib/docker-ubuntu-build-image.sh"
docker_ubuntu_build_image_ensure "$ROOT"
LOG="${1:-$ROOT/tmp/android-tv-release-build.log}"
SDK="${ROOT}/vendor/OpenOrbis/PS4Toolchain"
ASSETS="${ROOT}/build/android-tv-assets"
REL="${ROOT}/releases/release-1.0"

[[ -x "$SDK/bin/linux/PkgTool.Core" ]] || { echo "Missing OpenOrbis at $SDK"; exit 1; }
[[ -f "$ASSETS/linux.elf" ]] || { echo "Missing $ASSETS/linux.elf"; exit 1; }
[[ -f "$ASSETS/bzImage-baikal" ]] || { echo "Missing $ASSETS/bzImage-baikal"; exit 1; }

mkdir -p "$(dirname "$LOG")"
exec docker run --rm --platform linux/amd64 --user root \
  -v "$ROOT:/work" -w /work \
  -e OO_PS4_TOOLCHAIN=/work/vendor/OpenOrbis/PS4Toolchain \
  -e DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 \
  -e ATV_KEXEC_RELAX_CONFIRMED=1 \
  "$ATV_DOCKER_UBUNTU_IMAGE" bash -lc "
set -e
source /work/scripts/lib/docker-incontainer-bootstrap.sh
docker_apt_install git python3 python3-pil cpio xz-utils \
  clang-18 lld-18 gcc make binutils ca-certificates libssl3 openssl libicu74
update-alternatives --install /usr/bin/clang clang /usr/bin/clang-18 100
update-alternatives --install /usr/bin/ld.lld ld.lld /usr/bin/ld.lld-18 100
ln -sf clang-18 /usr/local/bin/clang-18 2>/dev/null || true
ln -sf ld.lld-18 /usr/local/bin/ld.lld-18 2>/dev/null || true
source /work/scripts/lib/atv-repack-prereqs.sh
atv_repack_ensure_cc_symlink
bash /work/scripts/android-tv-install-libssl11-docker.sh

if [[ ! -d /work/build/android-tv-prepared/payload ]]; then
  bash scripts/android-tv-prepare-build.sh
else
  echo \"Using existing /work/build/android-tv-prepared\"
fi

bash /work/scripts/android-tv-repack-initramfs.sh

rm -rf /work/build/android-tv-package /work/build/android-tv-dist
python3 /work/releases/release-1.0/build-release.py \
  --sdk /work/vendor/OpenOrbis/PS4Toolchain \
  --template /work/build/android-tv-prepared/template \
  --objects /work/build/android-tv-prepared/objects \
  --runtime /work/build/android-tv-prepared/template \
  --assets /work/build/android-tv-assets \
  --probe-build /work/build/android-tv-prepared/payload \
  --probe-linker /work/releases/release-1.0/helpers/linker.x \
  --build /work/build/android-tv-package \
  --output /work/build/android-tv-dist
" 2>&1 | tee "$LOG"