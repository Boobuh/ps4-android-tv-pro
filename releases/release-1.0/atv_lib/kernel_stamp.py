"""Kernel patch stamp fingerprint (mirrors scripts/lib/atv-kernel-crashniels-tree.sh)."""
from __future__ import annotations

import hashlib
import subprocess
from pathlib import Path


def _deps_git_head(deps_git: Path) -> str:
    """Best-effort HEAD; never block on a broken or recursive git wrapper."""
    if not deps_git.is_dir():
        return "no-head"
    git_marker = deps_git / ".git"
    if not git_marker.exists():
        return "no-head"
    try:
        head = subprocess.run(
            ["git", "-C", str(deps_git), "rev-parse", "HEAD"],
            capture_output=True,
            text=True,
            check=False,
            timeout=3,
        )
    except (subprocess.TimeoutExpired, OSError):
        return "no-head"
    return head.stdout.strip() if head.returncode == 0 else "no-head"


def kernel_patch_fingerprint(
    kernel_rel: Path,
    deps_git: Path,
    *,
    policy: str = "crashniels-slices-v6",
) -> str:
    head_line = _deps_git_head(deps_git)
    h = hashlib.sha256()
    h.update(f"policy={policy}\n".encode())
    h.update((head_line + "\n").encode())
    if kernel_rel.is_dir():
        files = sorted(
            p
            for p in kernel_rel.rglob("*")
            if p.is_file()
            and (
                p.suffix in {".patch", ".fragment", ".c", ".h"}
                or p.name == "config"
            )
        )
        for p in files:
            rel = p.relative_to(kernel_rel)
            line = hashlib.sha256(p.read_bytes()).hexdigest()
            h.update(f"{rel}:{line}\n".encode())
    return h.hexdigest()