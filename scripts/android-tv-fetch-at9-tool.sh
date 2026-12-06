#!/usr/bin/env bash
# Fetch Sony-community AT9 encoder (not redistributed in-repo; operator download).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/build/android-tv-deps/at9"
ZIP="${ATV_AT9_TOOL_ZIP:-$DEST/AT9_AT3_Converter.zip}"

mkdir -p "$DEST"

if [[ -x "$DEST/PS4_at9tool.exe" ]] || [[ -f "$DEST/PS4_at9tool.exe" ]]; then
	echo "OK: $DEST/PS4_at9tool.exe"
	exit 0
fi

if [[ -f "$ZIP" ]]; then
	:
elif [[ -n "${ATV_AT9_TOOL_URL:-}" ]]; then
	curl -fsSL -o "$ZIP" "$ATV_AT9_TOOL_URL"
else
	echo "Place BMK AT9&AT3 Converter v2.3+ (PS4_at9tool.exe) in:" >&2
	echo "  $DEST/PS4_at9tool.exe" >&2
	echo "Or set ATV_AT9_TOOL_ZIP=/path/to/AT9_AT3_Converter.zip" >&2
	echo "See: releases/release-1.0/artwork/README.md" >&2
	exit 1
fi

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
unzip -q -o "$ZIP" -d "$tmpdir"
exe="$(find "$tmpdir" -iname 'PS4_at9tool.exe' -o -iname 'AT9_AT3_Converter*.exe' 2>/dev/null | head -1)"
[[ -n "$exe" ]] || { echo "No PS4_at9tool.exe in $ZIP" >&2; exit 1; }
cp "$exe" "$DEST/PS4_at9tool.exe"
chmod +x "$DEST/PS4_at9tool.exe" 2>/dev/null || true
echo "Installed $DEST/PS4_at9tool.exe"