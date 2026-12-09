#!/usr/bin/env bash
# Append repo PATH + Homebrew to ~/.zshrc if not already present.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_BIN="$ROOT/tools/bin"
LINK_DIR="${HOME}/.local/bin"
MARK="# ps4-android-tv-pro dev PATH"
LINE='export PATH="'"$REPO_BIN:$LINK_DIR:"'$HOME/.homebrew/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"'
BREW_MARK="# ps4-android-tv-pro Homebrew shellenv"
BREW_LINE='if [[ -x "$HOME/.homebrew/bin/brew" ]]; then eval "$("$HOME/.homebrew/bin/brew" shellenv)"; elif [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"; elif [[ -x /usr/local/bin/brew ]]; then eval "$(/usr/local/bin/brew shellenv)"; fi'

# Prefer ~/.zshenv when ~/.zshrc is Apple-owned (common on shared Macs); zshenv runs in Cursor agent zsh too.
shell_rc="${ZDOTDIR:-$HOME}/.zshenv"
if [[ -f "${ZDOTDIR:-$HOME}/.zshrc" ]] && [[ -w "${ZDOTDIR:-$HOME}/.zshrc" ]] 2>/dev/null; then
	shell_rc="${ZDOTDIR:-$HOME}/.zshrc"
elif [[ -w "${ZDOTDIR:-$HOME}/.zprofile" ]] 2>/dev/null; then
	shell_rc="${ZDOTDIR:-$HOME}/.zprofile"
elif [[ ! -w "$shell_rc" ]] 2>/dev/null && [[ -w "${ZDOTDIR:-$HOME}/.bash_profile" ]] 2>/dev/null; then
	shell_rc="${ZDOTDIR:-$HOME}/.bash_profile"
fi
if [[ ! -w "${ZDOTDIR:-$HOME}" ]] 2>/dev/null; then
	echo "WARN: home not writable for $(whoami); skipping shell rc update" >&2
elif [[ -f "${ZDOTDIR:-$HOME}/.zshrc" ]] && [[ ! -w "${ZDOTDIR:-$HOME}/.zshrc" ]] 2>/dev/null; then
	echo "NOTE: ~/.zshrc not writable — configuring $shell_rc instead." >&2
fi
[[ -f "$shell_rc" ]] || touch "$shell_rc"

if grep -qF "$MARK" "$shell_rc" 2>/dev/null; then
	echo "Already configured in $shell_rc"
elif [[ -w "$shell_rc" ]]; then
	{
		echo ""
		echo "$MARK"
		echo "$LINE"
		echo "$BREW_MARK"
		echo "$BREW_LINE"
	} >>"$shell_rc"
	echo "Appended to $shell_rc"
else
	echo "Could not write $shell_rc — add manually:" >&2
	echo "  $LINE" >&2
fi

mkdir -p "$LINK_DIR" "$REPO_BIN"
chmod +x "$REPO_BIN/rg" "$REPO_BIN/brew" "$REPO_BIN/git" "$REPO_BIN/gh" 2>/dev/null || true

echo "Run: source $shell_rc   (or open a new terminal)"
echo "Verify: which brew rg gh   → Homebrew + $REPO_BIN/{rg,gh}"