"""Initramfs repack helpers (cache + digest)."""
from __future__ import annotations

import hashlib
from pathlib import Path


def digest_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def supervisor_cache_valid(stamp: Path, cached: Path, src_hash: str) -> bool:
    if not stamp.is_file() or not cached.is_file():
        return False
    return stamp.read_text().strip() == src_hash


def pick_compiler(candidates: list[str | None]) -> str:
    for path in candidates:
        if path:
            return path
    raise RuntimeError("No C compiler (cc/gcc/clang)")