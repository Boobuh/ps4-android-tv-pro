# shellcheck shell=bash
# Ensure tools for android-tv-repack-initramfs.sh / repack-runtime.py (cc, busybox, cpio).
atv_repack_have_cc() {
	command -v cc >/dev/null 2>&1 \
		|| command -v gcc >/dev/null 2>&1 \
		|| command -v clang >/dev/null 2>&1
}

atv_repack_ensure_cc_symlink() {
	if command -v cc >/dev/null 2>&1; then
		return 0
	fi
	if command -v gcc >/dev/null 2>&1; then
		ln -sf "$(command -v gcc)" /usr/local/bin/cc 2>/dev/null \
			|| update-alternatives --install /usr/bin/cc cc "$(command -v gcc)" 100 2>/dev/null \
			|| true
	fi
}

atv_repack_ensure_tools() {
	local root="${1:?repo root}"
	local in_docker=false
	[[ -f /.dockerenv ]] && in_docker=true

	if ! command -v python3 >/dev/null 2>&1; then
		if $in_docker; then
			# shellcheck source=lib/docker-incontainer-bootstrap.sh
			source "$root/scripts/lib/docker-incontainer-bootstrap.sh"
			docker_apt_install python3
		else
			echo "ERROR: python3 required for repack-runtime.py" >&2
			exit 1
		fi
	fi

	if $in_docker; then
		# shellcheck source=lib/docker-incontainer-bootstrap.sh
		source "$root/scripts/lib/docker-incontainer-bootstrap.sh"
		docker_apt_install gcc make binutils busybox cpio xz-utils
		atv_repack_ensure_cc_symlink
	elif ! atv_repack_have_cc || ! command -v busybox >/dev/null 2>&1 || ! command -v cpio >/dev/null 2>&1; then
		if [[ "$(uname -s)" == Darwin ]]; then
			echo "Repack needs Linux tools + a C compiler. Use:" >&2
			echo "  bash $root/scripts/android-tv-repack-initramfs-docker.sh" >&2
			exit 1
		fi
		echo "ERROR: install gcc, busybox, cpio (or run android-tv-docker-release.sh)" >&2
		exit 1
	fi

	if ! atv_repack_have_cc; then
		echo "ERROR: no C compiler after package install (expected cc/gcc)" >&2
		exit 1
	fi
}