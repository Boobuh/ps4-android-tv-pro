#!/usr/bin/env bash
# Ensure Homebrew exists and common Android TV / PS4 dev CLIs are installed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/macos-brew.sh
source "$ROOT/scripts/lib/macos-brew.sh"

if [[ "$(uname -s)" != Darwin ]]; then
	echo "This script is for macOS only." >&2
	exit 1
fi

install_user_homebrew() {
	local prefix="${HOME}/.homebrew"
	if [[ -x "${prefix}/bin/brew" ]]; then
		return 0
	fi
	echo "Installing Homebrew to ${prefix} (no sudo)…"
	mkdir -p "${prefix}"
	curl -fsSL https://github.com/Homebrew/brew/tarball/master | tar xz --strip-components=1 -C "${prefix}"
}

if ! macos_brew_bin >/dev/null; then
	if [[ -w /opt/homebrew ]] 2>/dev/null || sudo -n true 2>/dev/null; then
		echo "Trying official Homebrew installer (may prompt for password)…"
		NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || true
	fi
	if ! macos_brew_bin >/dev/null; then
		install_user_homebrew
	fi
fi

macos_brew_ensure_path || {
	echo "Homebrew install failed." >&2
	exit 1
}

echo "OK: $(brew --version | head -1) at $(command -v brew)"

# Formulae used on the Mac (Docker still does release builds; these are for local tooling).
# git: use /usr/bin/git or tools/bin/git — installing via brew at ~/.homebrew builds gettext from source.
BREW_PACKAGES=(ripgrep ffmpeg gh)
for pkg in "${BREW_PACKAGES[@]}"; do
	if brew list "$pkg" >/dev/null 2>&1; then
		echo "  have: $pkg"
	else
		echo "  installing: $pkg"
		brew install -q "$pkg"
	fi
done

# Optional: timidity for snd0.at9 menu encoding on Mac (Docker has apt packages).
if grep -qx timidity-plus <<<"$(brew search timidity 2>/dev/null)"; then
	if brew list timidity-plus >/dev/null 2>&1; then
		echo "  have: timidity-plus"
	else
		echo "  installing: timidity-plus (menu MIDI → WAV on Mac)"
		brew install -q timidity-plus || true
	fi
fi

bash "$ROOT/scripts/macos-install-ripgrep.sh"
bash "$ROOT/scripts/macos-install-gh.sh"
bash "$ROOT/scripts/macos-setup-shell-path.sh"

echo ""
echo "Done. Open a new terminal or: source ~/.zshrc"
echo "Verify: command -v brew && brew --version"