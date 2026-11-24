#!/usr/bin/env bash
# Build ps4-linux-pro/android-tv-build:24.04 (apt-utils preinstalled). Run once per machine.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh"
# shellcheck source=lib/docker-ubuntu-build-image.sh
source "$ROOT/scripts/lib/docker-ubuntu-build-image.sh"
docker_ubuntu_build_image_ensure "$ROOT"
echo "Ready: $ATV_DOCKER_UBUNTU_IMAGE"
if ! docker_buildx_lock_ok 2>/dev/null; then
  echo "Tip: enable buildkit again after: bash scripts/macos-docker-fix-buildx-perms.sh"
fi