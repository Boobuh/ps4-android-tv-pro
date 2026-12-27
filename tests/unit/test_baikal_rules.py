"""Regression tests for rules learned on the PS4 Pro Baikal console (2026-12).

Each test encodes a failure that cost console boots; see
docs/BAIKAL-BOOT-EXPERIMENT-LOG.md and docs/BAIKAL-PRO-ANDROID-ROADMAP.md §12.
"""
from __future__ import annotations

import hashlib
import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
REL = ROOT / "releases" / "release-1.0"
BUILD_ID = REL / "source" / "build-id.h"
BUILD_LIVE = ROOT / "scripts" / "android-tv-build-live.sh"
BAIKAL = REL / "kernel" / "baikal"
RUNTIME = REL / "runtime"


def _define(name: str, text: str | None = None) -> str:
    text = BUILD_ID.read_text() if text is None else text
    m = re.search(rf'^#define {name} "([^"]*)"$', text, re.M)
    assert m, f"{name} missing from build-id.h"
    return m.group(1)


def _flag(name: str) -> int:
    m = re.search(rf"^#define {name} (\d+)$", BUILD_ID.read_text(), re.M)
    assert m, f"{name} missing from build-id.h"
    return int(m.group(1))


# --- build stamp: longer stamps grew the payload and broke boot (b283-b286) ---

STAMP_RE = re.compile(r"^1\.1-b\d{3}-[A-Za-z0-9]{6}$")


def test_build_id_is_exactly_15_chars():
    bid = _define("ATV_BUILD_ID")
    assert len(bid) == 15, f"ATV_BUILD_ID {bid!r} is {len(bid)} chars; must be 15 (b283-b286 broke boot)"
    assert STAMP_RE.match(bid), f"ATV_BUILD_ID {bid!r} must look like 1.1-bNNN-xxxxxx"


def test_app_ver_is_5_chars():
    ver = _define("ATV_APP_VER")
    assert re.fullmatch(r"\d\d\.\d\d", ver), f"ATV_APP_VER {ver!r} must be NN.NN"


def test_known_good_b281_stamp_is_the_reference_length():
    assert len("1.1-b281-quota2") == 15


def _run_guard(root: Path) -> subprocess.CompletedProcess:
    src = BUILD_LIVE.read_text()
    m = re.search(r"^atv_build_stamp_guard\(\) \{.*?^\}$", src, re.M | re.S)
    assert m, "atv_build_stamp_guard missing from android-tv-build-live.sh"
    return subprocess.run(
        ["bash", "-c", m.group(0) + "\natv_build_stamp_guard"],
        env={"ROOT": str(root), "PATH": "/usr/bin:/bin"},
        capture_output=True, text=True, timeout=20,
    )


def _fake_root(tmp_path: Path, bid: str, ver: str = "01.97") -> Path:
    src = tmp_path / "releases" / "release-1.0" / "source"
    src.mkdir(parents=True)
    (src / "build-id.h").write_text(f'#define ATV_BUILD_ID "{bid}"\n#define ATV_APP_VER "{ver}"\n')
    return tmp_path


@pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")
def test_guard_accepts_15_char_stamp(tmp_path):
    r = _run_guard(_fake_root(tmp_path, "1.1-b287-quota2"))
    assert r.returncode == 0, r.stderr
    assert "build stamp OK" in r.stdout


@pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")
@pytest.mark.parametrize("bid", [
    "1.1-b286-b281-initramfs-ab",  # 26 chars: the stamp that died pre-/init
    "1.1-b283-bt-sshd-zram",       # 21
    "1.1-b284-no-wlanbt",          # 18
    "1.1-b28-quota2",              # 14
    "1.1-b287-quota!",             # bad char
])
def test_guard_rejects_bad_stamps(tmp_path, bid):
    r = _run_guard(_fake_root(tmp_path, bid))
    assert r.returncode == 3, (bid, r.stdout, r.stderr)
    assert "must be exactly 15" in r.stderr


@pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")
def test_guard_rejects_bad_app_ver(tmp_path):
    r = _run_guard(_fake_root(tmp_path, "1.1-b287-quota2", "1.97"))
    assert r.returncode == 3
    assert "ATV_APP_VER" in r.stderr


def test_guard_runs_at_start_of_release():
    src = BUILD_LIVE.read_text()
    body = src[src.index("run_release() {"):]
    first = [ln.strip() for ln in body.splitlines()[1:4]]
    assert "atv_build_stamp_guard" in first, "guard must be the first step of run_release"


# --- loader: the wlanbt reset under MINIMAL did not boot (b283) ---

def test_wlanbt_reset_off_by_default():
    assert _flag("ATV_WLANBT_RESET") == 0


def test_wlanbt_flag_is_mirrored_into_kexec_cflags():
    src = (REL / "build-kexec.py").read_text()
    assert "'ATV_WLANBT_RESET'" in src, "flag must be in FLAG_NAMES (part of the cache key)"
    assert "-DATV_WLANBT_RESET=" in src


def test_minimal_stock_baikal_loader_matches_b281():
    # b280/b281 boot with the stock-parity Baikal cleanup.
    assert _flag("ATV_MINIMAL_BOOT") == 1
    assert _flag("ATV_MINIMAL_STOCK_BAIKAL") == 1


# --- boot command line: dropping the EDID gave no HDMI (b273) ---

def _bootargs_54() -> str:
    lines = [ln for ln in (BAIKAL / "bootargs.baikal-54.txt").read_text().splitlines()
             if ln.strip() and not ln.lstrip().startswith("#")]
    assert len(lines) == 1, "bootargs file must have exactly one non-comment line"
    return lines[0]


def test_android_pro_54_keeps_edid_firmware():
    assert "drm.edid_firmware=edid/my_edid.bin" in _bootargs_54().split()


def test_android_pro_54_vram_1024():
    assert (BAIKAL / "vram.baikal-pro-54.txt").read_text().strip() == "1024"


def test_android_pro_54_profile_contract_matches_bootargs():
    prof = json.loads((BAIKAL / "boot-profile.android-pro-54.json").read_text())
    args = _bootargs_54()
    for tok in prof.get("bootargs_must_contain", []):
        assert tok in args, f"required token missing: {tok}"
    for tok in prof.get("bootargs_must_not_contain", []):
        assert tok not in args, f"forbidden token present: {tok}"
    assert prof["vram_mb"] == 1024


# --- runtime: grep on /dev/kmsg never hits EOF and froze /init (b274) ---

def test_init_never_greps_dev_kmsg():
    init = (RUNTIME / "init").read_text()
    for ln in init.splitlines():
        code = ln.split("#", 1)[0]
        assert not re.search(r"\bgrep\b[^|]*\s/dev/kmsg\b", code), f"grep on /dev/kmsg hangs /init: {ln.strip()}"


def test_init_hdd_steps_cannot_block():
    init = (RUNTIME / "init").read_text()
    assert "export DM_DISABLE_UDEV=1" in init
    assert re.search(r"timeout \d+ cryptsetup open", init), "cryptsetup must be time-limited"
    assert re.search(r"timeout \d+ mount -t ufs", init), "UFS mount must be time-limited"


def test_runtime_manifest_pins_match_files():
    man = json.loads((RUNTIME / "manifest.json").read_text())
    bad = []
    for rel, sha in man["text_files"].items():
        f = RUNTIME / rel
        if f.is_file() and hashlib.sha256(f.read_bytes()).hexdigest() != sha:
            bad.append(rel)
    assert not bad, f"manifest.json text_files pins out of date: {bad}"


def test_start_script_and_autoboot_identical():
    a = (RUNTIME / "usr" / "sbin" / "androidtv-ps4-start").read_bytes()
    b = (RUNTIME / "opt" / "androidtv-ps4" / "autoboot.sh").read_bytes()
    assert a == b, "androidtv-ps4-start and autoboot.sh must stay identical"


def test_quota2_insmod_cannot_abort_start():
    start = (RUNTIME / "usr" / "sbin" / "androidtv-ps4-start").read_text()
    for ln in start.splitlines():
        if "insmod /run/androidtv-ps4/xt_quota2.ko" in ln:
            assert "||" in ln, "xt_quota2 insmod must be non-fatal under set -eu"
