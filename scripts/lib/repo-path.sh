# shellcheck shell=bash
# Canonical PATH for this repo (tools/bin, Homebrew, ~/.local). Safe to source anywhere.
_repo_path_lib="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
_repo_path_root="$(cd "$_repo_path_lib/../.." && pwd)"
export PATH="$_repo_path_root/tools/bin:${HOME}/.local/bin:${HOME}/.homebrew/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

# Full Homebrew env (HOMEBREW_PREFIX, etc.) when brew exists — avoids `(eval):1: command not found: brew`.
# shellcheck source=macos-brew.sh
source "$_repo_path_lib/macos-brew.sh" 2>/dev/null || true
macos_brew_ensure_path 2>/dev/null || true

unset _repo_path_lib _repo_path_root