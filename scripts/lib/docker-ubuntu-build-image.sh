# shellcheck shell=bash
# Ensure local Ubuntu build image (apt-utils baked in). Source after docker-env.sh.
# ATV_DOCKER_UBUNTU_IMAGE overrides the tag (default ps4-android-tv-pro/android-tv-build:24.04).

ATV_DOCKER_UBUNTU_IMAGE="${ATV_DOCKER_UBUNTU_IMAGE:-ps4-android-tv-pro/android-tv-build:24.04-v5}"

docker_buildx_lock_ok() {
	local lock="${HOME}/.docker/buildx/.lock"
	[[ ! -e "$lock" ]] && return 0
	[[ -w "$lock" ]]
}

docker_ubuntu_build_image_commit() {
	local root="$1"
	local cid=""
	cid="$(docker run -d --platform linux/amd64 -v "$root:/work:ro" ubuntu:24.04 sleep 120)" || return 1
	docker exec "$cid" bash -lc '
set -e
source /work/scripts/lib/docker-incontainer-bootstrap.sh
docker_apt_ensure
docker_apt_install --no-install-recommends ca-certificates
rm -rf /var/lib/apt/lists/*
' || { docker rm -f "$cid" >/dev/null 2>&1 || true; return 1; }
	docker commit "$cid" "$ATV_DOCKER_UBUNTU_IMAGE" >/dev/null || { docker rm -f "$cid" >/dev/null 2>&1 || true; return 1; }
	docker rm -f "$cid" >/dev/null 2>&1 || true
	return 0
}

docker_ubuntu_build_image_ensure() {
	local root="${1:?repo root}"
	if docker image inspect "$ATV_DOCKER_UBUNTU_IMAGE" >/dev/null 2>&1; then
		return 0
	fi
	echo "Building $ATV_DOCKER_UBUNTU_IMAGE (preinstall apt-utils; one-time)..." >&2

	# Classic builder avoids ~/.docker/buildx/.lock (often wrong owner after another macOS user ran Docker).
	if DOCKER_BUILDKIT=0 docker build --platform linux/amd64 \
		-t "$ATV_DOCKER_UBUNTU_IMAGE" \
		-f "$root/docker/ubuntu-24.04-build/Dockerfile" \
		"$root/docker/ubuntu-24.04-build" 2>/dev/null; then
		return 0
	fi

	if docker_ubuntu_build_image_commit "$root"; then
		echo "Built $ATV_DOCKER_UBUNTU_IMAGE via docker commit (no buildx)" >&2
		return 0
	fi

	if ! docker_buildx_lock_ok; then
		echo "WARNING: buildx lock not writable — run: bash scripts/macos-docker-fix-buildx-perms.sh" >&2
	fi
	echo "WARNING: using ubuntu:24.04 + in-container bootstrap only." >&2
	ATV_DOCKER_UBUNTU_IMAGE="ubuntu:24.04"
}