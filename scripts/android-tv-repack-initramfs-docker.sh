#!/usr/bin/env bash
# Repack initramfs in Ubuntu Docker (cc, busybox, cpio) — use on macOS or minimal Linux hosts.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh"
# shellcheck source=lib/docker-ubuntu-build-image.sh
source "$ROOT/scripts/lib/docker-ubuntu-build-image.sh"
docker_ubuntu_build_image_ensure "$ROOT"
# shellcheck source=lib/atv-docker-volumes.sh
source "$ROOT/scripts/lib/atv-docker-volumes.sh"
# build/android-tv-assets etc. may be symlinks into ps4-linux-pro (b272 fix).
atv_docker_extra_build_mounts "$ROOT"

exec docker run --rm --platform linux/amd64 --user root \
  -v "$ROOT:/work" "${ATV_DOCKER_EXTRA_MOUNTS[@]}" -w /work \
  "$ATV_DOCKER_UBUNTU_IMAGE" bash -lc "
set -e
source /work/scripts/lib/docker-incontainer-bootstrap.sh
bash /work/scripts/android-tv-repack-initramfs.sh
"