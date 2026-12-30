#!/usr/bin/env bash
# goldhen-screenshot-pull.sh — grab the NEWEST Share screenshot off a GoldHEN PS4.
#
# GoldHEN cannot be told over FTP to capture the live framebuffer, so the capture
# itself is one physical button press: on the PS4, press SHARE (single press takes
# a screenshot; no_share_watermark.prx makes it clean). Then run this — it finds the
# most-recently-written JPEG/PNG anywhere under the Share photo tree and downloads it.
#
#   bash scripts/goldhen-screenshot-pull.sh [outfile]
#     PS4_HOST (default 10.0.1.7)  PS4_FTP_PORT (default 2121)
#     --since EPOCH   only accept a shot newer than EPOCH (default: none)
#
# Exit 0 + prints the local path on success; exit 3 if no image found.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_HOST:-10.0.1.7}"
PORT="${PS4_FTP_PORT:-2121}"

SINCE=0
OUT=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --since) SINCE="$2"; shift 2 ;;
    *) OUT="$1"; shift ;;
  esac
done
OUT="${OUT:-$ROOT/build/goldhen-shot-$(date +%Y%m%d-%H%M%S).jpg}"
mkdir -p "$(dirname "$OUT")"

export HOST PORT OUT SINCE
python3 <<'PY'
import ftplib, os, re, sys
from pathlib import Path

host, port = os.environ["HOST"], int(os.environ["PORT"])
out  = Path(os.environ["OUT"])
since = int(os.environ["SINCE"])
img  = re.compile(r"\.(png|jpe?g)$", re.I)

ftp = ftplib.FTP()
ftp.connect(host, port, timeout=25)
ftp.login()

ROOTS = ["/user/av_contents/photo/NPXS20001"]

def children(path):
    """Return (name, is_dir, size) for a directory, tolerating odd servers."""
    lines = []
    try:
        ftp.dir(path, lines.append)
    except Exception:
        return []
    out_items = []
    for ln in lines:
        p = ln.split()
        if len(p) < 9:
            continue
        name = p[-1]
        if name in (".", ".."):
            continue
        out_items.append((name, ln[0] == "d", p[4]))
    return out_items

def mdtm(path):
    try:
        r = ftp.sendcmd("MDTM " + path)          # 213 YYYYMMDDHHMMSS
        return r.split()[-1]
    except Exception:
        return "0"

# Walk every title/shard under the photo root, collect image files, pick newest by MDTM.
best = (None, "0")   # (remote_path, mdtm_string)
stack = list(ROOTS)
depth = {r: 0 for r in ROOTS}
while stack:
    cur = stack.pop()
    for name, is_dir, _ in children(cur):
        remote = f"{cur.rstrip('/')}/{name}"
        if is_dir:
            if depth[cur] < 3:
                depth[remote] = depth[cur] + 1
                stack.append(remote)
        elif img.search(name):
            ts = mdtm(remote)
            if ts > best[1]:
                best = (remote, ts)

if not best[0]:
    print("NO_IMAGE", file=sys.stderr)
    ftp.quit(); sys.exit(3)

# MDTM is UTC "YYYYMMDDHHMMSS"; compare against --since if given.
if since:
    import calendar, time
    t = best[1]
    epoch = calendar.timegm(time.strptime(t, "%Y%m%d%H%M%S")) if len(t) == 14 else 0
    if epoch < since:
        print(f"STALE newest={t} (<since)", file=sys.stderr)
        ftp.quit(); sys.exit(3)

with open(out, "wb") as f:
    ftp.retrbinary("RETR " + best[0], f.write)
ftp.quit()
print(f"{best[0]}\t{best[1]}\t{out}")
PY
echo "Saved: $OUT" >&2
