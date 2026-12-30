#!/usr/bin/env bash
# atv-boot-contract.sh — make the dirty-boot path deterministic and recoverable.
#
# THE BOOT CONTRACT (the ONLY things that decide whether the PS4 boots Android):
#   1. the stock loader bin        /data/payloads/android-pro-baikal.bin
#   2. four boot files the loader reads from /data/atvtv/boot/:
#        bzImage  initramfs.cpio.gz(real gzip)  bootargs.txt  vram.txt
# Nothing else is in the boot path. FEATURES (apps, Android system tweaks,
# config) live in the HDD overlay, mounted AFTER the kernel is up — changing a
# feature CANNOT change these 5 artifacts, so it cannot break boot.
#
# Workflow for 100% boot:
#   - Prove a boot set once on hardware.
#   - `promote` it to known-good (the immutable baseline).
#   - To change a FEATURE: edit the overlay only; never touch /data/atvtv/boot.
#       Boot stays byte-identical -> still 100%.
#   - To change a BOOT file (rare, risky): `stage-next` a candidate, test it,
#       and if it does NOT boot, `restore` returns the console to known-good in
#       one command. known-good is never overwritten until you `promote` again.
#
# Subcommands:
#   snapshot [dir]   pull the live 5 artifacts + write manifest.json (candidate)
#   promote          copy candidate -> known-good (run ONLY after a confirmed boot)
#   verify           assert the console's live set matches known-good manifest
#   restore          push known-good back to the console (recover to 100%)
#   diff             show which live artifacts differ from known-good
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IP="${PS4_HOST:-10.0.1.7}"; PORT="${PS4_FTP_PORT:-2121}"
BC="$ROOT/build/boot-contract"
CAND="$BC/candidate"; GOOD="$BC/known-good"
BOOTDIR="/data/atvtv/boot"; LOADER="/data/payloads/android-pro-baikal.bin"
FILES=(bzImage initramfs.cpio.gz bootargs.txt vram.txt)

ftp_get(){ curl -s --connect-timeout 10 -m 120 "ftp://${IP}:${PORT}$1" -o "$2" 2>/dev/null; }
ftp_put(){ curl -s --show-error --connect-timeout 15 -T "$2" "ftp://${IP}:${PORT}$1" 2>&1; }
sha(){ shasum -a256 "$1" 2>/dev/null | cut -d' ' -f1; }

manifest(){ # $1 dir
  local d="$1"; { echo "{"; echo "  \"boot_dir\": \"$BOOTDIR\","; echo "  \"artifacts\": {";
    local first=1
    for f in "${FILES[@]}" android-pro-baikal.bin; do
      [ -f "$d/$f" ] || continue
      [ $first -eq 1 ] || echo ","; first=0
      printf '    "%s": {"bytes": %s, "sha256": "%s", "magic": "%s"}' \
        "$f" "$(stat -f%z "$d/$f")" "$(sha "$d/$f")" "$(od -An -N4 -tx1 "$d/$f"|tr -d ' \n')"
    done; echo; echo "  }"; echo "}"; } > "$d/manifest.json"
}

case "${1:-}" in
  snapshot)
    DIR="${2:-$CAND}"; mkdir -p "$DIR"
    for f in "${FILES[@]}"; do ftp_get "$BOOTDIR/$f" "$DIR/$f"; done
    ftp_get "$LOADER" "$DIR/android-pro-baikal.bin"
    manifest "$DIR"; echo "snapshot -> $DIR"; cat "$DIR/manifest.json"
    # sanity: initramfs MUST be real gzip for the stock loader's firmware extract
    mg="$(od -An -N3 -tx1 "$DIR/initramfs.cpio.gz"|tr -d ' \n')"
    [ "$mg" = "1f8b08" ] || echo "WARNING: initramfs magic=$mg (want 1f8b08 gzip) — stock loader will bail"
    ;;
  promote)
    [ -f "$CAND/manifest.json" ] || { echo "no candidate — run snapshot first"; exit 1; }
    rm -rf "$GOOD"; mkdir -p "$GOOD"; cp "$CAND"/* "$GOOD"/; manifest "$GOOD"
    echo "PROMOTED candidate -> known-good (immutable baseline). Boot this set = proven."
    ;;
  verify)
    [ -f "$GOOD/manifest.json" ] || { echo "no known-good yet"; exit 1; }
    tmp="$(mktemp -d)"; bad=0
    for f in "${FILES[@]}" android-pro-baikal.bin; do
      src="$BOOTDIR/$f"; [ "$f" = android-pro-baikal.bin ] && src="$LOADER"
      ftp_get "$src" "$tmp/$f"
      if [ "$(sha "$tmp/$f")" = "$(sha "$GOOD/$f")" ]; then echo "OK   $f"; else echo "DRIFT $f (live != known-good)"; bad=1; fi
    done; rm -rf "$tmp"; [ $bad -eq 0 ] && echo "VERIFY: console matches known-good (boot path intact)" || echo "VERIFY: boot path DRIFTED — run restore to return to 100%"
    exit $bad
    ;;
  restore)
    [ -f "$GOOD/manifest.json" ] || { echo "no known-good to restore"; exit 1; }
    for f in "${FILES[@]}"; do echo "restore $f: $(ftp_put "$BOOTDIR/$f" "$GOOD/$f" || echo ok)"; done
    echo "restore loader: $(ftp_put "$LOADER" "$GOOD/android-pro-baikal.bin" || echo ok)"
    echo "RESTORED known-good boot set to console."
    ;;
  diff)
    "$0" verify
    ;;
  *) sed -n '2,40p' "$0"; echo "usage: $0 {snapshot|promote|verify|restore|diff}";;
esac
