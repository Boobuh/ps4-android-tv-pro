# shellcheck shell=bash
# Extra bind mounts when build/* are symlinks into ps4-linux-pro (Docker Desktop).
atv_realpath() {
	python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"
}

# Append -v realpath:container_path to ATV_DOCKER_EXTRA_MOUNTS[] for each symlinked build child.
atv_docker_extra_build_mounts() {
	local root="${1:?repo root}"
	ATV_DOCKER_EXTRA_MOUNTS=()
	local sub real cpath="$root/build"
	[[ -d "$cpath" ]] || return 0
	for sub in android-tv-prepared android-tv-assets android-tv-assets-repacked \
		android-tv-package android-tv-dist android-tv-kernel; do
		[[ -e "$cpath/$sub" ]] || continue
		real="$(atv_realpath "$cpath/$sub")"
		if [[ "$real" != "$cpath/$sub" ]]; then
			ATV_DOCKER_EXTRA_MOUNTS+=(-v "$real:/work/build/$sub")
		fi
	done
	if [[ -L "$root/vendor/OpenOrbis" ]]; then
		real="$(atv_realpath "$root/vendor/OpenOrbis")"
		ATV_DOCKER_EXTRA_MOUNTS+=(-v "$real:/work/vendor/OpenOrbis")
	fi
}