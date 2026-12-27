# shellcheck shell=bash
# Source after docker-env.sh — Debian slim with apt-utils (no debconf delay warning).
ATV_DOCKER_DEBIAN_IMAGE="${ATV_DOCKER_DEBIAN_IMAGE:-ps4-android-tv-pro/debian-bookworm-slim:quiet}"

docker_debian_image_ensure() {
	local root="${1:?repo root}"
	if docker image inspect "$ATV_DOCKER_DEBIAN_IMAGE" >/dev/null 2>&1; then
		return 0
	fi
	echo "Building $ATV_DOCKER_DEBIAN_IMAGE (apt-utils; one-time)..." >&2
	bash "$root/scripts/macos-docker-debian-build-image.sh"
}