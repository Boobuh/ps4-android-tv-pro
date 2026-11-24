#!/usr/bin/env python3
"""Split a unified git patch into one .patch per diff --git path."""
from __future__ import annotations

import re
import sys
from pathlib import Path


def safe_name(path: str) -> str:
    return path.replace("/", "__")


def main() -> int:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} PATCH OUT_DIR", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    outdir = Path(sys.argv[2])
    outdir.mkdir(parents=True, exist_ok=True)
    text = src.read_text()
    chunks = re.split(r"(?=^diff --git )", text, flags=re.M)
    count = 0
    for chunk in chunks:
        chunk = chunk.strip()
        if not chunk.startswith("diff --git"):
            continue
        match = re.search(r"^diff --git a/(.+?) b/", chunk, re.M)
        if not match:
            continue
        relpath = match.group(1)
        dest = outdir / f"{safe_name(relpath)}.patch"
        dest.write_text(chunk + "\n")
        count += 1
    print(f"{count} slices -> {outdir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())