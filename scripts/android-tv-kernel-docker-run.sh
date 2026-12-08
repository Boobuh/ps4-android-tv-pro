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

# Named volumes (not host bind mounts): make O= must create a "source" symlink;
# bind-mounting build/android-tv-kernel as O= → Permission denied / outputmakefile Error 1.
ATV_DOCKER_KERNEL_VOLUMES=(
  -v atv-kernel-src:/var/tmp/atv-crashniels-linux
  -v atv-kernel-out:/var/tmp/atv-kernel-build-out
  -v atv-kernel-ccache:/var/tmp/atv-kernel-ccache
)
for vol in atv-kernel-src atv-kernel-out atv-kernel-ccache; do
  docker volume inspect "$vol" >/dev/null 2>&1 || docker volume create "$vol" >/dev/null
done

DOCKER_ENV=(-e KERNEL_SRC_IN_CONTAINER=1 -e ATV_KERNEL_DOCKER_TREE=1)
[[ -n "${ATV_MAKE_JOBS:-}" ]] && DOCKER_ENV+=(-e "ATV_MAKE_JOBS=${ATV_MAKE_JOBS}")
[[ -n "${ATV_KERNEL_FAST:-}" ]] && DOCKER_ENV+=(-e "ATV_KERNEL_FAST=${ATV_KERNEL_FAST}")
[[ -n "${ATV_KERNEL_ALLOW_DIRTY_RESET:-}" ]] && DOCKER_ENV+=(-e "ATV_KERNEL_ALLOW_DIRTY_RESET=${ATV_KERNEL_ALLOW_DIRTY_RESET}")
[[ -n "${ATV_KERNEL_RECLONE:-}" ]] && DOCKER_ENV+=(-e "ATV_KERNEL_RECLONE=${ATV_KERNEL_RECLONE}")
[[ -n "${ATV_MINIMAL_KEXEC_INJECT:-}" ]] && DOCKER_ENV+=(-e "ATV_MINIMAL_KEXEC_INJECT=${ATV_MINIMAL_KEXEC_INJECT}")
[[ -n "${ATV_TRUE_STOCK_DECOMPRESS:-}" ]] && DOCKER_ENV+=(-e "ATV_TRUE_STOCK_DECOMPRESS=${ATV_TRUE_STOCK_DECOMPRESS}")
[[ -n "${ATV_H1_SKIP_PLATFORM_QUIRKS:-}" ]] && DOCKER_ENV+=(-e "ATV_H1_SKIP_PLATFORM_QUIRKS=${ATV_H1_SKIP_PLATFORM_QUIRKS}")
if docker image inspect "$ATV_DOCKER_UBUNTU_IMAGE" >/dev/null 2>&1; then
	DOCKER_ENV+=(-e "ATV_DOCKER_PREBAKED=1")
fi

exec docker run --rm --platform linux/amd64 \
  -v "$ROOT:/work" "${ATV_DOCKER_EXTRA_MOUNTS[@]}" "${ATV_DOCKER_KERNEL_VOLUMES[@]}" -w /work \
  "${DOCKER_ENV[@]}" \
  "$ATV_DOCKER_UBUNTU_IMAGE" bash -lc '
set -e
source /work/scripts/lib/docker-incontainer-bootstrap.sh
if ! docker_build_deps_ready; then
  docker_apt_install \
    git make gcc flex bison libssl-dev libelf-dev bc python3 ca-certificates patch xz-utils ccache kmod
fi
# modules_install needs depmod even on prebaked images that skipped apt.
if ! command -v depmod >/dev/null 2>&1; then
  docker_apt_install kmod
fi
stdbuf -oL bash scripts/android-tv-kernel-baikal-build.sh
' 2>&1 | tee "$LOG"