"""Boot payload kexec pin verification."""
from __future__ import annotations

import hashlib
from pathlib import Path


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def resolve_kexec_expected(
    actual: str,
    expected: str,
    *,
    relax: bool,
) -> str:
    if actual == expected:
        return expected
    if relax:
        return actual
    raise AssertionError("Do not substitute the failed native handoff loader")