# Sourced inside Docker (-v repo:/work). apt-utils + quiet apt (no debconf spam).
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true

_docker_apt_filter() {
	grep -v '^debconf: delaying package configuration, since apt-utils is not installed' \
		| grep -v '^debconf: unable to initialize frontend' || true
}

_docker_apt_sink() {
	if [[ -n "${ATV_DOCKER_APT_VERBOSE:-}" ]]; then
		_docker_apt_filter
	else
		cat >/dev/null
	fi
}

docker_apt_ensure() {
	if dpkg -s apt-utils >/dev/null 2>&1; then
		return 0
	fi
	# Seed apt-utils via .deb when possible (fewer debconf paths than full install transaction).
	if command -v apt-get >/dev/null 2>&1; then
		local debdir tmpdeb
		debdir="$(mktemp -d)"
		tmpdeb="$(mktemp)"
		if apt-get update -qq 2>&1 | _docker_apt_sink \
			&& apt-get install -y -qq --download-only --no-install-recommends -o Dir::Cache::archives="$debdir" apt-utils 2>&1 | _docker_apt_sink; then
			deb="$(find "$debdir" -maxdepth 1 -name 'apt-utils_*.deb' 2>/dev/null | head -1)"
			if [[ -n "${deb:-}" ]]; then
				dpkg -i "$deb" 2>&1 | _docker_apt_sink && rm -rf "$debdir" && return 0
			fi
		fi
		rm -rf "$debdir" 2>/dev/null || true
	fi
	apt-get update -qq 2>&1 | _docker_apt_sink
	apt-get install -y -qq --no-install-recommends apt-utils 2>&1 | _docker_apt_sink
	dpkg -s apt-utils >/dev/null 2>&1
}

docker_apt_update() {
	docker_apt_ensure
	apt-get update -qq "$@" 2>&1 | _docker_apt_sink
}

docker_apt_install() {
	if [[ "${ATV_DOCKER_ALLOW_APT:-}" != 1 ]] \
		&& { [[ "${ATV_DOCKER_PREBAKED:-}" == 1 ]] || [[ -n "${ATV_DOCKER_SKIP_APT:-}" ]]; }; then
		return 0
	fi
	docker_apt_ensure
	docker_apt_update
	apt-get install -y -qq "$@" 2>&1 | _docker_apt_sink
}

# True when ubuntu-24.04-build/Dockerfile packages are present (skip slow apt in --rm containers).
docker_build_deps_ready() {
	command -v make >/dev/null 2>&1 \
		&& command -v clang-18 >/dev/null 2>&1 \
		&& command -v ld.lld-18 >/dev/null 2>&1 \
		&& command -v git >/dev/null 2>&1 \
		&& command -v ccache >/dev/null 2>&1 \
		&& command -v depmod >/dev/null 2>&1
}