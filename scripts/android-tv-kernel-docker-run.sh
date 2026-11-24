#!/usr/bin/env bash
# Run Baikal bzImage build in amd64 Docker (macOS-safe).
# Kernel source is reused from build/android-tv-kernel/deps/crashniels-linux (not re-cloned each run).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh"
# shellcheck source=lib/docker-ubuntu-build-image.sh
source "$ROOT/scripts/lib/docker-ubuntu-build-image.sh"
docker_ubuntu_build_image_ensure "$ROOT"
LOG="${1:-$ROOT/tmp/android-tv-kernel-build.log}"
mkdir -p "$(dirname "$LOG")"

exec docker run --rm --platform linux/amd64 \
  -v "$ROOT:/work" -w /work \
  -e KERNEL_SRC_IN_CONTAINER=1 \
  "$ATV_DOCKER_UBUNTU_IMAGE" bash -lc '
set -e
source /work/scripts/lib/docker-incontainer-bootstrap.sh
docker_apt_install \
  git make gcc flex bison libssl-dev libelf-dev bc python3 ca-certificates patch xz-utils
stdbuf -oL bash scripts/android-tv-kernel-baikal-build.sh
' 2>&1 | tee "$LOG"