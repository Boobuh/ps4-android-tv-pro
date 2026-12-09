#!/usr/bin/env bash
# Put GitHub CLI (gh) on PATH permanently: ~/.local/bin + repo tools/bin shim.
# Prefers Homebrew when available; otherwise installs official Darwin binary (no sudo).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_BIN="$ROOT/tools/bin"
LINK_DIR="${LINK_DIR:-$HOME/.local/bin}"
SHARE_DIR="${SHARE_DIR:-$HOME/.local/share/gh-cli}"

# shellcheck source=lib/macos-brew.sh
source "$ROOT/scripts/lib/macos-brew.sh"
# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"

find_gh_bin() {
	local c
	for c in \
		"${LINK_DIR}/gh" \
		"${HOME}/.homebrew/bin/gh" \
		"/opt/homebrew/bin/gh" \
		"/usr/local/bin/gh"
	do
		[[ -x "$c" ]] && echo "$c" && return 0
	done
	return 1
}

install_via_brew() {
	[[ "$(uname -s)" == Darwin ]] || return 1
	macos_brew_ensure_path 2>/dev/null || return 1
	command -v brew >/dev/null 2>&1 || return 1
	brew list gh >/dev/null 2>&1 || brew install -q gh
	return 0
}

install_official_binary() {
	[[ "$(uname -s)" == Darwin ]] || return 1
	local arch tag ver url tmp tarball dest
	case "$(uname -m)" in
	arm64 | aarch64) arch="arm64" ;;
	x86_64) arch="amd64" ;;
	*)
		echo "Unsupported arch: $(uname -m)" >&2
		return 1
		;;
	esac

	tag="$(curl -fsSL https://api.github.com/repos/cli/cli/releases/latest | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')"
	ver="${tag#v}"
	url="https://github.com/cli/cli/releases/download/${tag}/gh_${ver}_macOS_${arch}.zip"
	tmp="$(mktemp -d)"
	trap 'rm -rf "$tmp"' RETURN
	echo "Downloading GitHub CLI ${tag} (${arch})…"
	curl -fsSL -o "$tmp/gh.zip" "$url"
	python3 - <<PY
import zipfile
from pathlib import Path
zf = zipfile.ZipFile(Path("$tmp") / "gh.zip")
zf.extractall(Path("$tmp") / "out")
PY
	# Zip entries often lack +x; locate by name then chmod.
	dest="$(find "$tmp/out" -type f -path '*/bin/gh' | head -1)"
	[[ -n "$dest" ]] || dest="$(find "$tmp/out" -type f -name gh | head -1)"
	[[ -n "$dest" ]] || {
		echo "gh binary missing from release archive" >&2
		return 1
	}
	chmod +x "$dest"
	mkdir -p "$LINK_DIR" "$SHARE_DIR"
	# Keep a stable copy + link (survives PATH without brew).
	cp -f "$dest" "$SHARE_DIR/gh"
	chmod +x "$SHARE_DIR/gh"
	ln -sfn "$SHARE_DIR/gh" "$LINK_DIR/gh"
	return 0
}

GH_SRC=""
GH_SRC="$(find_gh_bin)" || true
if [[ -z "$GH_SRC" ]]; then
	if ! install_via_brew; then
		install_official_binary || {
			echo "Could not install gh. On macOS: brew install gh  OR  bash scripts/macos-install-gh.sh" >&2
			exit 1
		}
	fi
	GH_SRC="$(find_gh_bin)" || true
fi
[[ -n "$GH_SRC" && -x "$GH_SRC" ]] || {
	echo "gh installed but binary not found on PATH" >&2
	exit 1
}

mkdir -p "$LINK_DIR" "$REPO_BIN"
chmod +x "$REPO_BIN/gh"
# Prefer stable ~/.local/bin entry so non-repo shells work too.
if [[ "$GH_SRC" != "$LINK_DIR/gh" ]]; then
	ln -sfn "$GH_SRC" "$LINK_DIR/gh"
fi

export PATH="$REPO_BIN:$LINK_DIR:$PATH"
bash "$ROOT/scripts/macos-setup-shell-path.sh" >/dev/null 2>&1 || true

echo "OK — gh ($("$REPO_BIN/gh" --version | head -1))"
echo "  $REPO_BIN/gh"
echo "  $LINK_DIR/gh -> $(readlink "$LINK_DIR/gh" 2>/dev/null || echo "$GH_SRC")"
echo ""
echo "Verify in a new terminal: command -v gh && gh --version"
