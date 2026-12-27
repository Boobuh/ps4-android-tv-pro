#!/usr/bin/env bash
# The one secret/privacy scan before any push or release (user rule: never leak
# private data, keys or envs). Scans added lines of the staged diff, or files.
#
#   bash scripts/atv-secret-scan.sh              # staged diff (git add first)
#   bash scripts/atv-secret-scan.sh FILE...      # whole files (PKG, archives; binary OK)
#
# Guardrail (2026-12-27): the shell's grep is ugrep here; on a diff containing a
# binary (.ko) it treated the input as binary and printed nothing — a silent
# "clean". This scan forces C-locale text mode (-a) and runs a positive control
# first, so a broken matcher fails loudly instead of passing.
# Exit 0 = clean, 1 = hits found (listed), 2 = scanner broken.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# Credentials and machine paths (a home path starts a path: Android's /data/system/users/0 is no
# home path). LAN defaults in dev scripts are reported as INFO.
PAT='BEGIN [A-Z ]*PRIVATE KEY|ssh-(ed25519|rsa) AAAA|(^|[^A-Za-z0-9_.-])/Users/|api[_-]?key *[:=]|token *=|password *=|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20}|github_pat_[A-Za-z0-9_]{20}|sk-[A-Za-z0-9]{20}'
# Personal patterns (name, email) stay local: tools/secret-scan.private is git-ignored,
# one regex per line, so the public repo never carries them.
PRIV="$ROOT/tools/secret-scan.private"
if [[ -s "$PRIV" ]]; then PAT="$PAT|$(grep -v '^#' "$PRIV" | grep -v '^$' | paste -sd'|' -)"; else echo "note: no $PRIV (personal patterns not checked)" >&2; fi
INFO='10\.0\.1\.[0-9]+'
g() { LC_ALL=C command grep -a "$@"; }

# Positive control: the matcher must see a planted hit inside binary-looking input.
if ! printf 'x\0\001 /Users/someone ghp_%s\n' "$(printf 'A%.0s' {1..24})" | g -qE "$PAT"; then
	echo "SCANNER BROKEN: positive control not matched" >&2
	exit 2
fi

hits=0
if (($#)); then
	for f in "$@"; do
		out=$(g -oE "$PAT" "$f" | sort | uniq -c || true)
		if [[ -n "$out" ]]; then echo "HIT in $f:"; echo "$out"; hits=1; fi
	done
else
	names=$(git diff --cached --name-only)
	if g -iE '(^|/)(\.env[^/]*|id_[a-z0-9]+|[^/]*ed25519[^/]*|[^/]*\.pem|[^/]*\.key)$|^tools/ssh/' <<<"$names"; then
		echo "HIT: staged file name looks like a secret (above)"; hits=1
	fi
	# The scanner's own pattern list is excluded (it would match itself).
added=$(git diff --cached --text -U0 -- . ':!scripts/atv-secret-scan.sh' | g -E '^\+' || true)
	out=$(g -inE "$PAT" <<<"$added" || true)
	if [[ -n "$out" ]]; then echo "HIT in staged diff:"; cut -c1-160 <<<"$out"; hits=1; fi
	info=$(g -nE "$INFO" <<<"$added" || true)
	[[ -z "$info" ]] || { echo "INFO (LAN defaults, not secrets):"; cut -c1-120 <<<"$info"; }
fi
if ((hits)); then echo "secret scan: HITS FOUND"; exit 1; fi
echo "secret scan: clean"
