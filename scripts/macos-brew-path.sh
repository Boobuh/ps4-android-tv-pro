#!/usr/bin/env bash
# Put Homebrew on PATH when installed (any standard location).
# Usage: source scripts/macos-brew-path.sh
_macos_brew_path_root="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
# shellcheck source=lib/macos-brew.sh
source "$_macos_brew_path_root/lib/macos-brew.sh"
unset _macos_brew_path_root

if macos_brew_ensure_path; then
	return 0 2>/dev/null || exit 0
fi

echo "brew: not installed — run: bash scripts/macos-install-homebrew.sh" >&2
return 1 2>/dev/null || exit 1