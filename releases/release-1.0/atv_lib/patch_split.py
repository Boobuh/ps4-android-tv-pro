"""Split unified git patches into per-file slices."""
from __future__ import annotations

import re
from pathlib import Path


def safe_name(path: str) -> str:
    return path.replace("/", "__")


def split_unified_patch(text: str) -> dict[str, str]:
    chunks = re.split(r"(?=^diff --git )", text, flags=re.MULTILINE)
    out: dict[str, str] = {}
    for chunk in chunks:
        chunk = chunk.strip()
        if not chunk.startswith("diff --git"):
            continue
        match = re.search(r"^diff --git a/(.+?) b/", chunk, re.MULTILINE)
        if not match:
            continue
        relpath = match.group(1)
        out[relpath] = chunk + "\n"
    return out


def write_patch_slices(text: str, outdir: Path) -> int:
    outdir.mkdir(parents=True, exist_ok=True)
    slices = split_unified_patch(text)
    for relpath, body in slices.items():
        (outdir / f"{safe_name(relpath)}.patch").write_text(body)
    return len(slices)