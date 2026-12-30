#!/usr/bin/env bash
# Fail if initramfs or launcher still reference USB storage/log export (HDD-only policy).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INITRD="${1:-$ROOT/build/android-tv-assets/initramfs.cpio.xz}"
# Storage/log export phrases only — not DualShock "USB CONTROLLER" artwork or btusb.
FORBIDDEN=(
  usb-report
  AndroidTV-PS4-logs
  AndroidTV-PS4-startup-logs
  '/mnt/usb'
  'plug in a FAT'
  'plug in a USB stick'
  'exFAT USB'
  'copy logs to a USB'
)
FAIL=0

if [[ ! -f "$INITRD" ]]; then
  echo "Missing $INITRD — run a release build first"
  exit 1
fi

python3 - "$INITRD" <<'PY'
import lzma, sys
raw = lzma.decompress(open(sys.argv[1], "rb").read())
needles = [
    b"usb-report",
    b"AndroidTV-PS4-logs",
    b"AndroidTV-PS4-startup-logs",
    b"/mnt/usb",
    b"plug in a FAT",
    b"plug in a USB",
    b"exFAT USB",
    b"copy logs to a USB",
]
bad = [n.decode() for n in needles if n in raw]
if bad:
    print("FAIL: initramfs contains USB storage/log export:", ", ".join(bad))
    sys.exit(1)
if b"app/ps4-android/logs" not in raw and b"GoldHEN FTP" not in raw:
    print("WARN: initramfs missing HDD log path hints")
# Require partition-27 HDD selection language in full start script when present.
if b"androidtv-ps4-start" in raw or b"Waiting for internal PS4 disk" in raw:
    if b"partition 27" not in raw and b"/dev/" not in raw:
        print("WARN: expected internal disk / p27 hints in start script")
print("OK: initramfs is HDD-only (no USB storage/log export)")
PY

check_src() {
  local src="$1"
  [[ -f "$src" ]] || return 0
  local needle
  for needle in "${FORBIDDEN[@]}"; do
    if grep -Fq "$needle" "$src" 2>/dev/null; then
      echo "FAIL: $src mentions $needle"
      FAIL=1
    fi
  done
}

check_src "$ROOT/releases/release-1.0/runtime/usr/sbin/androidtv-ps4-start"
check_src "$ROOT/releases/release-1.0/runtime/opt/androidtv-ps4/autoboot.sh"
check_src "$ROOT/releases/release-1.0/runtime-probe/init"
[[ "$FAIL" -eq 0 ]] || exit 1
echo "OK: androidtv-ps4-start / autoboot / probe init are HDD-only"

# Orbis: new ROOT log creates must use atv_hdd_* (elevates). Allowlist:
#  - atv-hdd-io.c (the helper)
#  - boot-stage open_channels (runs under ps4_as_root, keeps logfd open)
#  - install-prebuilt install path (whole install_or_boot under ps4_as_root)
python3 - "$ROOT/releases/release-1.0/source" <<'PY'
import pathlib, re, sys
src = pathlib.Path(sys.argv[1])
# Launcher Orbis sources only — payload (GoldHEN) and Linux helpers are different contexts.
allow = {
    "atv-hdd-io.c",
    "install-prebuilt.c",
    "image-copy.c",
    "boot-payload.c",
    "display-ready.c",
    "bluetooth-sd8797.c",
}
launcher = {
    "boot-stage.c",
    "boot-install-verify.c",
    "install-prebuilt.c",
    "installer-ui.c",
    "payload-send.c",
    "ps4-orbis-reboot.c",
}
pat = re.compile(r'open\s*\([^;]{0,200}O_CREAT', re.S)
bad = []
for f in sorted(src.glob("*.c")):
    if f.name not in launcher and f.name not in {"boot-install-verify.c"}:
        continue
    if f.name in allow:
        continue
    text = f.read_text(errors="replace")
    for m in pat.finditer(text):
        snippet = m.group(0)
        if "logs/" in snippet or 'ROOT "' in snippet or "/user/app/ps4-android" in snippet:
            # boot-stage open_channels: keep logfd open under ps4_as_root
            if f.name == "boot-stage.c" and "launcher.log" in snippet:
                continue
            if f.name == "boot-stage.c" and "atv-launch" in snippet:
                continue
            # open_channels() opens launcher.log, the control/result fds AND
            # logs/attempts together under ps4_as_root (elevated) — the attempts
            # fd is the same safe pattern as the whitelisted launcher.log open.
            if f.name == "boot-stage.c" and "attempts" in snippet:
                continue
            bad.append(f"{f.name}: bare open(O_CREAT) on HDD path — use atv_hdd_write_file()")
if bad:
    print("FAIL: non-root HDD create risk:\n  " + "\n  ".join(bad))
    sys.exit(1)
print("OK: Orbis HDD creates go through atv_hdd_* / allowlisted install paths")
PY
