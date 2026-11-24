from __future__ import annotations

import json
import os
from pathlib import Path

import pytest

from atv_lib.kexec import (
    build_kexec_manifest,
    fw_code_from_define,
    kexec_confirmed_check,
    loader_source_fingerprint,
    parse_magic_defines,
    per_fw_cache_hit,
    render_kexec_images_h,
    try_kexec_cache,
)


def test_fw_code_from_define():
    assert fw_code_from_define("PS4_11_00") == 1100
    assert fw_code_from_define("PS4_13_52") == 1352


def test_parse_magic_defines_parses_ifdefs():
    text = "#ifdef PS4_11_00\n#elif defined PS4_13_52\n"
    names = parse_magic_defines(text)
    assert "PS4_11_00" in names
    assert "PS4_13_52" in names


def test_parse_magic_defines_duplicate_raises():
    with pytest.raises(ValueError):
        parse_magic_defines("#ifdef PS4_11_00\n#ifdef PS4_11_00\n")


def test_loader_source_fingerprint_stable(tmp_path: Path):
    src = tmp_path / "loader"
    f = src / "linux" / "magic.h"
    f.parent.mkdir(parents=True)
    f.write_text("x")
    a = loader_source_fingerprint(src)
    b = loader_source_fingerprint(src)
    assert a == b
    assert "linux/magic.h" in a


def test_try_kexec_cache_missing_header(tmp_path: Path):
    out = tmp_path / "out"
    out.mkdir()
    (out / "kexec-build.json").write_text("{}")
    assert try_kexec_cache(out, tmp_path / "loader", env={}) is False


def test_try_kexec_cache_miss_force(tmp_path: Path):
    out = tmp_path / "out"
    out.mkdir()
    assert try_kexec_cache(out, tmp_path / "loader", env={"ATV_KEXEC_FORCE": "1"}) is False


def test_try_kexec_cache_hit(tmp_path: Path):
    loader = tmp_path / "loader"
    loader.mkdir()
    (loader / "a.c").write_text("1")
    out = tmp_path / "out"
    out.mkdir()
    fp = loader_source_fingerprint(loader)
    (out / "kexec-build.json").write_text(json.dumps({"source_sha256": fp}))
    (out / "kexec-images.h").write_text("struct x{};\n")
    assert try_kexec_cache(out, loader, env={}) is True


def test_try_kexec_cache_bad_json(tmp_path: Path):
    out = tmp_path / "out"
    out.mkdir()
    (out / "kexec-build.json").write_text("{")
    (out / "kexec-images.h").write_text("x")
    assert try_kexec_cache(out, tmp_path / "loader", env={}) is False


def test_kexec_confirmed_strict():
    blob = b"x"
    with pytest.raises(AssertionError):
        kexec_confirmed_check(1352, blob, {1352: "deadbeef"}, env={"ATV_KEXEC_STRICT_CONFIRMED": "1"})


def test_kexec_confirmed_relaxed():
    kexec_confirmed_check(1352, b"x", {1352: "deadbeef"}, env={"ATV_KEXEC_RELAX_CONFIRMED": "1"})


def test_kexec_confirmed_unknown_fw_skips():
    kexec_confirmed_check(9999, b"x", {1352: "a" * 64})


def test_kexec_confirmed_match():
    blob = b"abc"
    pin = __import__("hashlib").sha256(blob).hexdigest()
    kexec_confirmed_check(1352, blob, {1352: pin})


def test_try_kexec_cache_fingerprint_mismatch(tmp_path: Path):
    loader = tmp_path / "loader"
    loader.mkdir()
    (loader / "a.c").write_text("1")
    out = tmp_path / "out"
    out.mkdir()
    (out / "kexec-build.json").write_text(json.dumps({"source_sha256": {"wrong": "x"}}))
    (out / "kexec-images.h").write_text("x")
    assert try_kexec_cache(out, loader, env={}) is False


def test_per_fw_cache_miss(tmp_path: Path):
    d = tmp_path / "fw"
    d.mkdir()
    assert per_fw_cache_hit(d, "sig", env={}) is False


def test_per_fw_cache_hit_flags(tmp_path: Path):
    d = tmp_path / "PS4_11_00"
    d.mkdir()
    (d / ".source_stamp").write_text("sig")
    (d / "kexec.bin").write_bytes(b"\x00")
    assert per_fw_cache_hit(d, "sig", env={}) is True
    assert per_fw_cache_hit(d, "sig", env={"ATV_KEXEC_FORCE_FW": "1"}) is False


def test_build_manifest_and_header():
    images = [(1100, b"\x01\x02"), (1352, b"\x03")]
    manifest = build_kexec_manifest(images, Path("/unused"), ["up"], {1352: "a" * 64})
    assert "1100" in manifest["images"]
    assert manifest["images"]["1352"]["console_confirmed"] is True
    h = render_kexec_images_h(images)
    assert "ATV_KEXEC_MAX_BYTES" in h
    assert "0x01" in h