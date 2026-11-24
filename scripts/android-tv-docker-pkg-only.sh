#!/usr/bin/env bash
# Finish pkg_build + validate (needs libssl1.1 for PkgTool — see android-tv-install-libssl11-docker.sh).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh"
# shellcheck source=lib/docker-ubuntu-build-image.sh
source "$ROOT/scripts/lib/docker-ubuntu-build-image.sh"
# shellcheck source=lib/atv-docker-volumes.sh
source "$ROOT/scripts/lib/atv-docker-volumes.sh"
atv_docker_extra_build_mounts "$ROOT"
B="${ROOT}/build/android-tv-package"
OUT="${ROOT}/build/android-tv-dist"
CID=IV0000-ATVX13001_00-PS4ANDROIDTV0000
LOG="${1:-$ROOT/tmp/android-tv-pkg-only.log}"
TOOLCHAIN_IMAGE="${ATV_PKG_TOOLCHAIN_IMAGE:-openorbisofficial/toolchain:latest}"
USE_UBUNTU="${ATV_PKG_UBUNTU:-1}"

[[ -f "$B/pkg.gp4" ]] || { echo "Missing $B/pkg.gp4 — run android-tv-docker-release.sh first"; exit 1; }

mkdir -p "$OUT" "$(dirname "$LOG")"

if [[ "$USE_UBUNTU" == 1 ]]; then
  docker_ubuntu_build_image_ensure "$ROOT"
  docker run --rm --platform linux/amd64 --user root \
    -v "$ROOT:/work" "${ATV_DOCKER_EXTRA_MOUNTS[@]}" -w /work/build/android-tv-package \
    -e DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 \
    "$ATV_DOCKER_UBUNTU_IMAGE" bash -lc "
set -e
source /work/scripts/lib/docker-incontainer-bootstrap.sh
docker_apt_install ca-certificates
bash /work/scripts/android-tv-install-libssl11-docker.sh
PT=/work/vendor/OpenOrbis/PS4Toolchain/bin/linux/PkgTool.Core
\"\$PT\" pkg_build pkg.gp4 .
\"\$PT\" pkg_validate ${CID}.pkg
mkdir -p /work/build/android-tv-dist
cp ${CID}.pkg /work/build/android-tv-dist/Android-TV-for-PS4.pkg
ls -la /work/build/android-tv-dist/Android-TV-for-PS4.pkg
" 2>&1 | tee "$LOG"
  exit "${PIPESTATUS[0]}"
fi

exec docker run --rm --platform linux/amd64 \
  -v "$ROOT:/work" "${ATV_DOCKER_EXTRA_MOUNTS[@]}" -w /work/build/android-tv-package \
  "$TOOLCHAIN_IMAGE" \
  bash -lc "
set -e
PkgTool.Core pkg_build pkg.gp4 .
PkgTool.Core pkg_validate ${CID}.pkg
mkdir -p /work/build/android-tv-dist
cp ${CID}.pkg /work/build/android-tv-dist/Android-TV-for-PS4.pkg
ls -la /work/build/android-tv-dist/Android-TV-for-PS4.pkg
" 2>&1 | tee "$LOG"