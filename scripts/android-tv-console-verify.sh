#!/usr/bin/env bash
# Compare console boot kernel vs local build (FTP). Exit 1 on mismatch.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_HOST:-10.0.1.23}"
LOCAL="${ROOT}/build/android-tv-kernel/bzImage-baikal"
REMOTE="/user/app/ps4-android/boot/bzImage-baikal"
TMP="${ROOT}/tmp/ps4-console-bzImage-baikal.bin"

if [[ ! -f "$LOCAL" ]]; then
  echo "Missing $LOCAL — run kernel build first" >&2
  exit 2
fi

python3 - "$LOCAL" <<'PY'
import zlib, hashlib, sys
d = open(sys.argv[1], "rb").read()
print(f"local bytes={len(d)} crc=0x{zlib.crc32(d):08x} sha={hashlib.sha256(d).hexdigest()}")
PY

mkdir -p "${ROOT}/tmp"
if ! curl -sf --connect-timeout 5 -m 120 -o "$TMP" "ftp://${HOST}:2121${REMOTE}"; then
  echo "FTP pull failed (GoldHEN on? PS4_HOST=$HOST)" >&2
  exit 3
fi

python3 - "$TMP" "$LOCAL" <<'PY'
import zlib, hashlib, sys
local, remote = sys.argv[1], sys.argv[2]
dl = open(local, "rb").read()
dr = open(remote, "rb").read()
cl, cr = zlib.crc32(dl), zlib.crc32(dr)
print(f"console bytes={len(dr)} crc=0x{cr:08x} sha={hashlib.sha256(dr).hexdigest()}")
if cl != cr:
    print("MISMATCH: console kernel is not the PKG you built (reinstall PKG, do not FTP-only the kernel).", file=sys.stderr)
    sys.exit(1)
print("OK: console bzImage-baikal matches local build")
PY