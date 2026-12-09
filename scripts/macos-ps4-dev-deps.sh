#!/usr/bin/env bash
# Mac-side tools for PS4 Android TV (remote, logs, optional local encode).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"
# shellcheck source=lib/macos-brew.sh
source "$ROOT/scripts/lib/macos-brew.sh"
macos_brew_ensure_path 2>/dev/null || true

missing=()
for c in ssh scp curl python3 expect; do
	command -v "$c" >/dev/null || missing+=("$c")
done
if ((${#missing[@]})); then
	echo "Missing: ${missing[*]} — install Xcode Command Line Tools: xcode-select --install" >&2
	exit 1
fi

if ! python3 -c 'import PIL' 2>/dev/null; then
	echo "Installing Pillow for fb→PNG screenshots (pip --user)…"
	python3 -m pip install --user pillow
fi

chmod +x "$ROOT/tools/bin/rg" "$ROOT/tools/bin/brew" "$ROOT/tools/bin/gh" 2>/dev/null || true
if ! "$ROOT/tools/bin/rg" --version >/dev/null 2>&1; then
	echo "Installing ripgrep (rg) for log grepping…"
	bash "$ROOT/scripts/macos-install-ripgrep.sh" || true
fi
if ! "$ROOT/tools/bin/gh" --version >/dev/null 2>&1; then
	echo "Installing GitHub CLI (gh)…"
	bash "$ROOT/scripts/macos-install-gh.sh" || true
fi

if command -v brew >/dev/null 2>&1; then
	echo "OK: brew ($(brew --version 2>/dev/null | head -1))"
else
	echo "brew: not on PATH — run: bash scripts/macos-install-homebrew.sh" >&2
fi
if command -v rg >/dev/null 2>&1; then
	echo "OK: rg ($(rg --version 2>/dev/null | head -1))"
else
	echo "rg: not ready — run: bash scripts/macos-install-ripgrep.sh" >&2
fi
if command -v gh >/dev/null 2>&1; then
	echo "OK: gh ($(gh --version 2>/dev/null | head -1))"
else
	echo "gh: not ready — run: bash scripts/macos-install-gh.sh" >&2
fi

set +e
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh" 2>/dev/null
set -e
if command -v docker >/dev/null 2>&1; then
	echo "OK: docker ($(docker version --format '{{.Client.Version}}' 2>/dev/null || echo found))"
else
	echo "Docker CLI: not on PATH — run: bash scripts/macos-install-docker-cli.sh" >&2
	echo "  (Docker Desktop app must be installed under /Applications/Docker.app)" >&2
fi

echo "OK: ssh, scp, curl, expect, python3 (+ Pillow if needed)."