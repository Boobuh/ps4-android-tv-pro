from __future__ import annotations

import subprocess
from pathlib import Path
from unittest.mock import patch

import pytest

from atv_lib.kernel_stamp import kernel_patch_fingerprint
from atv_lib.patch_split import safe_name, split_unified_patch, write_patch_slices
from atv_lib.payload import resolve_kexec_expected, sha256_file
from atv_lib.repack import digest_bytes, pick_compiler, supervisor_cache_valid


PATCH_SAMPLE = """diff --git a/foo.c b/foo.c
--- a/foo.c
+++ b/foo.c
@@ -1 +1 @@
-x
+y
diff --git a/bar.c b/bar.c
--- a/bar.c
+++ b/bar.c
@@ -1 +1 @@
-a
+b
"""


def test_safe_name():
    assert safe_name("drivers/ps4/foo.c") == "drivers__ps4__foo.c"


def test_split_unified_patch():
    parts = split_unified_patch(PATCH_SAMPLE)
    assert set(parts) == {"foo.c", "bar.c"}


def test_split_unified_patch_skips_malformed_chunks():
    text = "diff --git\n--- broken\n"
    assert split_unified_patch(text) == {}


def test_write_patch_slices(tmp_path: Path):
    n = write_patch_slices(PATCH_SAMPLE, tmp_path / "slices")
    assert n == 2
    assert (tmp_path / "slices" / "foo.c.patch").is_file()


def test_digest_and_supervisor_cache(tmp_path: Path):
    d = b"hello"
    assert digest_bytes(d) == digest_bytes(d)
    stamp = tmp_path / "stamp"
    cached = tmp_path / "bin"
    cached.write_bytes(b"x")
    assert supervisor_cache_valid(stamp, cached, "h") is False
    stamp.write_text("h\n")
    assert supervisor_cache_valid(stamp, cached, "h") is True


def test_pick_compiler():
    assert pick_compiler(["/usr/bin/cc"]) == "/usr/bin/cc"
    with pytest.raises(RuntimeError):
        pick_compiler([None, None])


def test_payload_resolve_kexec():
    assert resolve_kexec_expected("a", "a", relax=False) == "a"
    assert resolve_kexec_expected("b", "a", relax=True) == "b"
    with pytest.raises(AssertionError):
        resolve_kexec_expected("b", "a", relax=False)


def test_sha256_file(tmp_path: Path):
    p = tmp_path / "f"
    p.write_bytes(b"data")
    assert len(sha256_file(p)) == 64


def test_kernel_patch_fingerprint(tmp_path: Path):
    kdir = tmp_path / "kernel"
    (kdir / "baikal").mkdir(parents=True)
    (kdir / "baikal" / "x.patch").write_text("diff\n")
    deps = tmp_path / "deps"
    deps.mkdir()
    # no git: uses no-head
    fp1 = kernel_patch_fingerprint(kdir, deps)
    fp2 = kernel_patch_fingerprint(kdir, deps)
    assert fp1 == fp2


def test_kernel_patch_fingerprint_git_timeout(tmp_path: Path):
    kdir = tmp_path / "kernel"
    (kdir / "baikal").mkdir(parents=True)
    deps = tmp_path / "deps"
    deps.mkdir()
    (deps / ".git").mkdir()
    with patch(
        "atv_lib.kernel_stamp.subprocess.run",
        side_effect=subprocess.TimeoutExpired(cmd=["git"], timeout=3),
    ):
        assert kernel_patch_fingerprint(kdir, deps) == kernel_patch_fingerprint(
            kdir, tmp_path / "no-git"
        )


def test_kernel_patch_fingerprint_git_head(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    kdir = tmp_path / "kernel"
    (kdir / "baikal").mkdir(parents=True)
    (kdir / "baikal" / "x.patch").write_text("diff\n")
    deps = tmp_path / "deps"
    deps.mkdir()
    monkeypatch.setenv("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
    subprocess.run(["git", "init", "-q"], cwd=deps, check=True)
    subprocess.run(["git", "commit", "--allow-empty", "-m", "t", "-q"], cwd=deps, check=True)
    fp = kernel_patch_fingerprint(kdir, deps)
    assert len(fp) == 64
    assert fp != kernel_patch_fingerprint(kdir, tmp_path / "no-git")