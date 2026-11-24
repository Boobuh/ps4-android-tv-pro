#!/usr/bin/env bash
# Run Baikal bzImage build in amd64 Docker (macOS-safe).
# Kernel source is reused from build/android-tv-kernel/deps/crashniels-linux (not re-cloned each run).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh"
# shellcheck source=lib/docker-ubuntu-build-image.sh
source "$ROOT/scripts/lib/docker-ubuntu-build-image.sh"
# shellcheck source=lib/atv-docker-volumes.sh
source "$ROOT/scripts/lib/atv-docker-volumes.sh"
atv_docker_extra_build_mounts "$ROOT"
docker_ubuntu_build_image_ensure "$ROOT"
LOG="${1:-$ROOT/tmp/android-tv-kernel-build.log}"
mkdir -p "$(dirname "$LOG")"

DOCKER_ENV=(-e KERNEL_SRC_IN_CONTAINER=1)
if docker image inspect "$ATV_DOCKER_UBUNTU_IMAGE" >/dev/null 2>&1; then
	DOCKER_ENV+=(-e "ATV_DOCKER_PREBAKED=1")
fi

exec docker run --rm --platform linux/amd64 \
  -v "$ROOT:/work" "${ATV_DOCKER_EXTRA_MOUNTS[@]}" -w /work \
  "${DOCKER_ENV[@]}" \
  "$ATV_DOCKER_UBUNTU_IMAGE" bash -lc '
set -e
source /work/scripts/lib/docker-incontainer-bootstrap.sh
if ! docker_build_deps_ready; then
  docker_apt_install \
    git make gcc flex bison libssl-dev libelf-dev bc python3 ca-certificates patch xz-utils ccache
fi
stdbuf -oL bash scripts/android-tv-kernel-baikal-build.sh
' 2>&1 | tee "$LOG"