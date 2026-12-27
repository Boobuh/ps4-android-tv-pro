#!/usr/bin/env bash
# The one lint gate before any commit, push or release (user rule: everything
# linted, no errors anywhere). Shell: shellcheck at warning level. Python: ruff
# with ruff.toml. Both run in pinned images so results never drift.
#
#   bash scripts/atv-lint.sh        # exit 0 = clean, 1 = findings, 2 = linter broken
#
# Not linted, on purpose: releases/release-1.0/runtime/ — the sources of the
# frozen boot initramfs (sha pinned in scripts/lib/atv-limits.env) plus upstream
# Android-x86 init.sh. Editing them cannot change the frozen bytes and would make
# the sources disagree with what boots (one source of truth).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SHELLCHECK_IMAGE="koalaman/shellcheck@sha256:c9a9cafadb136460fb5a362f6d111427486be1762adb3493d80a56a53c1cc00f"  # v0.12.0
RUFF_IMAGE="ghcr.io/astral-sh/ruff@sha256:49a800f3cfca89f992186078528dc5b8d331c25256b215b598dabcaa982f98fb"  # 0.17.8
FROZEN='^releases/release-1\.0/runtime/'
sc() { docker run --rm -v "$ROOT":/mnt -w /mnt "$SHELLCHECK_IMAGE" -S warning "$@"; }
rf() { docker run --rm -v "$ROOT":/io -w /io "$RUFF_IMAGE" check --no-cache --quiet "$@"; }

# Positive controls: a broken linter must fail loudly, never pass silently.
ctl="$(mktemp -d "$ROOT/tmp/lint-control.XXXXXX")"
trap 'rm -rf "$ctl"' EXIT
printf '#!/bin/sh\nunused=1\n' > "$ctl/c.sh"
printf 'import os\n' > "$ctl/c.py"
if sc "${ctl#"$ROOT"/}/c.sh" >/dev/null 2>&1; then echo "LINTER BROKEN: shellcheck missed a planted warning" >&2; exit 2; fi
if rf "${ctl#"$ROOT"/}/c.py" >/dev/null 2>&1; then echo "LINTER BROKEN: ruff missed a planted error" >&2; exit 2; fi

# bash 3.2 (macOS): no mapfile.
files() { git ls-files --cached --others --exclude-standard -- "$@" | grep -Ev "$FROZEN" | sort -u | while read -r f; do if [[ -f $f ]]; then echo "$f"; fi; done; }
# Overlay bin/ also holds static binaries (atv-runtime-tools-build.sh): only scripts (#!) are shell.
SH=(); while read -r f; do if [[ $f == *.sh || $(head -c 2 "$f") == '#!' ]]; then SH+=("$f"); fi; done < <(files '*.sh' 'releases/release-1.0/hdd-overlay*/system/bin/*')
PY=(); while read -r f; do PY+=("$f"); done < <(files '*.py')
rc=0
echo "shellcheck: ${#SH[@]} files"; sc "${SH[@]}" || rc=1
echo "ruff: ${#PY[@]} files"; rf "${PY[@]}" || rc=1
[[ $rc == 0 ]] && echo "lint clean" || echo "lint FAILED" >&2
exit "$rc"
