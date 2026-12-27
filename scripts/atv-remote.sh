#!/usr/bin/env bash
# Drive Android TV on the PS4 from this computer (the one procedure, while the
# console has no working input in Android: Bluetooth and HDMI-CEC are not up).
#   bash scripts/atv-remote.sh shot [file.png]       screenshot (default build/atv-screen.png)
#   bash scripts/atv-remote.sh tap X Y               tap at screen pixels (1920x1080)
#   bash scripts/atv-remote.sh text 'some text'      type into the focused field (keyboard open)
#   bash scripts/atv-remote.sh key HOME|BACK|ENTER|DPAD_UP|...
#   bash scripts/atv-remote.sh launch com.package    start an app's launcher activity
#   bash scripts/atv-remote.sh stop com.package      force-stop an app
#   bash scripts/atv-remote.sh focus                 the window that has focus
# Screenshots are written to a file on the device first: `exec-out screencap`
# mixes Mesa warnings into the PNG on this build.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_ANDROID_HOST:-10.0.1.6}"
ADB="${ADB:-$ROOT/tools/dl-platform-tools/platform-tools/adb}"
D="$HOST:5555"
cmd="${1:-}"; shift || true
usage() { sed -n '3,10p' "$0" >&2; exit 2; }
case "$cmd" in shot|tap|text|key|launch|stop|focus) ;; *) usage ;; esac
"$ADB" connect "$D" >/dev/null 2>&1 || true
sh_() { "$ADB" -s "$D" shell "$@" 2>&1 | grep -vE '^Mesa |^Please report|^$' || true; }
case "$cmd" in
	shot)
		out="${1:-$ROOT/build/atv-screen.png}"; mkdir -p "$(dirname "$out")"
		sh_ 'screencap -p /data/local/tmp/atv-screen.png' >/dev/null
		"$ADB" -s "$D" pull /data/local/tmp/atv-screen.png "$out" >/dev/null
		echo "$out" ;;
	tap) [[ $# -eq 2 ]] || usage; sh_ "input tap $1 $2" ;;
	text) [[ $# -ge 1 ]] || usage; t="$*"; sh_ "input text '${t//\'/}'" ;;
	key) [[ $# -eq 1 ]] || usage; k="${1#KEYCODE_}"; sh_ "input keyevent KEYCODE_$k" ;;
	launch) [[ $# -eq 1 ]] || usage; sh_ "monkey -p $1 -c android.intent.category.LAUNCHER 1" >/dev/null; echo "launched $1" ;;
	stop) [[ $# -eq 1 ]] || usage; sh_ "am force-stop $1"; echo "stopped $1" ;;
	focus) sh_ 'dumpsys window | grep -m1 mCurrentFocus' ;;
esac
