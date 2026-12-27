#!/usr/bin/env bash
# Pull all Android TV logs + boot assets from GoldHEN FTP and print diagnosis + manifest.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib/ps4-android-log-inventory.sh
source "$ROOT/scripts/lib/ps4-android-log-inventory.sh"
HOST="${PS4_HOST:-10.0.1.23}"
PORT="${PS4_FTP_PORT:-2121}"
OUT="${1:-$ROOT/tmp/ps4-android-tv-logs-deep}"
mkdir -p "$OUT"
BASE="ftp://${HOST}:${PORT}"
PREFIX="${PS4_ATV_LOG_ROOT}"

MANIFEST="$OUT/_manifest.txt"
: >"$MANIFEST"
printf "status\tbytes\tremote\tnotes\n" >>"$MANIFEST"

# -m caps hang on GoldHEN FTP (directory LIST can stall forever with only --connect-timeout).
curl -sS --connect-timeout 8 -m 20 "${BASE}/${PREFIX}/logs/" -o "$OUT/_ftp_logs_listing.txt" || true
curl -sS --connect-timeout 8 -m 20 "${BASE}/${PREFIX}/logs/previous/" -o "$OUT/_ftp_logs_previous_listing.txt" 2>/dev/null || true
curl -sS --connect-timeout 8 -m 20 "${BASE}/${PREFIX}/boot/" -o "$OUT/_ftp_boot_listing.txt" || true

pull_one() {
  local remote="$1"
  local note="${2:-}"
  local dest
  dest="$OUT/$(echo "$remote" | tr '/' '_')"
  if curl -sf --connect-timeout 5 -m 300 -o "$dest" "${BASE}/${remote}"; then
    local bytes
    bytes=$(wc -c <"$dest" | tr -d ' ')
    echo "OK $remote ($bytes B)"
    printf "OK\t%s\t%s\t%s\n" "$bytes" "$remote" "$note" >>"$MANIFEST"
    return 0
  fi
  echo "skip $remote"
  printf "MISSING\t0\t%s\t%s\n" "$remote" "$note" >>"$MANIFEST"
  return 1
}

pull_listing_files() {
  local listing="$1"
  local dir_remote="$2"
  [[ -f "$listing" ]] || return 0
  while read -r _ perm _ _ _ _ _ _ name; do
    [[ "$perm" == -* ]] || continue
    [[ -n "$name" ]] || continue
    [[ "$name" == "previous" ]] && continue
    pull_one "${dir_remote}/${name}" "ftp listing" || true
  done < <(grep -v '^total' "$listing" 2>/dev/null || true)
}

while IFS='|' read -r _name relpath note; do
  [[ -n "$relpath" ]] || continue
  pull_one "${PREFIX}/${relpath}" "$note" || true
done < <(echo "$PS4_ATV_KNOWN_LOGS" | grep -v '^$')

for f in \
  "${PREFIX}/logs/launcher.previous.log" \
  "${PREFIX}/boot/bzImage-baikal" \
  "${PREFIX}/boot/initramfs.cpio.xz" \
  "${PREFIX}/boot/bzImage" \
  "${PREFIX}/boot/bootargs.txt" \
  "${PREFIX}/boot/vram.txt" \
  "${PREFIX}/boot/boot-profile.txt" \
  "${PREFIX}/boot/linux.elf"; do
  pull_one "$f" "boot asset" || true
done

pull_listing_files "$OUT/_ftp_logs_listing.txt" "${PREFIX}/logs"
pull_listing_files "$OUT/_ftp_logs_previous_listing.txt" "${PREFIX}/logs/previous"

echo "--- diagnosis ---"
LA="$OUT/$(echo "${PREFIX}/logs/launcher.log" | tr '/' '_')"
PREV="$OUT/$(echo "${PREFIX}/logs/previous/launcher.log" | tr '/' '_')"
if [[ -f "$LA" ]]; then
  rg -i '1\.1-b|stage=7|Previous start|payload SHA256|southbridge|Boot profile|never wrote|Handoff|on-screen' "$LA" 2>/dev/null || true
  for BP in "$OUT/$(echo "${PREFIX}/logs/boot-profile.txt" | tr '/' '_')" \
            "$OUT/$(echo "${PREFIX}/boot/boot-profile.txt" | tr '/' '_')"; do
    [[ -f "$BP" ]] && echo "boot-profile: $(tr -d '\n' <"$BP") (${BP##*/})"
  done
  if rg -q 'Linux never wrote its logs' "$LA" 2>/dev/null; then
    echo "VERDICT: Linux did not reach initramfs logging (early kernel hang or instant death)."
  fi
else
  echo "No launcher.log pulled (FTP off or wrong host? PS4_HOST=$HOST)"
fi
if [[ -f "$PREV" ]]; then
  echo "--- previous/launcher.log (last run) ---"
  head -15 "$PREV"
fi

echo "--- log presence (current logs/) ---"
for want in early-boot-scratch.log progress.log bootstrap.log kernel.log kernel-tail.log hardware.txt \
  android-stages.log android.log running.log display-ready.log; do
  p="$OUT/$(echo "${PREFIX}/logs/${want}" | tr '/' '_')"
  [[ -f "$p" ]] && echo "HAVE $want ($(wc -c <"$p") bytes)" || echo "MISSING $want"
done

echo "--- log presence (logs/previous/) ---"
for want in progress.log kernel.log kernel-tail.log bootstrap.log launcher.log; do
  p="$OUT/$(echo "${PREFIX}/logs/previous/${want}" | tr '/' '_')"
  [[ -f "$p" ]] && echo "HAVE previous/$want ($(wc -c <"$p") bytes)" || echo "MISSING previous/$want"
done

missing_n=$(grep -c '^MISSING' "$MANIFEST" || true)
ok_n=$(grep -c '^OK' "$MANIFEST" || true)
echo "Manifest: $ok_n present, $missing_n missing — $MANIFEST"
echo "Saved under $OUT"
echo "Full check: bash scripts/android-tv-console-check-all-logs.sh"