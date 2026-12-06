#!/usr/bin/env bash
# Build sce_sys/snd0.at9 from artwork/snd0-loop.wav (requires Sony PS4_at9tool + Wine on Linux, or native .exe).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ART="$ROOT/releases/release-1.0/artwork"
WAV="$ART/snd0-loop.wav"
OUT="$ART/snd0.at9"

[[ -f "$WAV" ]] || {
	echo "Missing $WAV — run: python3 $ART/build-menu-assets.py" >&2
	exit 1
}

TOOL="${ATV_AT9_TOOL:-$ROOT/build/android-tv-deps/at9/PS4_at9tool.exe}"
[[ -f "$TOOL" ]] || {
	echo "Place PS4_at9tool.exe (AT9 AT3 Converter V2.3) at:" >&2
	echo "  $ROOT/build/android-tv-deps/at9/PS4_at9tool.exe" >&2
	echo "Or set ATV_AT9_TOOL=/path/to/PS4_at9tool" >&2
	exit 1
}

rm -f "$OUT"
if [[ "$TOOL" == *.exe ]]; then
	WINE="$(command -v wine64 || command -v wine)"
	[[ -n "$WINE" ]] || { echo "Wine required for PS4_at9tool.exe" >&2; exit 1; }
	export WINEDEBUG="${WINEDEBUG:--all}"
	export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree,mshtml=}"
	(cd "$ART" && "$WINE" "$TOOL" -e -br 192 -fs 48000 -wholeloop "$(basename "$WAV")" snd0.at9)
else
	(cd "$ART" && "$TOOL" -e -br 192 -fs 48000 -wholeloop "$(basename "$WAV")" snd0.at9)
fi

[[ -f "$OUT" ]] || { echo "Encoder did not create $OUT" >&2; exit 1; }
echo "OK $OUT ($(wc -c <"$OUT") bytes)"