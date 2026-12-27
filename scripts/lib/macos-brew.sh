# shellcheck shell=bash
# Locate Homebrew and put it on PATH. Safe to source from bash/zsh.
# Prefer user-local ~/.homebrew (no sudo), then Apple Silicon / Intel defaults.

_macos_brew_lib="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

macos_brew_bin() {
	local c
	for c in \
		"${HOME}/.homebrew/bin/brew" \
		"/opt/homebrew/bin/brew" \
		"/usr/local/bin/brew"
	do
		if [[ -x "$c" ]]; then
			echo "$c"
			return 0
		fi
	done
	return 1
}

macos_brew_ensure_path() {
	local brew_bin
	brew_bin="$(macos_brew_bin)" || return 1
	if command -v brew >/dev/null 2>&1; then
		local p
		p="$(command -v brew)"
		[[ "$p" == "$brew_bin" ]] && return 0
	fi
	eval "$("$brew_bin" shellenv)"
	return 0
}

unset _macos_brew_lib