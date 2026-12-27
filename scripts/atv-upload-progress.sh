#!/usr/bin/env bash
# Progress of a PKG upload: one plain line every few seconds (read-only).
#   bash scripts/atv-upload-progress.sh PKG ftp|ssh [SECONDS]
# android-tv-upload-pkg.sh starts it for every upload; it also watches an upload
# that is already running. It only reads the size of the file on the console:
# the Orbis FTP listing (ftp) or <name>.part over Android SSH (ssh). It ends when
# the whole file is there, when the upload process (ATV_UPLOAD_PID) ends, or when
# the console has not answered for 5 minutes. Prints, for example:
#   upload Android-TV-b306-msioff.pkg: 62.7% (1.96 of 3.12 GB), 3.8 MB/s, ~5 min left
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG=${1:?usage: atv-upload-progress.sh PKG ftp|ssh [SECONDS]}
VIA=${2:?usage: atv-upload-progress.sh PKG ftp|ssh [SECONDS]}
EVERY=${3:-15}
[[ -f $PKG ]] || { echo "no such file: $PKG" >&2; exit 2; }
case $VIA in ftp|ssh) ;; *) echo "route must be ftp or ssh" >&2; exit 2 ;; esac
# shellcheck source=lib/atv-console-hosts.sh
source "$ROOT/scripts/lib/atv-console-hosts.sh"
DEST="${ATV_PKG_FTP_NAME:-$(basename "$PKG")}"
SIZE=$(wc -c < "$PKG" | tr -d ' ')

remote_size() {
	if [[ $VIA == ftp ]]; then
		curl -s --max-time 10 "ftp://$ORBIS_HOST:$PORT/data/pkg/" | tr -d '\r' | awk -v f="$DEST" '$NF == f {print $5; exit}'
	else
		ssh "${SSH_OPTS[@]}" "root@$ANDROID_HOST" "stat -c %s '$MNT/data/pkg/$DEST.part' 2>/dev/null || stat -c %s '$MNT/data/pkg/$DEST' 2>/dev/null" 2>/dev/null | tr -d '\r'
	fi
}

prev=; prev_t=; rate=0; silent=0
while :; do
	if [[ -n ${ATV_UPLOAD_PID:-} ]] && ! kill -0 "$ATV_UPLOAD_PID" 2>/dev/null; then exit 0; fi
	now=$(date +%s)
	n=$(remote_size)
	if [[ $n =~ ^[0-9]+$ ]]; then
		silent=0
		if [[ -n $prev ]] && (( now > prev_t && n >= prev )); then rate=$(( (n - prev) / (now - prev_t) )); fi
		awk -v n="$n" -v t="$SIZE" -v r="$rate" -v f="$DEST" 'BEGIN {
			line = sprintf("upload %s: %.1f%% (%.2f of %.2f GB)", f, n * 100 / t, n / 1e9, t / 1e9)
			if (r > 0) line = line sprintf(", %.1f MB/s, ~%d min left", r / 1e6, (t - n) / r / 60 + 0.5)
			print line
		}'
		(( n >= SIZE )) && { echo "upload $DEST: all bytes there (the upload checks them next)"; exit 0; }
		prev=$n; prev_t=$now
	else
		silent=$((silent + EVERY))
		(( silent >= 300 )) && { echo "upload $DEST: console not answering for 5 min; progress display stopped"; exit 0; }
	fi
	sleep "$EVERY"
done
