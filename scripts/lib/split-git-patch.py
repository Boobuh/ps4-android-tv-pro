#!/usr/bin/env python3
"""Split a unified git patch into one .patch per diff --git path."""
from __future__ import annotations

import sys
from pathlib import Path

_REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(_REPO / "releases" / "release-1.0"))
from atv_lib.patch_split import write_patch_slices  # noqa: E402


def main() -> int:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} PATCH OUT_DIR", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    outdir = Path(sys.argv[2])
    count = write_patch_slices(src.read_text(), outdir)
    print(f"{count} slices -> {outdir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())