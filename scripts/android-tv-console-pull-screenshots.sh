#!/usr/bin/env bash
# Pull Share / capture media reachable via GoldHEN FTP (not encrypted Capture Gallery).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_HOST:-10.0.1.23}"
PORT="${PS4_FTP_PORT:-2121}"
OUT="${1:-$ROOT/tmp/ps4-screenshots-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT"

export HOST OUT PORT
python3 <<'PY'
import ftplib, os, re
from pathlib import Path

host, port = os.environ["HOST"], int(os.environ["PORT"])
out = Path(os.environ["OUT"])
img = re.compile(r"\.(png|jpe?g)$", re.I)
vid = re.compile(r"\.(mp4|webm|m4v)$", re.I)
manifest = []

def list_dir(ftp, path):
    lines = []
    try:
        ftp.dir(path, lines.append)
    except Exception as e:
        manifest.append(("ERR", 0, path, str(e)))
        return []
    out_items = []
    for line in lines:
        parts = line.split()
        if len(parts) < 9 or not line.startswith("-"):
            continue
        try:
            size = int(parts[4])
        except (ValueError, IndexError):
            size = 0
        out_items.append((parts[-1], size))
    return out_items

def walk(ftp, path, depth=0, max_depth=3):
    for name, size in list_dir(ftp, path):
        remote = f"{path.rstrip('/')}/{name}"
        if img.search(name) or vid.search(name):
            manifest.append(("FOUND", size, remote, ""))
            continue
        if depth < max_depth:
            sub = list_dir(ftp, remote)
            if sub:
                walk(ftp, remote, depth + 1, max_depth)

ftp = ftplib.FTP()
ftp.connect(host, port, timeout=20)
ftp.login()
gallery = "/user/av_contents/photo/NPXS20001/ATVX13001"
walk(ftp, gallery, 0, 2)
for root in (
    "/user/av_contents/content_tmp/ATVX13001",
    "/user/appmeta/ATVX13001",
):
    walk(ftp, root, 0, 2)

for remote, size in sorted({r[2]: r[1] for r in manifest if r[0] == "FOUND"}.items(), key=lambda x: -x[1]):
    local = out / remote.strip("/").replace("/", "__")
    try:
        with open(local, "wb") as f:
            ftp.retrbinary("RETR " + remote, f.write)
        manifest.append(("OK", local.stat().st_size, remote, str(local)))
    except Exception as e:
        manifest.append(("FAIL", 0, remote, str(e)))

with (out / "_manifest.txt").open("w") as f:
    f.write("status\tsize\tremote\tlocal_or_note\n")
    for row in manifest:
        f.write("\t".join(str(x) for x in row) + "\n")
ftp.quit()
print(out)
PY

echo "Saved under $OUT"
echo "Note: Android TV Share shots are plain JPEGs under user/av_contents/photo/NPXS20001/ATVX13001/<shard>/YYYYMMDD_HHMMSS_*.jpg (Gallery title ≠ filename)."
echo "Workaround: USB stick (Capture Gallery → Copy to USB) or PS4Xplorer."