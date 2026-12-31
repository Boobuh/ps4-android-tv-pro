"""Regression tests for rules learned on the PS4 Pro Baikal console (2026-12).

Each test encodes a failure that cost console boots; see
docs/BAIKAL-BOOT-EXPERIMENT-LOG.md and docs/BAIKAL-PRO-ANDROID-ROADMAP.md §12.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest
from atv_lib.kexec import loader_cflags_from_build_id

ROOT = Path(__file__).resolve().parents[2]
REL = ROOT / "releases" / "release-1.0"
BUILD_ID = REL / "source" / "build-id.h"
BUILD_LIVE = ROOT / "scripts" / "android-tv-build-live.sh"
BAIKAL = REL / "kernel" / "baikal"
RUNTIME = REL / "runtime"
LIMITS_ENV = ROOT / "scripts" / "atv-boot-limits.env"


def _limits() -> dict[str, str]:
    """The single source of truth for proven boot limits."""
    out = {}
    for line in LIMITS_ENV.read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            k, v = line.split("=", 1)
            out[k] = v.strip("'\"")
    return out


LIMITS = _limits()
MAX_INITRD = int(LIMITS["ATV_LIMIT_INITRD_BYTES"])
MAX_PAYLOAD = int(LIMITS["ATV_LIMIT_PAYLOAD_BYTES"])


def _define(name: str, text: str | None = None) -> str:
    text = BUILD_ID.read_text() if text is None else text
    m = re.search(rf'^#define {name} "([^"]*)"$', text, re.MULTILINE)
    assert m, f"{name} missing from build-id.h"
    return m.group(1)


def _flag(name: str) -> int:
    # tolerant of a trailing comment (loader switches carry /* loader-cflag */)
    m = re.search(rf"^#define {name} (\d+)\b", BUILD_ID.read_text(), re.MULTILINE)
    assert m, f"{name} missing from build-id.h"
    return int(m.group(1))


def _loader_cflags() -> dict[str, str]:
    """The one loader-switch list: build-kexec.py reads this same parser."""
    return loader_cflags_from_build_id(BUILD_ID.read_text())


# --- build stamp: longer stamps grew the payload and broke boot (b283-b286) ---

STAMP_RE = re.compile(LIMITS["ATV_STAMP_REGEX"])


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
    m = re.search(r"^atv_build_stamp_guard\(\) \{.*?^\}$", src, re.MULTILINE | re.DOTALL)
    assert m, "atv_build_stamp_guard missing from android-tv-build-live.sh"
    return subprocess.run(
        ["bash", "-c", LIMITS_ENV.read_text() + m.group(0) + "\natv_build_stamp_guard"],
        env={"ROOT": str(root), "PATH": "/usr/bin:/bin"},
        capture_output=True, text=True, timeout=20, check=False)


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

def test_wlanbt_reset_stays_off():
    # b297 (wlanbt reset alone) died pre-/init twice, but b298 died the same way with
    # unchanged boot files, so it is unproven, not disproven. Committed builds keep
    # loader flags off; a boot experiment (ATV_BOOT_EXPERIMENT=1) flips them in the
    # working tree only, and the tests change after it boots.
    assert _flag("ATV_WLANBT_RESET") == 0


def test_stock_baikal_msi_step_is_plumbed_and_on():
    # linux-pro's linux-1024mb.elf (kexec_1100): IOMMU off, then disableMSI on
    # Baikal funcs 0-7, then VRAM + GPU reset; hook calls wlanbt(2). b320 turned
    # this ON: MSI-off stops SATA/xHCI DMA corrupting the gathered kernel between
    # gather and jump on a dirty console (project_b320_stock_loader_dirty_kexec_
    # early_hang). It is a loader switch in build-id.h, auto-plumbed to -D.
    assert _loader_cflags().get("ATV_STOCK_BAIKAL_MSI") == "1"
    c = (REL / "loader-source" / "linux" / "ps4-kexec-common" / "linux_boot.c").read_text()
    stock = c[c.index("#if defined(ATV_MINIMAL_STOCK_BAIKAL) && ATV_MINIMAL_STOCK_BAIKAL"):]
    stock = stock[:stock.index("#elif")]
    assert stock.index("0xfc000018") < stock.index("ATV_STOCK_BAIKAL_MSI") < stock.index("baikal_gpu_vram_reset()")
    assert "for (u64 msi = 0xf80a00e0; msi <= 0xf80a70e0; msi += 0x1000)" in stock  # funcs 0-7
    assert "uart_write_str" not in stock[stock.index("ATV_STOCK_BAIKAL_MSI"):]  # payload size ceiling


def test_feature_builds_cannot_change_boot_files():
    s = (ROOT / "scripts" / "atv-build-k1.sh").read_text()
    for f in ("bzImage-baikal", "bootargs.txt", "vram.txt", "linux.elf", "kexec/PS4_11_00/kexec.bin"):
        assert f in s
    assert 'ATV_BOOT_EXPERIMENT:-0}" != 1' in s and "exit 3" in s
    assert s.index("boot files unchanged") < s.index("build/pkg-archive")  # checked before the PKG is kept


def test_wlanbt_flag_is_mirrored_into_kexec_cflags():
    # The flag is a loader switch in build-id.h; build-kexec.py auto-plumbs every
    # marked switch to -DNAME=VALUE via the shared parser and folds the same dict
    # into the rebuild cache key, so a build-id.h flip can never ship a stale
    # loader. One source of truth; no re-typed name list to drift.
    assert "ATV_WLANBT_RESET" in _loader_cflags()
    src = (REL / "build-kexec.py").read_text()
    assert "loader_cflags_from_build_id" in src
    assert "-D{n}={v}" in src


def test_loader_flags_single_source_of_truth():
    """Every loader switch is declared once, in build-id.h, tagged loader-cflag;
    build-kexec.py derives the -D list from that marker via the shared parser, so
    there is no second list to drift out of sync."""
    flags = _loader_cflags()
    assert all(v in ("0", "1") for v in flags.values()), flags
    # the switches the loader needs must all be marked (a dropped marker fails here)
    required = {
        "ATV_RESERVE_IMAGE_ONLY", "ATV_STOCK_BAIKAL_MSI", "ATV_WLANBT_RESET",
        "ATV_LAND_WITHOUT_RESERVE", "ATV_MINIMAL_STOCK_BAIKAL", "ATV_SKIP_GPU_FW",
    }
    assert required <= set(flags), f"missing loader-cflag markers: {required - set(flags)}"
    # launcher-only defines must NOT be mis-tagged as loader switches
    for not_a_flag in ("ATV_MINIMAL_BOOT", "ATV_B155_PROFILE_LADDER", "ATV_BUILD_ID"):
        assert not_a_flag not in flags
    # build-kexec.py plumbs via the one shared parser, with no hand-kept tuple
    src = (REL / "build-kexec.py").read_text()
    assert "loader_cflags_from_build_id" in src
    assert "FLAG_NAMES" not in src, "the duplicate flag-name tuple must stay gone"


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


# --- universal: nothing console-, network- or user-specific may ship in the PKG ---

SHIPPED = [RUNTIME, REL / "runtime-probe", REL / "source",
           REL / "loader-source" / "linux" / "ps4-kexec-common", BAIKAL]
PRIVATE_PATTERNS = {
    "LAN IP": re.compile(r"\b(10\.0\.1\.\d+|192\.168\.\d+\.\d+)\b"),
    "MAC address": re.compile(r"\b([0-9a-f]{2}:){5}[0-9a-f]{2}\b", re.IGNORECASE),
    "home path": re.compile(r"/Users/[A-Za-z]+/"),
    "SSH public key": re.compile(r"ssh-(ed25519|rsa) AAAA"),
    "private key": re.compile(r"BEGIN [A-Z ]*PRIVATE KEY"),
}


def _shipped_text_files():
    for base in SHIPPED:
        for p in base.rglob("*"):
            if p.is_file() and p.suffix in {"", ".sh", ".rc", ".c", ".h", ".txt", ".json", ".prop", ".py", ".S", ".ld"}:
                try:
                    yield p, p.read_text(errors="strict")
                except (UnicodeDecodeError, OSError):
                    continue


def test_shipped_files_have_no_private_or_console_specific_values():
    hits = []
    for p, text in _shipped_text_files():
        for name, rx in PRIVATE_PATTERNS.items():
            for m in rx.finditer(text):
                hits.append(f"{p.relative_to(ROOT)}: {name}: {m.group(0)}")
    assert not hits, "console/user-specific values in shipped files:\n" + "\n".join(hits[:20])


def test_pro_raster_config_is_detected_not_assumed():
    start = (RUNTIME / "usr" / "sbin" / "androidtv-ps4-start").read_text()
    assert 'if [ "$gpu" = 0x9924 ]' in start, "Pro-only config must be gated on Gladius GPU id"


# --- user data: reinstalling/updating the PKG must never touch data.img ---

def test_data_image_created_only_when_data_ready_missing():
    start = (RUNTIME / "usr" / "sbin" / "androidtv-ps4-start").read_text()
    i = start.index('if [ ! -f "$installation/data-ready" ]; then')
    block = start[i:start.index("\nfi\n", i)]
    assert '[ ! -e "$installation/data.img" ] || {' in block, "must refuse if data.img already exists"
    assert "exit 1" in block
    assert "mke2fs" in block and "data.img.part" in block, "mke2fs only on the .part file, inside the guarded block"
    assert start.count("mke2fs") == 1, "no second mke2fs path"


def test_data_image_size_mismatch_stops_and_preserves():
    start = (RUNTIME / "usr" / "sbin" / "androidtv-ps4-start").read_text()
    assert "Data image size does not match selected edition; data preserved" in start


def test_nothing_shipped_deletes_data_img():
    for p, text in _shipped_text_files():
        for ln in text.splitlines():
            code = ln.split("#", 1)[0]
            assert not re.search(r"\b(rm|unlink)\b[^;\n]*data\.img\b(?!\.part)", code), f"{p}: {ln.strip()}"


def test_installer_root_is_separate_from_orbis_app_dir():
    src = (REL / "source" / "install-prebuilt.c").read_text()
    assert '#define ROOT "/user/app/ps4-android"' in src
    assert "IV0000" not in re.search(r'#define ROOT "[^"]*"', src).group(0)


def test_edition_stays_32_gib():
    rel = json.loads((ROOT / "build" / "android-tv-dist" / "release.json").read_text()) \
        if (ROOT / "build" / "android-tv-dist" / "release.json").is_file() else None
    if rel is None:
        pytest.skip("no release.json built yet")
    assert rel.get("edition_gib") == 32, "changing the edition size stops boot on existing installs"


# --- size ceilings: b288/b290 (initramfs) and b283-b286 (payload) died past these ---

def _size_guard_src() -> str:
    src = BUILD_LIVE.read_text()
    m = re.search(r"^atv_size_ceiling_guard\(\) \{.*?^\}$", src, re.MULTILINE | re.DOTALL)
    assert m, "atv_size_ceiling_guard missing"
    return m.group(0)


def _run_size_guard(tmp_path: Path, phase: str, initrd_bytes: int = 0, payload: int | None = None,
                    allow: bool = False) -> subprocess.CompletedProcess:
    (tmp_path / "build" / "android-tv-assets").mkdir(parents=True, exist_ok=True)
    (tmp_path / "tmp").mkdir(exist_ok=True)
    (tmp_path / "build" / "android-tv-assets" / "initramfs.cpio.xz").write_bytes(b"\0" * initrd_bytes)
    if payload is not None:
        (tmp_path / "tmp" / "android-tv-release-build.log").write_text(
            f"Bundled GoldHEN payload: {payload} bytes; deadbeef\n")
    pkg = tmp_path / "fake.pkg"
    pkg.write_text("x")
    script = LIMITS_ENV.read_text() + _size_guard_src() + f"\natv_size_ceiling_guard {phase}"
    env = {"ROOT": str(tmp_path), "PKG": str(pkg), "PATH": "/usr/bin:/bin"}
    if allow:
        env["ATV_ALLOW_SIZE_GROWTH"] = "1"
    return subprocess.run(["bash", "-c", script], env=env, capture_output=True, text=True, timeout=30, check=False)


@pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")
@pytest.mark.parametrize("n,ok", [(10204784, True), (MAX_INITRD, True), (MAX_INITRD + 1, False), (10205144, False), (10209584, False)])
def test_initramfs_ceiling(tmp_path, n, ok):
    r = _run_size_guard(tmp_path, "pre", initrd_bytes=n)
    assert (r.returncode == 0) == ok, (n, r.stdout, r.stderr)


@pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")
@pytest.mark.parametrize("pl,ok", [(MAX_PAYLOAD, True), (1024000, True), (MAX_PAYLOAD + 1, False), (1024273, False)])
def test_payload_ceiling_and_pkg_removed(tmp_path, pl, ok):
    r = _run_size_guard(tmp_path, "post", payload=pl)
    assert (r.returncode == 0) == ok, (pl, r.stdout, r.stderr)
    assert (tmp_path / "fake.pkg").exists() == ok, "over-ceiling PKG must be deleted"


@pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")
def test_size_ceiling_override_is_explicit(tmp_path):
    r = _run_size_guard(tmp_path, "pre", initrd_bytes=10209584, allow=True)
    assert r.returncode == 0 and "OVERRIDDEN" in r.stdout


def test_size_guards_wired_into_release():
    src = BUILD_LIVE.read_text()
    body = src[src.index("run_release() {"):]
    assert "atv_size_ceiling_guard pre" in body.split("\n", 4)[2] or "atv_size_ceiling_guard pre" in "".join(body.splitlines()[:4])
    assert "atv_size_ceiling_guard post" in body


# --- b292 batch: identity, zram, countdown ---

START = RUNTIME / "usr" / "sbin" / "androidtv-ps4-start"



def test_shipped_props_keep_fingerprint_for_play():
    p = (RUNTIME / "opt" / "androidtv-ps4" / "system-build.prop").read_text()
    assert re.search(r"^ro\.build\.fingerprint=google/mustang/", p, re.MULTILINE)




def test_handoff_countdown_stays_12_8():
    """b292 (5/2 s) died after the jump before /init; 12/8 s is the proven wait."""
    s = (REL / "source" / "boot-stage.c").read_text()
    assert "#define ATV_HANDOFF_COUNTDOWN_DEFAULT 12\n#define ATV_HANDOFF_COUNTDOWN_FAST 8" in s


# --- one source of truth ---

def test_proven_limits_match_boot_evidence():
    assert MAX_INITRD == 10204968 and MAX_PAYLOAD == 1024241, "change only after a boot test"


@pytest.mark.parametrize("script", ["android-tv-build-live.sh", "atv-diff-vs-known-good.sh"])
def test_scripts_read_limits_from_env_file(script):
    src = (ROOT / "scripts" / script).read_text()
    assert 'scripts/atv-boot-limits.env"' in src
    code = "\n".join(ln for ln in src.splitlines() if not ln.lstrip().startswith("#"))
    for literal in ("10204968", "1024241", "A-Za-z0-9]{6}"):
        assert literal not in code, f"{script} hard-codes {literal}; use atv-boot-limits.env"


def test_default_k1_kernel_is_the_known_good_one():
    src = BUILD_LIVE.read_text()
    assert 'KERNEL_ART="${ATV_KERNEL_ART:-$ROOT/$ATV_KNOWN_GOOD_KERNEL}"' in src


def test_autoboot_is_derived_from_start_script_at_repack():
    src = (REL / "repack-runtime.py").read_text()
    assert "entries[auto_name] = (entries[auto_name][0], entries[start_name][1])" in src



# --- b294: launcher screen + kernel-matched module paths ---


def test_booting_notification_comes_from_launcher_not_payload():
    stage = (REL / "source" / "boot-stage.c").read_text()
    assert '"PS4 Android TV Booting"' in stage
    assert "PS4 Android TV Booting" not in (REL / "source" / "boot-payload.c").read_text(), \
        "payload text changes the size-limited payload"


def test_boot_screen_reads_no_artwork():
    ui = (REL / "source" / "installer-ui.c").read_text()
    boot = ui[ui.index(" if(boot_mode){"):ui.index("  goto flip;")]
    assert "atv_read_slide" not in boot and "open(" not in boot
    assert "rectangle(0,0,WIDTH,HEIGHT" not in boot, "boot status must stay on the last slide"


def test_single_build_procedure_uses_known_good_kernel():
    s = (ROOT / "scripts" / "atv-build-k1.sh").read_text()
    assert 'ATV_KERNEL_ART="$ROOT/$ATV_KNOWN_GOOD_KERNEL"' in s and "ATV_BOOT_PROFILE=android-pro-54" in s
    assert "atv-diff-vs-known-good.sh" in s and "atv-hdd-overlay.py" in s
    assert "repack" not in s.split("set -euo pipefail", 1)[1], "the frozen line never repacks the initramfs"


# --- b295: frozen initramfs, PS4 additions on the HDD ---

OVERLAY = REL / "hdd-overlay" / "system"


def test_frozen_initramfs_pin_is_the_booting_b294_image():
    assert LIMITS["ATV_FROZEN_INITRD_SHA256"].startswith("4d51e2c4195b")  # b294, boots
    assert int(LIMITS["ATV_FROZEN_INITRD_BYTES"]) <= MAX_INITRD


def test_runtime_source_matches_frozen_initramfs_manifest():
    m = json.loads((RUNTIME / "manifest.json").read_text())
    assert m["initramfs_sha256"] == LIMITS["ATV_FROZEN_INITRD_SHA256"]
    assert m["initramfs_bytes"] == int(LIMITS["ATV_FROZEN_INITRD_BYTES"])


def test_build_refuses_any_other_initramfs():
    s = (ROOT / "scripts" / "atv-build-k1.sh").read_text()
    assert '"$ATV_FROZEN_INITRD_SHA256"' in s and "exit 3" in s




def test_overlay_names_never_collide_with_start_script_copies():
    start = (RUNTIME / "usr" / "sbin" / "androidtv-ps4-start").read_text()
    for p in OVERLAY.rglob("*"):
        if p.is_file():
            assert p.name not in start, f"start script overwrites {p.name} after unpacking the archive"


def test_installer_updates_translation_archive_in_minimal_mode():
    src = (REL / "source" / "install-prebuilt.c").read_text()
    minimal = src[src.index('notice("MINIMAL boot:'):src.index("#else", src.index('notice("MINIMAL boot:'))]
    assert "install_translation()" in minimal
    fn = src[src.index("static int install_translation(void){"):]
    fn = fn[:fn.index("\n}\n")]
    assert "errno=EIO" not in fn, "a new package must be able to replace the archive"


# --- frozen b294 start script: identity + zram (proven on the console) ---

def test_identity_is_detected_and_keeps_play_fingerprint():
    s = START.read_text()
    assert 'case "$gpu" in 0x9924) model=\'PS4 Pro\';; *) model=\'PS4\';; esac' in s
    assert "baikal) model=\"$model Baikal\"" in s
    i = s.index("Device identity")
    assert "fingerprint" not in s[s.index("sed -i -E", i - 900):i], "never rewrite ro.build.fingerprint"
    assert s.index('cp "$assets/system-build.prop"') < i


def test_zram_swap_cannot_abort_start():
    s = START.read_text()
    assert "zram swap unavailable; continuing without swap" in s
    assert "if echo 1073741824 > /sys/block/zram0/disksize && mkswap" in s


def test_device_name_follows_model_and_keeps_custom_names():
    s = (RUNTIME / "opt" / "androidtv-ps4" / "device-name.sh").read_text()
    assert "model=$(getprop ro.product.model)" in s and "''|null|'PlayStation 4'|Pixel*)" in s


def test_modules_load_from_running_kernel():
    assert "6.15.4-androidtv" not in START.read_text()


def test_empty_overlay_ships_base_archive_unchanged():
    assert "unchanged base archive" in (ROOT / "scripts" / "atv-hdd-overlay.py").read_text()


# --- Guardrails (2026-12-27): b296 try 1 died pre-/init after a soft reboot from a
# session with live hardware experiments; the same bytes booted after power-off. ---
REBOOT = ROOT / "scripts" / "ps4-android-reboot.sh"
SCAN = ROOT / "scripts" / "atv-secret-scan.sh"
OVERLAY_SYS = REL / "hdd-overlay" / "system"


def test_reboot_guard_checks():
    s = REBOOT.read_text()
    for needle in ('for m in cec ps4_cec', 'stuck in D state', 'Resetting per request',
                   'getprop init.svc.atv-bt-power)" = stopped ] && b=1', '[ "$n" -gt "$b" ]',
                   '/dev/atv-dirty', 'umount /data/local/tmp/ps4u', 'exit 3', 'full power-off'):
        assert needle in s, needle
    # The refusal must come before the reboot command.
    assert s.index('REFUSED') < s.rindex("reboot'")


def test_experiment_tools_mark_session_dirty():
    for tool in ("atv-icc-cq-peek", "atv-cec-remote", "atv-wlanbt-power"):
        s = (REL / "tools" / tool / f"{tool}.c").read_text()
        assert '"/dev/atv-dirty"' in s and "mark_dirty(" in s.split("int main", 1)[1], tool


def test_dirty_marker_is_on_tmpfs_not_data():
    # /data survives power-off (it would block every later reboot); /dev is tmpfs.
    for p in (REBOOT, *(REL / "tools").rglob("*.c")):
        assert "/data/local/tmp/atv-dirty" not in p.read_text(), p


def test_only_the_reboot_script_reboots_android():
    for p in (ROOT / "scripts").glob("*.sh"):
        if p == REBOOT:
            continue
        s = p.read_text()
        assert "svc power reboot" not in s and not re.search(r"adb[^\n]*shell[^\n]*['\" ;]reboot['\";]", s), p


def test_secret_scan_text_mode_and_positive_control():
    s = SCAN.read_text()
    assert "LC_ALL=C command grep -a" in s
    assert "positive control" in s.lower() and "exit 2" in s


def test_secret_scan_catches_planted_hit(tmp_path):
    f = tmp_path / "blob.bin"
    f.write_bytes(b"\x00\x01binary ghp_" + b"A" * 24 + b"\x00")
    r = subprocess.run(["bash", str(SCAN), str(f)], capture_output=True, text=True, check=False)
    assert r.returncode == 1, r.stdout + r.stderr


def test_secret_scan_flags_home_paths_but_not_android_user_dirs(tmp_path):
    def scan(text):
        f = tmp_path / "t.txt"
        f.write_text(text)
        return subprocess.run(["bash", str(SCAN), str(f)], capture_output=True, text=True, check=False).returncode
    h = "/" + "Users/someone"  # built here, so this file holds no home path itself
    for home in (h + "/x", "cd " + h, f'p="{h}"', "=" + h):
        assert scan(home) == 1, home
    assert scan("cp /data/system/users/0/package-restrictions.xml /data/misc/atv/\n") == 0


def test_overlay_ships_no_experimental_drivers():
    # CEC receive is unproven and the linux-pro ps4-cec soft-NACK path deadlocks:
    # nothing CEC/ICC-experimental may load at boot.
    names = [p.name for p in OVERLAY_SYS.rglob("*") if p.is_file()]
    assert not any(re.search(r"cec|icc-cq", n) for n in names), names


def test_wifi_handoff_reloads_module_for_current_wiphy():
    s = (OVERLAY_SYS / "bin" / "atv-wifi-handoff.sh").read_text()
    assert s.index("rmmod atv_wifi_netns") < s.index("insmod /system/lib/modules/atv/atv_wifi_netns.ko")
    assert "exit 0" in s and "set -e" not in s  # never fatal for Android boot


def test_build_k1_keeps_every_pkg():
    s = (ROOT / "scripts" / "atv-build-k1.sh").read_text()
    assert "build/pkg-archive" in s


def test_personal_scan_patterns_stay_local():
    # Name/email patterns must never be committed to the public repo.
    r = subprocess.run(["git", "check-ignore", "-q", "tools/secret-scan.private"], cwd=ROOT, check=False)
    assert r.returncode == 0
    assert "tools/secret-scan.private" in SCAN.read_text()


def test_overlay_shell_loggers_never_shadow_log():
    # A shell function named `log` that calls Android's `log` binary recurses forever.
    for sh in (OVERLAY_SYS / "bin").glob("*.sh"):
        assert not re.search(r"^\s*log\s*\(\)", sh.read_text(), re.MULTILINE), sh.name


def test_wifi_handoff_loads_stainfo_and_logs_to_logcat():
    s = (OVERLAY_SYS / "bin" / "atv-wifi-handoff.sh").read_text()
    assert "insmod /system/lib/modules/atv/atv_wifi_stainfo.ko" in s
    assert "rmmod atv_wifi_stainfo" not in s  # permanent module
    assert 'sh /system/bin/atv-log atv-wifi' in s and ">>>" not in s  # the one logger


def test_stainfo_module_only_adds_missing_tx_failed_and_never_unloads():
    c = (REL / "kernel" / "modules" / "atv_wifi_stainfo.c").read_text()
    assert "module_exit(" not in c  # wrappers may run at any time
    assert "if (s->filled & BIT_ULL(NL80211_STA_INFO_TX_FAILED))\n\t\treturn;" in c
    assert "register_netdevice_notifier" in c  # covers new wiphys after a card reset
    assert "atv_wifi_stainfo.c" in (ROOT / "scripts" / "atv-runtime-modules-build.sh").read_text()


STAGING_SYS = REL / "hdd-overlay-staging" / "system"
# Android's shell is mksh: a special builtin's error ("shift" with no arguments
# left) ends the whole script, as in dash; the Mac's /bin/sh only returns an
# error. Overlay shell scripts are tested under dash so that such a bug fails
# here and not on the console (b306/b307's relay died that way).
ANDROID_SH = shutil.which("dash") or "/bin/dash"


def _run_atv_log(tmp_path, args, stdin=""):
    fake = tmp_path / "bin"
    fake.mkdir(exist_ok=True)
    (fake / "log").write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$LOGCAT"\n')
    (fake / "log").chmod(0o755)
    env = {"PATH": f"{fake}:/usr/bin:/bin", "LOGCAT": str(tmp_path / "logcat.txt"),
           "ATV_LOG_KMSG": str(tmp_path / "kmsg.txt"),  # never the host's kernel log
           "ATV_LOG_DIR": str(tmp_path / "sot"), "ATV_LOG_RUN": str(tmp_path / "run"),
           "ATV_LOG_TTY": "/dev/null"}
    r = subprocess.run([ANDROID_SH, str(OVERLAY_SYS / "bin" / "atv-log"), *args],
                       input=stdin, capture_output=True, text=True, env=env, check=False)
    lc = (tmp_path / "logcat.txt").read_text() if (tmp_path / "logcat.txt").exists() else ""
    return r, lc


def test_overlay_shell_tests_run_under_an_android_like_shell():
    # The guard itself: dash must be there and must end a script at a bare "shift".
    r = subprocess.run([ANDROID_SH, "-c", "shift; echo survived"], capture_output=True, text=True, check=False)
    assert "survived" not in r.stdout, "the test shell must behave like mksh (no dash found?)"


def test_atv_log_never_shifts_past_its_last_argument():
    s = (OVERLAY_SYS / "bin" / "atv-log").read_text()
    code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
    assert "shift 2" not in code and "shift 2>/dev/null" not in code
    assert "-k) relay=${2:-0}; shift; [ $# -gt 0 ] && shift ;;" in code
    assert "tag=${1:-atv}; [ $# -gt 0 ] && shift" in code


def test_atv_log_unified_format_to_stdout_and_logcat(tmp_path):
    r, lc = _run_atv_log(tmp_path, ["atv-bt", "hci0", "ready"])
    assert r.returncode == 0
    assert re.fullmatch(r"\[\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\] >>> atv-bt: hci0 ready\n", r.stdout)
    assert lc.startswith("-p i -t atv-bt [") and lc.rstrip().endswith(">>> atv-bt: hci0 ready")


def test_atv_log_stdin_mode_logs_every_line(tmp_path):
    r, lc = _run_atv_log(tmp_path, ["-s", "atv-boot"], stdin="one\ntwo words\n")
    lines = r.stdout.splitlines()
    assert len(lines) == 2 and lines[1].endswith(">>> atv-boot: two words")
    assert lc.count("-t atv-boot") == 2


def test_atv_log_lines_reach_the_kernel_log_copies_of_dmesg_do_not(tmp_path):
    # b301: overlay lines were lost after a failed boot. stdio_to_kmsg is /dev/null
    # on this user build and running.log keeps only Wi-Fi/network lines; kernel.log
    # (the ring buffer) is what the frozen start script always saves.
    _run_atv_log(tmp_path, ["atv-bt", "hci0", "ready"])
    _run_atv_log(tmp_path, ["-e", "atv-bt", "broken"])
    _run_atv_log(tmp_path, ["-w", "-s", "atv-bt-power"], stdin="mknod: Permission denied\n")
    k = (tmp_path / "kmsg.txt").read_text().splitlines()
    assert re.fullmatch(r"<6>\[\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\] >>> atv-bt: hci0 ready", k[0])
    assert k[1].startswith("<3>[") and k[1].endswith(">>> atv-bt: broken")
    assert k[2].startswith("<4>[") and k[2].endswith(">>> atv-bt-power: mknod: Permission denied")
    (tmp_path / "kmsg.txt").unlink()
    _run_atv_log(tmp_path, ["-c", "-s", "atv-boot"], stdin="mwifiex: copied dmesg line\n")
    assert not (tmp_path / "kmsg.txt").exists()  # dmesg text never goes back into dmesg


def test_atv_log_writes_one_source_of_truth_file_per_boot(tmp_path):
    _run_atv_log(tmp_path, ["atv-boot", "first boot line"])
    _run_atv_log(tmp_path, ["atv-boot", "second line"])
    sot = tmp_path / "sot"
    assert [l.split(">>> ")[1] for l in (sot / "boot.log").read_text().splitlines()] == \
        ["atv-boot: first boot line", "atv-boot: second line"]
    shutil.rmtree(tmp_path / "run")  # a new boot: /dev is a fresh tmpfs
    _run_atv_log(tmp_path, ["atv-boot", "next boot"])
    assert (sot / "boot.log").read_text().count("\n") == 1
    assert "second line" in (sot / "boot.previous.log").read_text()


def test_atv_log_never_emits_empty_lines_and_falls_back_to_uptime_stamps(tmp_path):
    r, lc = _run_atv_log(tmp_path, ["-s", "atv-boot"], stdin="\n   \nreal\n")
    assert r.stdout.count(">>>") == 1 and lc.count("-t atv-boot") == 1
    s = (OVERLAY_SYS / "bin" / "atv-log").read_text()
    assert '[ "$y" -ge 2020 ]' in s and 'echo "[T+$(cut -d. -f1 /proc/uptime)s]"' in s  # 1970 early in boot
    # HDMI only until Android draws (never paints over Android's frames)
    # HDMI only until Android's boot animation first starts (sticky: empty before, b306)
    assert 'screen() { [ -w "$T" ] && [ -z "$(getprop init.svc.bootanim 2>/dev/null)" ]; }' in s
    for mark in ("0;36m", "0;33m", "0;31m"):  # Nazky cyan / yellow / red, as ps4-linux-pro
        assert mark in s


def test_every_overlay_step_runs_through_atv_run(tmp_path):
    w = (OVERLAY_SYS / "bin" / "atv-run").read_text()
    assert 'sh "$s" 2>&1 >/dev/null | sh $L -w -s "$n"' in w  # raw stderr becomes formatted warnings
    assert "set -o pipefail" in w and "step stopped by signal" in w and "step failed (exit" in w
    assert w.rstrip().endswith("exit 0")
    # behaviour: a step that writes raw errors and fails
    fake = tmp_path / "bin"
    fake.mkdir()
    (fake / "log").write_text("#!/bin/sh\nexit 0\n")
    (fake / "log").chmod(0o755)
    step = tmp_path / "step.sh"
    step.write_text("#!/bin/sh\necho 'mknod: /dev/icc: Permission denied' >&2\nexit 3\n")
    run = (tmp_path / "atv-run")
    run.write_text(w.replace("/system/bin/atv-log", str(OVERLAY_SYS / "bin" / "atv-log"))
                   .replace("s=/system/bin/$n.sh", f"s={step}"))
    env = {"PATH": f"{fake}:/usr/bin:/bin", "ATV_LOG_KMSG": str(tmp_path / "k"),
           "ATV_LOG_DIR": str(tmp_path / "sot"), "ATV_LOG_RUN": str(tmp_path / "run"), "ATV_LOG_TTY": "/dev/null"}
    r = subprocess.run(["sh", str(run), "atv-test"], capture_output=True, text=True, env=env, check=False)
    assert r.returncode == 0
    k = (tmp_path / "k").read_text().splitlines()
    assert k[0].startswith("<4>") and k[0].endswith(">>> atv-test: mknod: /dev/icc: Permission denied")
    assert k[1].startswith("<3>") and re.search(r">>> atv-test: step failed \(exit 3\) after [0-9.]+ s$", k[1])


def test_no_overlay_service_relies_on_stdio_to_kmsg():
    for rc in [*(OVERLAY_SYS / "etc" / "init").glob("*.rc"), *(STAGING_SYS / "etc" / "init").glob("*.rc")]:
        assert "stdio_to_kmsg" not in rc.read_text(), rc.name  # goes to /dev/null here; atv-log writes kmsg


def test_console_quiet_runs_before_bpfloader_and_keeps_errors_on_screen():
    # b301 rebooted (HDMI failsafe, 45 s): fbcon drew bpfloader's 4,174 verifier
    # lines at ~3.6 ms each (15.7 s). Quiet the console at post-fs-data: init runs
    # every post-fs-data action before load_bpf_programs.
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-console.rc").read_text()
    assert rc.split("on post-fs-data", 1)[1].strip() == "exec_start atv-console"
    s = (OVERLAY_SYS / "bin" / "atv-console.sh").read_text()
    code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
    assert "P=/sys/module/printk/parameters/ignore_loglevel" in code and "{ echo N > $P; }" in code
    assert "K=/proc/sys/kernel/printk" in code and "{ echo 4 > $K; }" in code  # warnings and errors still drawn
    for bad in ("vtcon", "/bind", "fbcon", "echo 0 > $K", "echo 1 > $K", "printk_devkmsg"):
        assert bad not in code, bad  # never unbinds the console or hides errors
    assert "persist.atv.console_quiet" in s


def _timing_logs(d, frame=None, bpf="15.722000", bt="5.674000"):
    d.mkdir()
    (d / "cmdline.txt").write_text("console=tty0 androidtv.hdmi_failsafe=45 androidtv.boot_id=1.1-b999-testing\n")
    (d / "progress.log").write_text("[Android setup 41.47s] Starting Android graphics at up to 60 Hz; waiting\n")
    (d / "dmesg.txt").write_text("[   13.4] Console: switching to colour frame buffer device 240x67\n")
    (d / "kernel.log").write_text(
        f"[   56.84] init: Service 'atv-bt-power' (pid 244) exited with status 0 waiting took {bt} seconds\n"
        f"[   73.72] init: Service 'bpfloader' (pid 457) exited with status 0 waiting took {bpf} seconds\n"
        "[   73.82] init: starting service 'zygote'...\n"
        "[   74.09] init: starting service 'surfaceflinger'...\n")
    if frame:
        (d / "display-ready.log").write_text(f"[{frame} seconds] First Android scanout: crtc=40\n")
    return d


def _timing(d):
    r = subprocess.run(["bash", str(ROOT / "scripts" / "atv-boot-timing.sh"), str(d)],
                       capture_output=True, text=True, check=False)
    assert r.returncode == 0, r.stderr
    return r.stdout


def test_boot_timing_spots_logs_left_over_from_an_earlier_boot(tmp_path):
    # b303 try 1: launcher reached stage 9, Linux died before /init, and the
    # previous boot's files read like a good boot. Name the launch instead.
    d = _timing_logs(tmp_path / "stale", frame="70.84")
    (d / "launcher.log").write_text("Android TV for PS4 1.1-b998-testing\n")
    (d / "progress.log").write_text("phase=orbis-pre-jump-cleared\n")
    out = _timing(d)
    assert "launched:         1.1-b998-testing" in out and "1.1-b999-testing (left over" in out
    assert "verdict:          DIED BEFORE /init" in out and "first frame" not in out
    (d / "launcher.log").write_text("Android TV for PS4 1.1-b999-testing\n")  # same build relaunched (b302 retry)
    assert "verdict:          DIED BEFORE /init" in _timing(d)
    (d / "progress.log").write_text("[Android setup 41.47s] Starting Android graphics at up to 60 Hz; waiting\n")
    assert "first frame:      70.84 s" in _timing(d)  # Linux wrote this launch's logs: normal report


def test_boot_timing_reports_the_failsafe_margin(tmp_path):
    out = _timing(_timing_logs(tmp_path / "late"))
    assert "fbcon on HDMI:    yes" in out and "overlay blocking: atv-bt-power 5.674000 s" in out
    assert "verdict:          NO FRAME (deadline was 86.47 s)" in out
    assert "first frame:      none\n" in out
    tight = _timing(_timing_logs(tmp_path / "b280", frame="79.30"))
    assert "first frame:      79.30 s\n" in tight and "verdict:          TIGHT" in tight
    assert "verdict:          OK" in _timing(_timing_logs(tmp_path / "quiet", frame="62.00", bpf="0.300000"))
    assert "verdict:          LATE" in _timing(_timing_logs(tmp_path / "over", frame="87.00"))
    for addr in re.findall(r"\b(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b", out):
        raise AssertionError(addr)


def test_overlay_and_staged_scripts_use_the_one_logger():
    for sh in [*(STAGING_SYS / "bin").glob("*.sh"), *(OVERLAY_SYS / "bin").glob("*.sh")]:
        s = sh.read_text()
        assert "/system/bin/atv-log" in s, sh.name
        assert ">>>" not in s, f"{sh.name} formats its own log lines"


def test_boot_report_runs_early_and_is_capped():
    s = (OVERLAY_SYS / "bin" / "atv-boot-report.sh").read_text()
    assert "head -n 200" in s and "atv-log -c -s atv-boot" in s  # dmesg copies: not back into kmsg
    assert "/sys/bus/sdio/devices/" in s  # which driver owns fn1 (Wi-Fi) / fn2 (Bluetooth)
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-boot-report.rc").read_text()
    assert "on post-fs-data" in rc


def test_staging_is_never_packed_into_a_pkg():
    assert "staging" not in (ROOT / "scripts" / "atv-hdd-overlay.py").read_text()


def test_cec_patch_never_completes_under_the_core_lock(tmp_path):
    patch = REL / "kernel" / "modules" / "ps4-cec-async-done.patch"
    src = ROOT.parent / "ps4-linux-pro" / "vendor" / "ps4-mn864729-cec" / "driver" / "ps4_cec.c"
    if not src.exists():
        pytest.skip("sibling ps4-linux-pro source not present")
    shutil.copy(src, tmp_path / "ps4_cec.c")
    r = subprocess.run(["patch", "-d", str(tmp_path), "-p1", "--forward", "-i", str(patch)],
                       capture_output=True, text=True, check=False)
    assert r.returncode == 0, r.stdout + r.stderr
    c = (tmp_path / "ps4_cec.c").read_text()
    body = c[c.index("static int ps4_cec_adap_transmit"):c.index("static const struct cec_adap_ops")]
    assert not re.search(r"cec_transmit_attempt_done\((adap|priv)", body)  # a call, not the comment
    assert "schedule_work(&priv->tx_work)" in body


def test_stage_test_procedure_is_read_mostly():
    s = (ROOT / "scripts" / "atv-overlay-stage-test.sh").read_text()
    assert s.index('case "$what"') < s.index('"$ADB" connect')  # bad args never reach the console
    for bad in ("insmod", "remount", "/system/bin/atv-log#/system", "mount -o"):
        assert bad not in s, bad
    r = subprocess.run(["bash", str(ROOT / "scripts" / "atv-overlay-stage-test.sh"), "bogus"],
                       capture_output=True, text=True, check=False)
    assert r.returncode == 2


def test_dns_autofix_respects_user_and_undoes_itself():
    s = (STAGING_SYS / "bin" / "atv-dns-autofix.sh").read_text()
    assert "null|'') ;;" in s  # acts only when the user never chose a mode
    assert "atv_dns_autofix" in s and "settings delete global private_dns_mode" in s
    assert "/system/bin/atv-log" in s and s.rstrip().endswith("exit 0")
    assert "on property:sys.boot_completed=1" in (STAGING_SYS / "etc" / "init" / "atv-dns-autofix.rc").read_text()


def test_remote_and_google_check_tools():
    r = subprocess.run(["bash", str(ROOT / "scripts" / "atv-remote.sh"), "bogus"], capture_output=True, text=True, check=False)
    assert r.returncode == 2
    s = (ROOT / "scripts" / "atv-remote.sh").read_text()
    assert "screencap -p /data/local/tmp/" in s  # exec-out screencap mixes Mesa warnings into the PNG
    g = (ROOT / "scripts" / "atv-google-check.sh").read_text()
    assert "google.com/android/uncertified" in g and "dnsresolver" in g
    assert ">>" not in g.split("\n", 15)[-1]  # prints only; writes no log or file


def test_mlbb_has_a_tv_home_tile():
    rows = [l.split("\t") for l in (ROOT / "apps" / "tv-shims" / "targets.tsv").read_text().splitlines()
            if l and not l.startswith("#")]
    assert any(r[2] == "com.mobile.legends" for r in rows)
    assert len({r[0] for r in rows}) == len(rows)  # unique shim packages


def test_one_lint_gate_pinned_with_controls():
    s = (ROOT / "scripts" / "atv-lint.sh").read_text()
    assert re.search(r'SHELLCHECK_IMAGE="koalaman/shellcheck@sha256:[0-9a-f]{64}"', s)
    assert re.search(r'RUFF_IMAGE="ghcr.io/astral-sh/ruff@sha256:[0-9a-f]{64}"', s)
    assert "LINTER BROKEN" in s and "-S warning" in s
    assert re.search(r"^FROZEN='\^releases/release-1\\\.0/runtime/'$", s, re.MULTILINE)  # only the frozen sources skip
    assert "mapfile" not in s.replace("no mapfile", "")  # macOS bash 3.2
    # one Python lint config, nowhere else
    assert (ROOT / "ruff.toml").is_file()
    for other in ("pyproject.toml", ".ruff.toml", "setup.cfg", ".flake8", "tox.ini"):
        assert not (ROOT / other).exists(), other


# --- b299: Bluetooth focus (ported from ps4-linux-pro's proven heal, 2026-12-22) ---

def test_every_overlay_script_is_bounded_never_fails_and_has_a_kill_switch():
    for sh in (OVERLAY_SYS / "bin").glob("*.sh"):
        s = sh.read_text()
        assert s.rstrip().endswith("exit 0") and "set -e" not in s, sh.name
        assert re.search(r'getprop persist\.atv\.[a-z_]+\)" = 0 \]', s), f"{sh.name}: no persist.atv.* kill switch"
        assert "while true" not in s and "until false" not in s, sh.name


def test_every_overlay_service_matches_its_script():
    for rc in (OVERLAY_SYS / "etc" / "init").glob("*.rc"):
        name = rc.stem
        s = rc.read_text()
        assert f"service {name} /system/bin/sh /system/bin/atv-run {name}\n" in s, rc.name
        assert (OVERLAY_SYS / "bin" / f"{name}.sh").is_file(), rc.name
        assert "oneshot" in s and "disabled" in s, rc.name


def test_bt_power_runs_in_strict_order_before_wifi_and_framework():
    # User rule (2026-12-27): strict order, never heals or fallbacks. init waits for
    # each exec_start step, so the Bluetooth stack never sees a half-reset controller.
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-bt-power.rc").read_text()
    order = rc.split("on post-fs-data", 1)[1]
    assert order.index("exec_start atv-bt-power") < order.index("exec_start atv-wifi-handoff")
    for f in (OVERLAY_SYS / "etc" / "init").glob("*.rc"):
        t = f.read_text().replace("exec_start atv-wifi-handoff", "").replace("exec_start atv-bt-power", "")
        assert "start atv-wifi-handoff" not in t and "start atv-bt-power" not in t, f.name
    hand = (OVERLAY_SYS / "etc" / "init" / "atv-wifi-handoff.rc").read_text()
    assert "\non " not in hand  # no trigger of its own: one ordered list
    for f in OVERLAY_SYS.rglob("*"):  # no heal / fallback services anywhere
        if f.is_file() and f.suffix in (".sh", ".rc"):
            t = f.read_text()
            assert "heal" not in f.name and "FALLBACK" not in t and "ctl.restart" not in t, f.name


def test_bt_power_script_is_bounded_and_never_touches_the_sd_host():
    s = (OVERLAY_SYS / "bin" / "atv-bt-power.sh").read_text()
    code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
    # linux-pro NEVER-AGAIN: unbinding the SD host (sdhci-pci) oopses 5.4 neocine.
    for bad in ("sdhci", "0000:00:14", "/unbind", "/bind"):
        assert bad not in code, bad
    assert "timeout 10 /system/bin/atv-wlanbt-power boot" in s  # boot op: no dirty mark, ioctl bounded
    assert '$D/mwifiex/*/reset' in s and 'echo 1 > "$rst"' in s
    assert "awk '$2 == \"icc\" {print $1}' /proc/devices" in s  # major from the kernel, not hard-coded
    assert '[ $n -lt 10 ]' in s and '[ $n -ge 30 ]' in s and '[ $w -ge 20 ]' in s  # init waits: all bounded
    assert 'echo 0 > "$c/psmode"; echo 1 > "$c/pscmd"' in s and "for try in 1 2 3" in s
    assert s.index('echo 1 > "$rst"') < s.index('echo 0 > "$c/psmode"')  # setup turns power-save on
    assert "hci info" not in code and "atv-hci info" not in code  # no Bluetooth address in logs


def test_hci_ready_prints_no_address():
    h = (REL / "tools" / "atv-hci" / "atv-hci.c").read_text()
    ready = h.split('if (!strcmp(op, "ready")) {', 1)[1].split("return ok ? 0 : 1;", 1)[0]
    assert "%02x" not in ready and "bdaddr[" not in ready


def test_wlanbt_boot_op_skips_the_dirty_marker_only_for_the_boot_step():
    c = (REL / "tools" / "atv-wlanbt-power" / "atv-wlanbt-power.c").read_text()
    assert 'const int boot = !strcmp(op, "boot");' in c
    assert 'if (!boot)\n\t\t\tmark_dirty("atv-wlanbt-power");' in c


def test_shipped_tools_are_built_from_committed_sources():
    # Tools go to system/bin; lib* tools are shared libraries for Android processes
    # and go to system/lib64 (b309: libbt-vendor). Every ELF in either comes from
    # tools/<name>/<name>.c through the one build script.
    b = (ROOT / "scripts" / "atv-runtime-tools-build.sh").read_text()
    shipped = b.split('SHIPPED="', 1)[1].split('"', 1)[0].split()
    tools = sorted(n for n in shipped if not n.startswith("lib"))
    libs = sorted(n for n in shipped if n.startswith("lib"))
    bins = sorted(p.name for p in (OVERLAY_SYS / "bin").iterdir()
                  if p.is_file() and not p.name.endswith(".sh") and not p.read_bytes().startswith(b"#!"))
    assert bins == tools, (bins, tools)
    lib64 = OVERLAY_SYS / "lib64"
    have = sorted(p.name for p in lib64.iterdir()) if lib64.is_dir() else []
    assert have == [f"{n}.so" for n in libs], (have, libs)
    for n in shipped:
        assert (REL / "tools" / n / f"{n}.c").is_file(), n
        f = lib64 / f"{n}.so" if n.startswith("lib") else OVERLAY_SYS / "bin" / n
        head = f.read_bytes()[:20]
        assert head[:4] == b"\x7fELF" and head[4] == 2, n  # 64-bit ELF
        assert head[16] == (3 if n.startswith("lib") else 2), n  # ET_DYN library / ET_EXEC static tool
    assert "-static" in b and "-Werror" in b


def test_status_checks_are_read_only_and_leak_no_addresses():
    # Per-boot proof only: a check that changes something would be a heal (user rule).
    for n in ("atv-bt-status", "atv-net-status"):
        s = (OVERLAY_SYS / "bin" / f"{n}.sh").read_text()
        code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
        for bad in ("setprop", "settings put", "settings delete", "cmd bluetooth_manager", "cmd wifi",
                    "ctl.", "echo 0 >", "echo 1 >", "> /sys", "hci info", "SSID", "ip addr"):
            assert bad not in code, (n, bad)
        assert "sh /system/bin/atv-log" in s
        rc = (OVERLAY_SYS / "etc" / "init" / f"{n}.rc").read_text()
        assert f"on property:sys.boot_completed=1\n    start {n}" in rc
    bt = (OVERLAY_SYS / "bin" / "atv-bt-status.sh").read_text()
    assert "paired=$paired, connected HID=$hid" in bt  # counts, never addresses
    net = (OVERLAY_SYS / "bin" / "atv-net-status.sh").read_text()
    assert "*/Ethernet) v='OK (LAN first)'" in net  # the user's LAN-first rule


def test_bt_status_explains_a_problem_without_addresses():
    # b301/b302 ended OFF: Android killed the stack ("change com.android.bluetooth")
    # and every restart aborted at "stopping Storage Module". Say so in the logs.
    s = (OVERLAY_SYS / "bin" / "atv-bt-status.sh").read_text()
    why = s.split('if [ "$v" = PROBLEM ]; then', 1)[1]
    assert "am_kill.*com\\.android\\.bluetooth" in why and "Abort message:" in why
    assert "logcat -d -b events" in why and "logcat -d -b crash" in why  # reads, never clears
    assert "| mask)" in why and "<addr>" in why  # no Bluetooth address ever reaches the logs
    assert "logcat -c" not in s


_PKG_XML = """<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<package-restrictions>
<pkg name="com.android.shell" enabled="1"><enabled-components><item name="com.android.shell.X" /></enabled-components></pkg>
<pkg name="com.android.bluetooth" enabled="{app}">
<enabled-components>{plus}</enabled-components>
<disabled-components>{minus}</disabled-components>
</pkg>
<pkg name="com.android.phone" enabled="1" />
</package-restrictions>
"""


def _bt_components(tmp_path, app="1", plus=("opp.BluetoothOppLauncherActivity",), minus=()):
    item = '<item name="com.android.bluetooth.{}" />'.format
    f = tmp_path / f"restrictions-{app}-{len(plus)}-{len(minus)}"
    f.write_text(_PKG_XML.format(app=app, plus="".join(map(item, plus)), minus="".join(map(item, minus))))
    fake = tmp_path / "bin"
    fake.mkdir(exist_ok=True)
    (fake / "abx2xml").write_text('#!/bin/sh\ncat "$1"\n')  # the test file is plain XML already
    (fake / "abx2xml").chmod(0o755)
    r = subprocess.run(["sh", str(OVERLAY_SYS / "bin" / "atv-bt-components"), str(f)], capture_output=True,
                       text=True, check=False, env={"PATH": f"{fake}:/usr/bin:/bin"})
    assert r.returncode == 0 and r.stderr == "", r.stderr
    return r.stdout


def test_bt_components_lists_only_the_bluetooth_app(tmp_path):
    out = _bt_components(tmp_path, plus=("pbap.BluetoothPbapActivity", "opp.BluetoothOppLauncherActivity"),
                         minus=("map.BluetoothMapSettings",))
    assert out.splitlines() == ['+ com.android.bluetooth.opp.BluetoothOppLauncherActivity',
                                '+ com.android.bluetooth.pbap.BluetoothPbapActivity',
                                '- com.android.bluetooth.map.BluetoothMapSettings', 'app enabled="1"']
    assert "shell" not in out and "phone" not in out
    missing = subprocess.run(["sh", str(OVERLAY_SYS / "bin" / "atv-bt-components"), str(tmp_path / "none")],
                             capture_output=True, text=True, check=False)
    assert missing.returncode == 0 and missing.stdout == ""  # never fails a boot step


def test_bt_status_logs_component_changes_since_boot(tmp_path):
    s = (OVERLAY_SYS / "bin" / "atv-bt-status.sh").read_text()
    report = (OVERLAY_SYS / "bin" / "atv-boot-report.sh").read_text()
    copy = "cp -f /data/system/users/0/package-restrictions.xml /data/misc/atv/package-restrictions.boot"
    assert copy in report and "atv-bt-components" not in report.split(copy)[0].split("\n")[-1]
    assert "abx2xml" not in report  # a Java VM before the first frame would eat the HDMI failsafe margin
    assert "sh /system/bin/atv-bt-components /data/misc/atv/package-restrictions.boot > $b" in s
    awk = s.split("atv-bt-components | awk -v f=$b '", 1)[1].split("' | sed", 1)[0]
    before = tmp_path / "before.txt"
    before.write_text(_bt_components(tmp_path))
    after = _bt_components(tmp_path, app="2", plus=())  # what a "package change" kill could look like
    r = subprocess.run(["awk", "-v", f"f={before}", awk], input=after, capture_output=True, text=True, check=True)
    assert "now(app enabled=\"2\")" in r.stdout and "was(app enabled=\"1\")" in r.stdout
    assert "was(+ com.android.bluetooth.opp.BluetoothOppLauncherActivity)" in r.stdout
    same = subprocess.run(["awk", "-v", f"f={before}", awk], input=before.read_text(), capture_output=True,
                          text=True, check=True)
    assert same.stdout.strip() == ""  # logged as "unchanged"
    code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
    for bad in ("pm enable", "pm disable", "settings put", "cmd bluetooth_manager enable"):
        assert bad not in code, bad  # read-only: no heal


def test_kmsg_relay_formats_only_new_error_lines(tmp_path):
    # b306: from atv-console on, error-level kernel lines go through the one
    # emitter instead of the raw console; ours and continuation lines are skipped.
    recs = ["6,1,1000000,-;old info", "3,2,2000000,-;old error", " SUBSYSTEM=pci",
            "11,3,58416683,-;LibBpfLoader: non-optional program failed to load.",
            "12,4,58500000,-;LibBpfLoader: verifier warning", "4,9,58600000,-;x86/PAT: kernel warning",
            "6,5,59000000,-;[T+59s] >>> atv-boot: ours",
            "3,6,68118851,-;[drm:edid_load] *ERROR* EDID failed", "3,7,69000000,-;   ", "3,8,70000000,-;x >>> y"]
    env = {"PATH": "/usr/bin:/bin", "ATV_LOG_KMSG": str(tmp_path / "kmsg"), "ATV_LOG_DIR": str(tmp_path),
           "ATV_LOG_RUN": str(tmp_path / "run"), "ATV_LOG_TTY": str(tmp_path / "tty")}
    (tmp_path / "tty").write_text("")  # stands in for /dev/tty0
    # Under dash: b306/b307's "shift" past the last argument ended the relay here.
    r = subprocess.run([ANDROID_SH, str(OVERLAY_SYS / "bin" / "atv-log"), "-k", "50000000"], input="\n".join(recs) + "\n",
                       capture_output=True, text=True, env=env, check=False)
    assert r.returncode == 0, r.stderr
    sot = (tmp_path / "boot.log").read_text().splitlines()
    assert sot[0].endswith(">>> kmsg: kernel log relay on (errors on HDMI; warnings and errors here, the earlier "
                           "ones still in the kernel buffer first; every line stays in kernel.log)")
    # b308: errors and kernel warnings from before the relay (still in the kernel buffer)
    # and after it reach boot.log; only new errors are drawn on HDMI. b309: userspace
    # warnings (priority 12: bpfloader's ~2,500-line verifier dump in b308) are skipped.
    assert sot[1:] == ["[T+2s] >>> kmsg: old error",
                       "[T+58s] >>> kmsg: LibBpfLoader: non-optional program failed to load.",
                       "[T+58s] >>> kmsg: x86/PAT: kernel warning",
                       "[T+68s] >>> kmsg: [drm:edid_load] *ERROR* EDID failed"]
    tty = (tmp_path / "tty").read_text()
    assert "\033[1;30m>\033[0;31m>\033[1;31m> kmsg: [drm:edid_load]" in tty and "non-optional program" in tty
    assert "verifier" not in tty and "old error" not in tty  # drawn raw already / warnings never drawn
    assert (tmp_path / "kmsg").read_text().count("\n") == 1  # only the relay's own line enters the kernel log


def test_kmsg_relay_step_is_bounded_ordered_and_restores_the_console():
    s = (OVERLAY_SYS / "bin" / "atv-kmsg.sh").read_text()
    code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
    assert "persist.atv.kmsg_relay" in code and "timeout 240 cat /dev/kmsg" in code
    assert code.index("from=$(") < code.index("cat /dev/kmsg") < code.index("echo 1 > $K")  # no line lost
    assert '[ -z "$(getprop init.svc.bootanim)" ]' in code and "[ $n -lt 480 ]" in code
    assert code.index("kill $pid") < code.index('echo "${was:-4}" > $K')  # console level restored
    assert code.rstrip().endswith("exit 0")
    log = (OVERLAY_SYS / "bin" / "atv-log").read_text()
    assert "exec awk" in log  # $! is the relay itself, so kill stops the drawing
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-kmsg.rc").read_text()
    assert "on property:init.svc.atv-console=stopped\n    start atv-kmsg" in rc  # strict order after atv-console
    assert "atv-kmsg" in (ROOT / "scripts" / "atv-overlay-stage-test.sh").read_text()


def test_overlay_checks_loaded_modules_through_sysfs():
    # b305: grep on /proc/modules failed once at boot ("Invalid argument").
    for p in (OVERLAY_SYS / "bin").glob("*.sh"):
        code = "\n".join(l for l in p.read_text().splitlines() if not l.lstrip().startswith("#"))
        assert "/proc/modules" not in code, p.name  # b307: the boot report lists /sys/module too
    assert "[ -d /sys/module/atv_wifi_stainfo ] ||" in (OVERLAY_SYS / "bin" / "atv-wifi-handoff.sh").read_text()


def test_bt_status_timeline_from_the_logs():
    s = (OVERLAY_SYS / "bin" / "atv-bt-status.sh").read_text()
    prog = s.split("awk '\n", 1)[1].split("' | mask)", 1)[0]
    lines = ["12-27 21:41:33.447  1119  1214 D BluetoothManagerService: MESSAGE_BLUETOOTH_STATE_CHANGE: TURNING_ON > ON",
             "12-27 21:41:38.372  1119  1214 D BluetoothManagerService: MESSAGE_USER_UNLOCKED",
             "12-27 21:41:47.712  1403  1403 D BluetoothMapService: Unlocked userId 0",
             "12-27 21:41:47.787  1119  1168 I am_kill : [0,1403,com.android.bluetooth,-700,change com.android.bluetooth]",
             "12-27 21:42:47.787  1119  1168 I am_kill : [0,2357,com.android.bluetooth,-700,crash]"]
    r = subprocess.run(["awk", prog], input="\n".join(lines) + "\n", capture_output=True, text=True, check=True)
    assert r.stdout.strip() == ("stack ON +0.0 s; user unlocked +4.9 s; Bluetooth app unlock handlers +14.3 s; "
                                "killed (change com.android.bluetooth) +14.3 s")
    none = subprocess.run(["awk", prog], input="nothing\n", capture_output=True, text=True, check=True)
    assert none.stdout.strip() == "stack never reached ON"
    assert 'L "timeline: ${tl:-no Bluetooth events in the logs}"' in s and "logcat -c" not in s


def _progress(tmp_path, via, sizes, extra_env=None):
    pkg = tmp_path / "Android-TV-b999-testing.pkg"
    pkg.write_bytes(b"x" * 1000)
    fake = tmp_path / "bin"
    fake.mkdir(exist_ok=True)
    (tmp_path / "sizes").write_text("\n".join(sizes) + "\n")
    pop = 'n=$(head -n 1 "$S"); sed -i.bak 1d "$S" 2>/dev/null; '
    (fake / "ssh").write_text(f'#!/bin/sh\nS={tmp_path}/sizes; {pop}echo "$n"\n')
    (fake / "curl").write_text(f'#!/bin/sh\nS={tmp_path}/sizes; {pop}'
                               '[ -n "$n" ] && echo "-rwxrwxrwx 1 root root $n Dec 27 21:00 Android-TV-b999-testing.pkg"\n')
    (fake / "sleep").write_text("#!/bin/sh\nexit 0\n")
    for f in fake.iterdir():
        f.chmod(0o755)
    env = {"PATH": f"{fake}:/usr/bin:/bin", **(extra_env or {})}
    r = subprocess.run(["bash", str(ROOT / "scripts" / "atv-upload-progress.sh"), str(pkg), via, "1"],
                       capture_output=True, text=True, env=env, check=False, timeout=30)
    assert r.returncode == 0, r.stderr
    return r.stdout


def test_upload_progress_prints_percent_until_the_file_is_complete(tmp_path):
    for via in ("ssh", "ftp"):
        out = _progress(tmp_path, via, ["250", "", "500", "1000"]).splitlines()
        assert out[0] == "upload Android-TV-b999-testing.pkg: 25.0% (0.00 of 0.00 GB)", out
        assert out[1].startswith("upload Android-TV-b999-testing.pkg: 50.0%")
        assert out[2].startswith("upload Android-TV-b999-testing.pkg: 100.0%")
        assert out[3] == "upload Android-TV-b999-testing.pkg: all bytes there (the upload checks them next)"


def test_upload_progress_stops_when_the_console_is_silent_or_the_upload_ends(tmp_path):
    out = _progress(tmp_path, "ssh", [""] * 400)
    assert out.strip().endswith("console not answering for 5 min; progress display stopped")
    assert _progress(tmp_path, "ssh", ["1"], {"ATV_UPLOAD_PID": "999999"}) == ""  # upload gone: no lines
    s = (ROOT / "scripts" / "atv-upload-progress.sh").read_text()
    code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
    assert 'source "$ROOT/scripts/lib/atv-console-hosts.sh"' in code
    for bad in ("rm ", "mv ", "cat >", "umount", "mount -t"):
        assert bad not in code, bad  # read-only: sizes only


def test_logbuf_sizes_four_buffers_after_logd_starts():
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-logbuf.rc").read_text()
    assert rc.split("on post-fs-data", 1)[1].strip() == "start atv-logbuf"
    s = (OVERLAY_SYS / "bin" / "atv-logbuf.sh").read_text()
    assert "logcat -b main -b system -b crash -b events -G 4M" in s  # at most 16 MiB
    code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
    assert "-b all" not in code and "setprop" not in code and "logcat -c" not in code


def test_boot_times_line_is_read_only():
    s = (OVERLAY_SYS / "bin" / "atv-boot-times.sh").read_text()
    code = "\n".join(l for l in s.splitlines() if not l.lstrip().startswith("#"))
    assert "getprop ro.boottime.$s" in code
    for name in ("atv-bt-power", "atv-console", "bpfloader", "zygote", "surfaceflinger", "bootanim"):
        assert name in code
    for bad in ("setprop", "settings put", "echo 0 >", "echo 1 >", "> /sys", "> /proc"):
        assert bad not in code, bad
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-boot-times.rc").read_text()
    assert "on property:sys.boot_completed=1\n    start atv-boot-times" in rc


def test_pull_boot_logs_mounts_like_the_upload_and_only_reads():
    p = (ROOT / "scripts" / "atv-pull-boot-logs.sh").read_text()
    up = (ROOT / "scripts" / "android-tv-upload-pkg.sh").read_text()
    m = "mount -t ufs -o ufstype=ufs2,noatime /dev/block/dm-0 $MNT"
    assert m in p and m in up  # one proven mount, same in both
    hosts = (ROOT / "scripts" / "lib" / "atv-console-hosts.sh").read_text()
    assert "MNT=/data/local/tmp/ps4u" in hosts  # one mount point for both
    src = 'source "$ROOT/scripts/lib/atv-console-hosts.sh"'
    assert src in p and src in up and "MNT=" not in p and "MNT=" not in up
    assert 'ssh_ "cd /; umount $MNT"' in p
    remote = re.findall(r'ssh_ "([^"]*)"', p)  # the commands that run on the console
    assert len(remote) == 3, remote
    for cmd in remote:
        assert "rm " not in cmd and ">" not in cmd and "mv " not in cmd and "cp " not in cmd, cmd  # never writes the drive
    assert 'bash "$ROOT/scripts/atv-boot-timing.sh" "$OUT"' in p


def test_audio_loopback_is_upstream_aloop_loaded_after_boot():
    b = (ROOT / "scripts" / "atv-runtime-modules-build.sh").read_text()
    assert "cp sound/drivers/aloop.c /tmp/aloop/" in b  # this exact tree's upstream driver
    assert (OVERLAY_SYS / "lib" / "modules" / "atv" / "snd-aloop.ko").is_file()
    s = (OVERLAY_SYS / "bin" / "atv-audio-loopback.sh").read_text()
    assert "insmod /system/lib/modules/atv/snd-aloop.ko id=Loopback" in s
    assert "[ ! -d /sys/module/snd_aloop ]" in s and "rmmod" not in s
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-audio-loopback.rc").read_text()
    # after boot: Android's HDMI card (index 0, picked by init.sh at post-fs) stays first
    assert "on property:sys.boot_completed=1\n    start atv-audio-loopback" in rc and "post-fs" not in rc


def test_native_libs_tool_validates_input_and_keeps_android_ownership():
    s = (ROOT / "scripts" / "android-tv-extract-native-libs.sh").read_text()
    assert "[[ $pkg =~ ^[A-Za-z0-9_.]+$ ]]" in s and "exit 2" in s  # no shell injection via the package name
    assert "chown system:system" in s and "chmod 644" in s and "restorecon -R $D/lib" in s
    assert "arm) abi=armeabi-v7a" in s and "arm64) abi=arm64-v8a" in s
    assert "pm uninstall" not in s and "rm -" not in s  # never removes app data or files
    r = subprocess.run(["bash", str(ROOT / "scripts" / "android-tv-extract-native-libs.sh"), "bad;name"],
                       capture_output=True, text=True, check=False)
    assert r.returncode == 2


def test_wifi_powersave_off_protects_bluetooth():
    s = (OVERLAY_SYS / "bin" / "atv-wifi-powersave.sh").read_text()
    assert "cmd wifi force-hi-perf-mode enabled" in s
    assert "iw dev wlan0 set power_save off" in s and "command -v iw" in s
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-wifi-powersave.rc").read_text()
    assert "on property:sys.boot_completed=1" in rc


def test_staging_holds_no_copy_of_a_shipped_file():
    shipped = {p.relative_to(OVERLAY_SYS) for p in OVERLAY_SYS.rglob("*") if p.is_file()}
    staged = {p.relative_to(STAGING_SYS) for p in STAGING_SYS.rglob("*") if p.is_file()}
    assert not shipped & staged, shipped & staged  # one source of truth


def test_wlanbt_power_tool_sends_the_kernel_and_loader_values():
    c = (REL / "tools" / "atv-wlanbt-power" / "atv-wlanbt-power.c").read_text()
    assert "off = 2, on = 3" in c  # loader wlanbt(2) = OFF, kernel resetBtWlan() = ON (3)
    assert "struct icc_cmd c = { 5, minor," in c  # ICC major 5 (minor 0 power, 1 status)
    h = (REL / "tools" / "atv-hci" / "atv-hci.c").read_text()
    assert "HCIGETDEVINFO" in h and "atv-host-netns" in h


VENDOR = OVERLAY_SYS / "vendor" / "brtdtv"
INIT_SH = RUNTIME / "opt" / "androidtv-ps4" / "init.sh"


def test_vendor_tweaks_are_sourced_by_init_sh_bootcomplete():
    # The base image's /vendor/brtdtv scripts run as root from init.sh bootcomplete,
    # an init exec (init waits for it). The overlay unpacks over /system before
    # Android starts, so these copies replace the image's on every boot.
    init = INIT_SH.read_text()
    boot = init[init.index("function do_bootcomplete()"):]
    for f in ("tweaks.sh", "tweaks2.sh", "mount.sh"):
        assert f"hw_sh=/vendor/brtdtv/{f}" in boot and (VENDOR / f).is_file(), f
    start = (RUNTIME / "usr" / "sbin" / "androidtv-ps4-start").read_text()
    assert start.index('tar -xzf "$installation/ndk-translation.tar.gz" -C /android/system') > 0
    assert "brtdtv/tweaks" not in start and "brtdtv/mount" not in start  # nothing copies over ours later


def test_vendor_tweaks_never_exit_and_log_through_the_one_logger():
    for sh in VENDOR.glob("*.sh"):
        code = "\n".join(l for l in sh.read_text().splitlines() if not l.lstrip().startswith("#"))
        assert not re.search(r"(^|[;&|]\s*)exit\b", code, re.MULTILINE), f"{sh.name}: sourced by init.sh, exit stops it"
        assert "sh /system/bin/atv-log atv-vendor " in code, sh.name
        assert "/data/local/tmp" not in code and ">>>" not in code, sh.name


def test_vendor_tweaks_keep_bluetooth_alive():
    # b305: Android killed the Bluetooth app ("change com.android.bluetooth") right after
    # the image's tweaks.sh disabled and re-enabled the package; restarts then aborted.
    t = (VENDOR / "tweaks.sh").read_text()
    code = "\n".join(l for l in t.splitlines() if not l.lstrip().startswith("#"))
    assert "pm disable" not in code and "pm enable" not in code and "bluetooth" not in code
    for kept in ("mount --bind /mnt/pass_through/0/emulated/0 /storage/emulated/0",
                 "mount -o bind /system/lib/arm/cpuinfo /proc/cpuinfo", "enable_nativebridge",
                 "setprop debug.renderengine.backend skiagl", "setprop debug.vulkan.disable 1",
                 "settings put global window_animation_scale 0.5", "resetprop ro.bootloader mustang"):
        assert kept in code, kept  # what the image needs stays, line for line
    for sh in VENDOR.glob("*.sh"):
        assert "com.android.bluetooth" not in "\n".join(
            l for l in sh.read_text().splitlines() if not l.lstrip().startswith("#")), sh.name


def test_vendor_tweaks2_drops_the_harmful_settings_only():
    t = (VENDOR / "tweaks2.sh").read_text()
    code = "\n".join(l for l in t.splitlines() if not l.lstrip().startswith("#"))
    for bad in ("dirty_ratio", "dirty_background", "drop_caches", "sync\n", "mtu", "igmp", "trip_point",
                "persist.mac", "gt_min_freq_mhz", "/sys/class/net/wlan0/address", "read_ahead_kb", "noop"):
        assert bad not in code, bad  # b308: read-ahead is atv-storage's alone
    for kept in ("echo 10 > /proc/sys/vm/swappiness", "echo 32768 > /proc/sys/vm/min_free_kbytes",
                 "renice -n -10 `pidof surfaceflinger`",
                 "echo westwood > /proc/sys/net/ipv4/tcp_congestion_control",
                 "echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6", "setprop debug.mesa.glthread 1",
                 'settings put global activity_manager_constants "max_cached_processes=4"'):
        assert kept in code, kept
    m = (VENDOR / "mount.sh").read_text()
    mcode = "\n".join(l for l in m.splitlines() if not l.lstrip().startswith("#"))
    for bad in ("umount", "mount -t", "blkid", "sleep"):
        assert bad not in mcode, bad  # no USB auto-mount, no lazy unmounts, no 2 s wait


def _run_storage(tmp_path, booted, writeback="", stat2=None, readahead="", dataflush="",
                 data_dev="/dev/loop1"):
    blk = tmp_path / "block"
    for d in ("loop0", "loop1", "sda", "dm-0", "zram0"):
        (blk / d / "queue").mkdir(parents=True, exist_ok=True)
        if not (blk / d / "queue" / "read_ahead_kb").exists():
            (blk / d / "queue" / "read_ahead_kb").write_text("512\n")
        if not (blk / d / "queue" / "write_cache").exists():
            (blk / d / "queue" / "write_cache").write_text("write back\n")
    vm = tmp_path / "vm"
    vm.mkdir(exist_ok=True)
    for f, v in (("dirty_background_bytes", "0"), ("dirty_background_ratio", "10"),
                 ("dirty_bytes", "0"), ("dirty_ratio", "20")):
        (vm / f).write_text(v + "\n")
    proc = tmp_path / "proc"
    proc.mkdir(exist_ok=True)
    (proc / "stat").write_text("cpu  100 0 100 700 100 0 0 0 0 0\n")
    (proc / "meminfo").write_text("Dirty:      10240 kB\nWriteback:   2048 kB\n")
    (proc / "loadavg").write_text("5.10 4.00 3.00 2/300 999\n")
    (proc / "mounts").write_text("/dev/root / ext4 ro 0 0\n"
                                 f"{data_dev} /data ext4 rw,seclabel,noatime 0 0\n"
                                 f"{data_dev} /mnt/pass_through/0/emulated ext4 rw 0 0\n")
    fake = tmp_path / "bin"
    fake.mkdir(exist_ok=True)
    (fake / "getprop").write_text('#!/bin/sh\ncase "$1" in sys.boot_completed) echo "$BOOTED";; '
                                  'persist.atv.writeback) echo "$WB";; persist.atv.readahead) echo "$RA";; '
                                  'persist.atv.dataflush) echo "$DF";; esac\n')
    (fake / "sleep").write_text(f'#!/bin/sh\nprintf "%s\\n" "{stat2 or "cpu  100 0 100 700 100 0 0 0 0 0"}" > "{proc}/stat"\n')
    (fake / "log").write_text("#!/bin/sh\nexit 0\n")
    for f in ("getprop", "sleep", "log"):
        (fake / f).chmod(0o755)
    src = (OVERLAY_SYS / "bin" / "atv-storage.sh").read_text().replace(
        "/system/bin/atv-log", str(OVERLAY_SYS / "bin" / "atv-log"))
    run = tmp_path / "atv-storage.sh"
    run.write_text(src)
    env = {"PATH": f"{fake}:/usr/bin:/bin", "BOOTED": "1" if booted else "", "WB": writeback, "RA": readahead, "DF": dataflush,
           "ATV_VM_DIR": str(vm), "ATV_PROC_DIR": str(proc), "ATV_BLOCK_DIR": str(blk),
           "ATV_LOG_KMSG": str(tmp_path / "k"),
           "ATV_LOG_DIR": str(tmp_path / "sot"), "ATV_LOG_RUN": str(tmp_path / "run"), "ATV_LOG_TTY": "/dev/null"}
    r = subprocess.run([ANDROID_SH, str(run)], capture_output=True, text=True, env=env, check=False)
    assert r.returncode == 0, r.stderr
    return vm, (tmp_path / "k").read_text()


def test_storage_bounds_writeback_at_post_fs_data(tmp_path):
    vm, k = _run_storage(tmp_path, booted=False)
    assert (vm / "dirty_background_bytes").read_text().strip() == "16777216"
    assert (vm / "dirty_bytes").read_text().strip() == "67108864"
    assert ">>> atv-storage: writeback bounded: background 16 MiB, limit 64 MiB (was background 0 B / 10 %" in k
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-storage.rc").read_text()
    assert "on post-fs-data\n    start atv-storage" in rc and "class core" in rc  # before the framework
    assert "on property:sys.boot_completed=1\n    start atv-storage" in rc
    assert "dirty" not in (VENDOR / "tweaks2.sh").read_text().split("\n#", 1)[0]  # one place sets it


def _ra(tmp_path):
    return {d: (tmp_path / "block" / d / "queue" / "read_ahead_kb").read_text().strip()
            for d in ("loop0", "loop1", "sda", "dm-0", "zram0")}


def test_storage_sets_read_ahead_128_on_every_layer_at_post_fs_data(tmp_path):
    # b308 (live A/B on b307): 512 KB on the stacked loop/dm-crypt/HDD layers made a cold
    # app start read 3x the data and take ~40 % longer than 128 KB.
    _, k = _run_storage(tmp_path, booted=False)
    assert _ra(tmp_path) == {"loop0": "128", "loop1": "128", "sda": "128", "dm-0": "128", "zram0": "512"}
    assert ">>> atv-storage: read-ahead 128 KB on every block layer (was: loop0=512 loop1=512 sda=512 dm-0=512)" in k
    s = (OVERLAY_SYS / "bin" / "atv-storage.sh").read_text()
    assert s.index("read-ahead $kb KB") < s.index('persist.atv.writeback)" = 0')  # not behind the writeback switch


def test_storage_read_ahead_knob_takes_kilobytes_only(tmp_path):
    _run_storage(tmp_path, booted=False, readahead="256")
    assert _ra(tmp_path)["dm-0"] == "256"
    _run_storage(tmp_path, booted=False, readahead="12; reboot")
    assert _ra(tmp_path)["dm-0"] == "128"  # anything but digits means the default


def test_storage_after_boot_reports_read_ahead_and_changes_nothing(tmp_path):
    _, k = _run_storage(tmp_path, booted=True)
    assert "; read-ahead KB loop0=512 loop1=512 sda=512 dm-0=512" in k  # read-only after boot
    assert _ra(tmp_path)["sda"] == "512"


def _cache(tmp_path, d="loop1"):
    return (tmp_path / "block" / d / "queue" / "write_cache").read_text().strip()


def test_storage_stops_hdd_flushes_under_data_at_post_fs_data(tmp_path):
    # b309 (live on b308): every fsync on /data flushed the whole data.img on UFS2
    # (4-16 s under load), so Bluetooth's 5 s stack stop aborted in its Storage Module.
    # "write through" on the /data loop device: fsync 28 ms, Bluetooth off 0.94 s.
    _, k = _run_storage(tmp_path, booted=False)
    assert _cache(tmp_path) == "write through"
    assert _cache(tmp_path, "loop0") == "write back"  # only the device under /data
    assert _cache(tmp_path, "sda") == "write back"  # the HDD keeps its own cache flushes
    assert ">>> atv-storage: /data (/dev/loop1) fsync no longer waits for the HDD: write cache write through" in k
    s = (OVERLAY_SYS / "bin" / "atv-storage.sh").read_text()
    assert s.index('"write through"') < s.index('persist.atv.writeback)" = 0')  # not behind the writeback switch


def test_storage_data_flush_knob_keeps_the_flushes(tmp_path):
    _, k = _run_storage(tmp_path, booted=False, dataflush="1")
    assert _cache(tmp_path) == "write back"
    assert "/data flushes kept: every fsync waits for the HDD (persist.atv.dataflush=1" in k


def test_storage_leaves_a_data_that_is_not_a_loop_image(tmp_path):
    _, k = _run_storage(tmp_path, booted=False, data_dev="/dev/block/dm-0")
    assert _cache(tmp_path, "dm-0") == "write back"
    assert "/data is on /dev/block/dm-0, not a loop image: HDD flushes left as they are" in k


def test_storage_after_boot_reports_the_data_cache_and_changes_nothing(tmp_path):
    _, k = _run_storage(tmp_path, booted=True)
    assert "; /data /dev/loop1 write cache: write back" in k
    assert _cache(tmp_path) == "write back"


def test_one_place_sets_block_write_caches():
    hits = [p for p in OVERLAY_SYS.rglob("*") if p.is_file() and "write_cache" in p.read_text(errors="ignore")]
    assert [p.name for p in hits] == ["atv-storage.sh"], hits


def test_storage_kill_switch_leaves_the_kernel_values(tmp_path):
    vm, k = _run_storage(tmp_path, booted=False, writeback="0")
    assert (vm / "dirty_bytes").read_text().strip() == "0"
    assert "writeback limits left as they are (persist.atv.writeback=0)" in k


def test_storage_after_boot_measures_iowait_read_only(tmp_path):
    vm, k = _run_storage(tmp_path, booted=True, stat2="cpu  150 0 150 800 200 0 0 0 0 0")
    # 300 jiffies passed, 100 of them iowait
    assert re.search(r">>> atv-storage: storage after boot: iowait 33\.3 % over 60 s, load 5\.10 4\.00 3\.00, "
                     r"10 MiB unwritten, 2 MiB being written; writeback background 0 B / 10 %", k), k
    assert (vm / "dirty_bytes").read_text().strip() == "0"  # measuring changes nothing


def _run_hid_policy(tmp_path, cur="0", hidgeneric="", writable=True):
    param = tmp_path / "ignore_special_drivers"
    param.write_text(cur + "\n")
    if not writable:
        param.chmod(0o444)
    fake = tmp_path / "bin"
    fake.mkdir(exist_ok=True)
    (fake / "getprop").write_text('#!/bin/sh\ncase "$1" in persist.atv.hidgeneric) echo "$HG";; esac\n')
    (fake / "log").write_text("#!/bin/sh\nexit 0\n")
    for f in ("getprop", "log"):
        (fake / f).chmod(0o755)
    run = tmp_path / "atv-hid-policy.sh"
    run.write_text((OVERLAY_SYS / "bin" / "atv-hid-policy.sh").read_text().replace(
        "/system/bin/atv-log", str(OVERLAY_SYS / "bin" / "atv-log")))
    env = {"PATH": f"{fake}:/usr/bin:/bin", "HG": hidgeneric, "ATV_HID_PARAM": str(param),
           "ATV_LOG_KMSG": str(tmp_path / "k"), "ATV_LOG_DIR": str(tmp_path / "s"),
           "ATV_LOG_RUN": str(tmp_path / "r"), "ATV_LOG_TTY": "/dev/null"}
    r = subprocess.run([ANDROID_SH, str(run)], capture_output=True, text=True, env=env, check=False)
    assert r.returncode == 0, r.stderr
    return param.read_text().strip(), (tmp_path / "k").read_text()


def test_hid_policy_puts_every_pad_on_hid_generic(tmp_path):
    # T28: the DS4 (and DS3) enumerate only when hid-sony is skipped. One overlay
    # knob at boot, no boot-file change. Proven live 2026-12-28 on b308.
    val, k = _run_hid_policy(tmp_path, cur="0")
    assert val == "1"
    assert ">>> atv-hid-policy: every HID device now uses hid-generic" in k
    # the service runs at post-fs-data, before any pad connects, as a plain start
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-hid-policy.rc").read_text()
    assert "class core" in rc and "on post-fs-data\n    start atv-hid-policy" in rc
    assert "exec_start atv-hid-policy" not in rc  # nothing in the boot path waits on it


def test_hid_policy_kill_switch_and_idempotence(tmp_path):
    off_val, off_k = _run_hid_policy(tmp_path, cur="0", hidgeneric="0")
    assert off_val == "0" and "left on (persist.atv.hidgeneric=0)" in off_k  # A/B: kernel default
    done_val, done_k = _run_hid_policy(tmp_path, cur="1")
    assert done_val == "1" and "already uses hid-generic" in done_k  # idempotent
    ro_val, ro_k = _run_hid_policy(tmp_path, cur="0", writable=False)
    assert ro_val == "0" and "no HID driver switch" in ro_k  # never fails the boot


def test_hid_policy_is_the_one_place_that_sets_the_switch():
    # One source of truth: no other overlay script touches ignore_special_drivers.
    hits = sorted(p.name for p in (OVERLAY_SYS / "bin").glob("*.sh")
                  if "ignore_special_drivers" in p.read_text())
    assert hits == ["atv-hid-policy.sh"], hits


def test_boot_times_report_how_long_init_sh_held_init(tmp_path):
    s = (OVERLAY_SYS / "bin" / "atv-boot-times.sh").read_text()
    fake = tmp_path / "bin"
    fake.mkdir()
    (fake / "getprop").write_text("#!/bin/sh\necho 5000000000\n")
    (fake / "dmesg").write_text("#!/bin/sh\necho \"[  219.4] init: Service 'exec 21 (/system/bin/logwrapper "
                                "/system/bin/sh /system/etc/init.sh bootcomplete)' (pid 1441) exited with status 0 "
                                "waiting took 106.329002 seconds\"\n")
    (fake / "log").write_text("#!/bin/sh\nexit 0\n")
    for f in ("getprop", "dmesg", "log"):
        (fake / f).chmod(0o755)
    run = tmp_path / "t.sh"
    run.write_text(s.replace("/system/bin/atv-log", str(OVERLAY_SYS / "bin" / "atv-log")))
    env = {"PATH": f"{fake}:/usr/bin:/bin", "ATV_LOG_KMSG": str(tmp_path / "k"), "ATV_LOG_DIR": str(tmp_path / "s"),
           "ATV_LOG_RUN": str(tmp_path / "r"), "ATV_LOG_TTY": "/dev/null"}
    subprocess.run(["sh", str(run)], env=env, check=True, capture_output=True)
    k = (tmp_path / "k").read_text()
    assert "atv-console 5.0 s" in k and k.rstrip().endswith("init.sh bootcomplete held init 106.3 s (exit 0)"), k


def test_launcher_boot_screen_is_one_normalized_row_per_stage():
    # User (b305/b307): the log box grew to half the screen over the TV picture; stages
    # 7-9 must be normalized into one row. Logs keep the full text.
    b = (REL / "source" / "boot-stage.c").read_text()
    assert "installer_ui_boot_extras" not in b and "installer_ui_boot_extras" not in (
        REL / "source" / "installer-ui.h").read_text()
    calls = re.findall(r"installer_ui_boot_status\(", b)
    assert len(calls) == 1  # only boot_screen(): "Stage N: title" + one row
    for st in ('ATV_OS_FULL " ready"', '"Handoff armed"', '"Jumping to " ATV_OS_FULL'):
        assert f"return {st};" in b, st
    for kept in ("phase=pre-authorize", "phase=stage9-seen", "screen_extras=\\n%s\\n", "Startup stage=%d"):
        assert kept in b, kept  # the HDD logs read as before


LAUNCHER_LEGACY_MARKER = "authorizing the prepared Linux handoff"  # searched for in old logs, never written


def _launcher_sources():
    # The one list of launcher sources: the release builder's link line.
    m = re.search(r"link\('launcher\.elf',\[([^\]]+)\]", (REL / "build-release.py").read_text())
    names = re.findall(r"'([^']+\.c)'", m.group(1))
    assert "boot-stage.c" in names and "boot-payload.c" not in names
    src = REL / "source"
    headers = {h for n in names for h in re.findall(r'#include "([^"/]+\.h)"', (src / n).read_text())}
    # Generated headers (boot-inputs.h, bundled-payload.h) live in the build folder.
    return [src / n for n in names] + [src / h for h in sorted(headers) if (src / h).is_file()]


def test_launcher_logs_and_screens_say_android_tv_never_linux():
    # User 2026-12-27: "replace all linux mentions in app launcher logs to Android TV 13
    # or Android TV". The name comes from one place (build-id.h).
    b = BUILD_ID.read_text()
    assert '#define ATV_OS_NAME "Android TV"' in b and '#define ATV_OS_FULL "Android TV 13"' in b
    bad = []
    for f in _launcher_sources():
        for no, line in enumerate(f.read_text().splitlines(), 1):
            if line.lstrip().startswith(("/*", "*", "//")):
                continue
            for lit in re.findall(r'"((?:[^"\\]|\\.)*)"', line):
                if "Linux" in lit and lit != LAUNCHER_LEGACY_MARKER:
                    bad.append(f"{f.name}:{no}: {lit}")
    assert not bad, bad
    # The frozen payload keeps its own text (a boot file); the launcher only searches old logs
    # for the legacy marker, it never writes it.
    stage = (REL / "source" / "boot-stage.c").read_text()
    assert stage.count(LAUNCHER_LEGACY_MARKER) == 2 and "marker(\"" + LAUNCHER_LEGACY_MARKER not in stage


PAD_AUDIO = REL / "tools" / "atv-pad-audio" / "atv-pad-audio.c"


def test_pad_audio_ports_the_proven_linux_protocol():
    # T24: same bytes as ps4-linux-pro's proven daemon (docs/PS4-DUALSENSE-AUDIO.md there).
    c = PAD_AUDIO.read_text()
    for need in ("#define DS_REPORT 398", "#define OPUS_BYTES 200", "#define OPUS_FRAMES 480", "#define BLOCK 512",
                 "#define DS_PREROLL 24", "#define DS4_REPORT 462", "#define DS4_RATE 32000", "#define DS4_PREROLL 4",
                 "r[4] = mic ? 0xFF : 0xFE;", "r[142] = 0x93; r[143] = OPUS_BYTES;", "r[40] = 0x02;",
                 "r[10] = 0x30;", "r[0] = 0x11; r[1] = 0xC0;", "r[0] = 0x17; r[1] = 0x40; r[2] = 0xA0;",
                 "s->bitpool = 25;", "OPUS_SET_VBR(0)", "OPUS_SET_COMPLEXITY(0)",
                 "OPUS_SET_EXPERT_FRAME_DURATION(OPUS_FRAMESIZE_10_MS)", "c = crc_table[(c ^ 0xA2) & 0xFF] ^ (c >> 8);",
                 "(in[1] & 0x0F) != 2", "opus_decode(dec, in + 3, 71,", 'strncmp(line, "HID_ID=0005:", 12)'):
        assert need in c, need
    for pid in ("00000CE6", "00000DF2", "000005C4", "000009CC"):
        assert pid in c


def test_pad_audio_mic_never_runs_without_grabbing_the_pad_input():
    # Mic frames reuse report 0x31; hid-generic would turn them into phantom presses in Android.
    c = PAD_AUDIO.read_text()
    mic = c[c.index("static int cmd_mic("):c.index("int main(")]
    assert mic.index("open_input(p->node, 1)") < mic.index("ds_send(p, silence, ns, 1)")
    assert "if (grab < 0)" in mic and "not starting (phantom presses)" in mic
    assert "EVIOCGRAB, 1" in c


def test_pad_audio_is_shipped_built_statically_with_its_codecs():
    # Shipped at b309 after the console proved it live (DualSense speaker, the router,
    # and 74 s of HDMI+pad fan-out with 0 gaps). The ELF/committed-source checks are in
    # test_shipped_tools_are_built_from_committed_sources.
    b = (ROOT / "scripts" / "atv-runtime-tools-build.sh").read_text()
    assert "libopus-dev libsbc-dev" in b and '[ -f "$d/$n.libs" ] && libs=$(cat "$d/$n.libs")' in b
    assert (PAD_AUDIO.parent / "atv-pad-audio.libs").read_text().split() == ["-lopus", "-lsbc", "-lm"]
    shipped = re.search(r'^SHIPPED="([^"]*)"', b, re.MULTILINE).group(1).split()
    assert "atv-pad-audio" in shipped
    assert (OVERLAY_SYS / "bin" / "atv-pad-audio").exists()  # baked binary


def test_pad_audio_router_drains_the_loopback_to_the_pad():
    # T31: the baked audio-picker output path -- 'tinycap | speaker' in one binary.
    # It reads the snd-aloop loopback capture with the SNDRV_PCM ioctls directly
    # (no extra library) and reuses the proven speaker path (ds_resample/ds_send).
    c = PAD_AUDIO.read_text()
    router = c[c.index("static int cmd_router("):c.index("/* The pad's evdev node")]
    assert 'find_card("Loopback")' in router             # loopback found by name (universal)
    assert "alsa_open(&cap, card, 1, 1, 48000, 2, BLOCK, 4)" in router  # card <loop> dev 1, capture
    assert "ds_resample(block, frame)" in router and "ds_send(p, n > 0 ? opus" in router  # proven path
    assert "p->kind != PAD_DUALSENSE" in router          # DualSense only (DS4 is T29)
    for ioctl in ("SNDRV_PCM_IOCTL_HW_PARAMS", "SNDRV_PCM_IOCTL_SW_PARAMS", "SNDRV_PCM_IOCTL_PREPARE",
                  "SNDRV_PCM_IOCTL_READI_FRAMES", "SNDRV_PCM_IOCTL_WRITEI_FRAMES"):
        assert ioctl in c, ioctl
    assert "#include <sound/asound.h>" in c
    # a fatal write marks the pad gone so the router stops (no heal, no respawn)
    assert "p->gone = 1;" in c and "while (!p->gone)" in router
    # T32: with an HDMI node the same block is also written to HDMI (TV + pad at once)
    assert 'sscanf(hdmi_node, "pcmC%dD%d"' in router and "alsa_write(&hdmi, block, BLOCK)" in router


AUDIO_OUT = OVERLAY_SYS / "bin" / "atv-audio-out.sh"


def _run_audio_out(tmp_path, sel, cur_out="pcmC0D3p", loopback=True, router_up=False, picker=""):
    _run_audio_out.n = getattr(_run_audio_out, "n", 0) + 1
    work = tmp_path / f"run{_run_audio_out.n}"       # a fresh dir per call: no state leaks between them
    work.mkdir()
    props = work / "props"
    seed = "hal.audio.out " + cur_out + "\nhal.audio.out.hdmi pcmC0D3p\n"
    if picker != "":
        seed += "persist.atv.audiopicker " + picker + "\n"
    props.write_text(seed)
    fake = work / "bin"
    fake.mkdir()
    (fake / "getprop").write_text('#!/bin/sh\ngrep "^$1 " "$PROPS" 2>/dev/null | tail -1 | cut -d" " -f2-\n')
    (fake / "setprop").write_text('#!/bin/sh\necho "$1 $2" >> "$PROPS"\n')
    (fake / "pgrep").write_text(f"#!/bin/sh\nexit {0 if router_up else 1}\n")
    (fake / "pkill").write_text('#!/bin/sh\necho "$@" >> "$PKILL"\nexit 0\n')
    (fake / "atv-pad-audio").write_text('#!/bin/sh\necho "$@" >> "$LAUNCH"\nexit 0\n')
    for f in ("getprop", "setprop", "pgrep", "pkill", "atv-pad-audio"):
        (fake / f).chmod(0o755)
    asound = work / "asound"
    asound.mkdir()
    if loopback:
        for n, name in ((0, "Generic"), (1, "Loopback")):
            (asound / f"card{n}").mkdir()
            (asound / f"card{n}" / "id").write_text(name + "\n")
    run = work / "atv-audio-out.sh"
    run.write_text(AUDIO_OUT.read_text().replace("/system/bin/atv-log", str(OVERLAY_SYS / "bin" / "atv-log")))
    env = {"PATH": f"{fake}:/usr/bin:/bin", "PROPS": str(props), "PKILL": str(work / "pk"),
           "LAUNCH": str(work / "la"), "ATV_PAD_AUDIO": str(fake / "atv-pad-audio"),
           "ATV_ASOUND": str(asound), "ATV_LOG_KMSG": str(work / "k"), "ATV_LOG_DIR": str(work / "s"),
           "ATV_LOG_RUN": str(work / "r"), "ATV_LOG_TTY": "/dev/null"}
    r = subprocess.run([ANDROID_SH, str(run), sel], capture_output=True, text=True, env=env, check=False)
    assert r.returncode == 0, r.stderr
    return props.read_text(), (work / "k").read_text(), (work / "pk").read_text() if (work / "pk").exists() else ""


def test_audio_out_picker_routes_hdmi_and_dualsense(tmp_path):
    # T31: one source of truth (persist.atv.audio.out). HDMI is the HAL's own card,
    # the pad goes through the snd-aloop loopback + the router. Proven live 2026-12-28.
    props, log, _ = _run_audio_out(tmp_path, "dualsense")
    assert "persist.atv.audio.out dualsense" in props
    assert "hal.audio.out pcmC1D0p" in props          # HAL -> loopback card 1 device 0
    assert "ctl.restart" not in props                  # no audioserver restart: no heal (strict-order rule)
    assert ">>> atv-audio-out: output = DualSense" in log

    props, log, pk = _run_audio_out(tmp_path, "hdmi", cur_out="pcmC1D0p", router_up=True)
    assert "hal.audio.out pcmC0D3p" in props and ">>> atv-audio-out: output = HDMI" in log
    assert "atv-pad-audio router" in pk                 # the router is stopped on the way to HDMI


def test_audio_out_runs_both_at_once(tmp_path):
    # T32: hdmi,dualsense -> HAL to the loopback and the router fans out to HDMI + pad.
    props, log, _ = _run_audio_out(tmp_path, "hdmi,dualsense")
    assert "hal.audio.out pcmC1D0p" in props            # HAL -> loopback (the router owns HDMI)
    # the router is given the HDMI node, so it writes the TV too (logged synchronously)
    assert ">>> atv-audio-out: output = HDMI + DualSense" in log and "router -> HDMI pcmC0D3p + pad" in log


def test_audio_out_is_idempotent_and_needs_the_loopback(tmp_path):
    # Already on HDMI: the HAL node is not rewritten (set_hal_out returns early).
    props, log, _ = _run_audio_out(tmp_path, "hdmi", cur_out="pcmC0D3p")
    assert "HAL output" not in log  # nothing to change, so nothing is touched or logged
    # No snd-aloop: the picker says so and does NOT reroute to a loopback (no silent revert).
    props, log, _ = _run_audio_out(tmp_path, "dualsense", loopback=False)
    assert "no Loopback card" in log and "pcmC1D0p" not in props


def test_audio_out_kill_switch_forces_hdmi(tmp_path):
    # Same-build A/B: persist.atv.audiopicker=0 keeps the stock HDMI path, whatever
    # output is selected -- so a pad-routing regression can be ruled out instantly.
    props, log, _ = _run_audio_out(tmp_path, "dualsense", picker="0")
    assert "picker disabled" in log and ">>> atv-audio-out: output = HDMI" in log
    assert "pcmC1D0p" not in props  # never touches the loopback route when killed


def test_audio_out_is_the_one_place_that_sets_hal_audio_out():
    hits = sorted(p.name for p in (OVERLAY_SYS / "bin").glob("*.sh")
                  if re.search(r"setprop hal\.audio\.out\b", p.read_text()))
    assert hits == ["atv-audio-out.sh"], hits
    # The picker is not a service of its own; the boot step (atv-audio-boot) invokes it,
    # so routing stays in exactly one place even once it is wired to boot.
    assert not (OVERLAY_SYS / "etc" / "init" / "atv-audio-out.rc").exists()
    boot = (OVERLAY_SYS / "bin" / "atv-audio-boot.sh").read_text()
    assert "setprop hal.audio.out" not in boot  # it delegates to the picker, never routes itself


def test_audio_boot_applies_the_saved_choice_once_at_boot_completed():
    rc = (OVERLAY_SYS / "etc" / "init" / "atv-audio-boot.rc").read_text()
    assert "on property:sys.boot_completed=1" in rc and "start atv-audio-boot" in rc
    assert "class late_start" in rc  # long after the fragile early boot, nothing waits on it
    assert "\non boot" not in rc and "exec_start atv-audio-boot" not in rc  # plain start, not in the boot path

    sh = (OVERLAY_SYS / "bin" / "atv-audio-boot.sh").read_text()
    # It is only the init half of the picker: it runs atv-audio-out (the one router) once.
    assert re.search(r'sh "\$PICKER"', sh) and 'PICKER=${ATV_AUDIO_OUT:-/system/bin/atv-audio-out}' in sh
    # No heal / no watcher: exactly one apply, no retry loop, no connect poll.
    assert "while" not in sh and "sleep" not in sh and "ctl.restart" not in sh


def test_audio_boot_applies_or_skips_by_the_saved_choice_and_kill_switch(tmp_path):
    # hdmi stays HDMI; a pad choice is passed to the picker verbatim; kill switch skips.
    def run(sel, audioboot):
        work = tmp_path / f"b{run.n}"
        run.n += 1
        work.mkdir()
        props = work / "props"
        props.write_text(f"persist.atv.audio.out={sel}\npersist.atv.audioboot={audioboot}\n")
        called = work / "called"
        bindir = work / "bin"
        bindir.mkdir()
        (bindir / "getprop").write_text(
            '#!/bin/sh\ngrep "^$1=" "$PROPS" 2>/dev/null | head -1 | cut -d= -f2-\n')
        (bindir / "atv-log").write_text('#!/bin/sh\nexit 0\n')
        (bindir / "atv-audio-out").write_text(f'#!/bin/sh\necho "$@" >> "{called}"\n')
        for f in ("getprop", "atv-log", "atv-audio-out"):
            (bindir / f).chmod(0o755)
        s = (OVERLAY_SYS / "bin" / "atv-audio-boot.sh").read_text()
        s = s.replace("sh /system/bin/atv-log", str(bindir / "atv-log"))
        script = work / "atv-audio-boot.sh"
        script.write_text(s)
        env = dict(os.environ, PROPS=str(props), PATH=f"{bindir}:{os.environ['PATH']}",
                   ATV_AUDIO_OUT=str(bindir / "atv-audio-out"))
        subprocess.run([ANDROID_SH, str(script)], env=env, check=True, timeout=20)
        return called.exists()
    run.n = 0
    assert run("hdmi", "") is True           # default output: picker runs
    assert run("hdmi,dualsense", "") is True  # pad choice: still delegated verbatim
    assert run("dualsense", "0") is False     # kill switch: picker never runs


def test_upload_survives_stopping_its_progress_printer():
    # b308: "wait" on the stopped progress job returned 143 inside "[[ ]] && { }", which
    # ended the set -e upload script silently right after the transfer, before the
    # sha256 check and the rename (the PKG stayed a .part).
    s = (ROOT / "scripts" / "android-tv-upload-pkg.sh").read_text()
    fn = next(l for l in s.splitlines() if l.startswith("stop_progress() {"))
    script = f'set -euo pipefail\n{fn}\nsleep 30 & PROGRESS=$!\nstop_progress\necho survived\n'
    r = subprocess.run(["bash", "-c", script], capture_output=True, text=True, check=False, timeout=20)
    assert r.returncode == 0 and r.stdout.strip() == "survived", (r.returncode, r.stdout, r.stderr)
    assert "Terminated" not in r.stderr


# --- b321 reserve-first cut-footprint ordering invariant ---------------------
_KEXEC_DIR = REL / "loader-source" / "linux" / "ps4-kexec-common"


def test_b321_reserve_opcode_defined():
    """The RESERVE control opcode must exist and be distinct."""
    bc = (_KEXEC_DIR / "boot-control.h").read_text()
    assert "ATV_BOOT_RESERVE" in bc
    m = re.search(r"#define\s+ATV_BOOT_RESERVE\s+0x([0-9A-Fa-f]+)", bc)
    assert m, "ATV_BOOT_RESERVE must be #defined with a hex value"
    others = re.findall(r"#define\s+ATV_BOOT_\w+\s+0x([0-9A-Fa-f]+)", bc)
    assert others.count(m.group(1)) == 1, "ATV_BOOT_RESERVE value collides with another opcode"


def test_b321_loader_reserve_first_path_present():
    """The loader must gate the reservation on a RESERVE op and a held-blocks reuse."""
    c = (_KEXEC_DIR / "kexec.c").read_text()
    assert "reserve_only" in c and "ATV_BOOT_RESERVE" in c
    assert "atv_ro_held" in c, "held-reservation static must exist"
    # The reserve op returns before staging; the staging call reuses the held blocks.
    assert re.search(r"if\s*\(\s*atv_ro_held\s*\)", c), "staging must reuse held blocks"


def test_b321_app_reserves_before_mapping_full_source():
    """THE invariant: the launcher reserves (ATV_BOOT_RESERVE) BEFORE it maps the
    full ~20 MiB kernel/initrd source via image(). If image() runs first the
    footprint cut is defeated and the cold k=0 wall returns."""
    src = (REL / "source" / "boot-payload.c").read_text()
    reserve_pos = src.find("ATV_BOOT_RESERVE")
    kernel_map_pos = src.find("image(kernel_path")
    initrd_map_pos = src.find('image(ATV_BOOT_DIR "/initramfs')
    assert reserve_pos != -1, "app must issue the ATV_BOOT_RESERVE call"
    assert kernel_map_pos != -1 and initrd_map_pos != -1
    assert reserve_pos < kernel_map_pos, "reserve must precede mapping the full kernel"
    assert reserve_pos < initrd_map_pos, "reserve must precede mapping the full initrd"
    # Only the small setup header is read before the reservation.
    assert "hdrbuf" in src and src.find("hdrbuf") < reserve_pos


# --- b322 DMEM-destination boot fix ------------------------------------------


def test_b322_dmem_set_opcode_defined_and_unique():
    """The DMEM-destination register opcode must exist and not collide."""
    bc = (_KEXEC_DIR / "boot-control.h").read_text()
    assert "ATV_BOOT_DMEM_SET" in bc, "the DMEM-destination register op must exist"
    m = re.search(r"#define\s+ATV_BOOT_DMEM_SET\s+0x([0-9A-Fa-f]+)", bc)
    assert m, "ATV_BOOT_DMEM_SET must be #defined with a hex value"
    others = re.findall(r"#define\s+ATV_BOOT_\w+\s+0x([0-9A-Fa-f]+)", bc)
    assert others.count(m.group(1)) == 1, "ATV_BOOT_DMEM_SET value collides with another opcode"


def test_b322_loader_dmem_path_skips_reserve_gather_and_never_walks():
    """When DMEM offsets are registered the loader must take the no-reserve,
    no-gather path, and the hanging page-walk probe must be gone."""
    c = (_KEXEC_DIR / "kexec.c").read_text()
    assert "ATV_BOOT_DMEM_SET" in c, "loader must handle the DMEM register op"
    assert "atv_dmem_set" in c, "the DMEM path must be runtime-gated"
    # The b322v4 page-walk hung the payload thread — it must not come back.
    assert "mov %%cr3" not in c, "loader must not walk the app page tables (it hangs)"
    assert "ATV_BOOT_DMEM_PROBE" not in c, "the old probe op must be retired from the loader"
    # The kernel gather (stage) must be guarded so it is skipped for DMEM.
    assert "if (!atv_dmem_set) {" in c, "the kernel stage/reserve must be gated off for DMEM"
    # The DMEM statics must be cleared on cancel so a retry re-registers them.
    assert re.search(r"atv_dmem_set\s*=\s*0", c), "cancel/cleanup must clear atv_dmem_set"


def test_b322_loader_initrd_addr_max_single_source():
    """The high-initrd cap must come from one helper, not be duplicated."""
    lb = (_KEXEC_DIR / "linux_boot.c").read_text()
    assert "atv_initrd_addr_max(" in lb, "the initrd cap must be a single helper"
    # Both the staged boot_params and the low handoff copy must use the helper,
    # and the raw > 2 GiB test must appear exactly once (inside the helper).
    assert lb.count("atv_initrd_addr_max()") >= 2, "both call sites must reuse the helper"
    # The 2 GiB line itself is now one named constant (ATV_HIGH_MEM_LINE), shared by the
    # initrd cap and the e820 typing; the raw literal lives only in that one #define.
    assert lb.count("0x80000000ULL") == 1, "the 2 GiB line literal must live in one #define"
    assert "ATV_HIGH_MEM_LINE" in lb, "the initrd cap must reference the shared line constant"


def test_b322_app_places_dmem_and_registers_for_baikal():
    """The launcher must copy kernel+initrd into DMEM and register the offsets
    (Baikal only), hold the blocks through the jump, and re-arm after a cancel.
    The blocks are freed ONLY on a return to Orbis (see dmem_release); they must
    never be released on the success path, where the jump never returns."""
    src = (REL / "source" / "boot-payload.c").read_text()
    assert "dmem_place(" in src and "ATV_BOOT_DMEM_SET" in src
    assert "sceKernelAllocateDirectMemory" in src and "sceKernelMapDirectMemory" in src
    # The release must live ONLY in dmem_release(), which runs on the done/no-jump path
    # — never inline on the staging/arm/jump path (that would free the live kernel).
    assert src.count("sceKernelReleaseDirectMemory") == 1, \
        "DMEM release must appear exactly once, inside dmem_release()"
    rel_pos = src.find("sceKernelReleaseDirectMemory")
    helper_pos = src.find("static void dmem_release(void)")
    assert helper_pos != -1 and helper_pos < rel_pos, \
        "the only release must be inside the dmem_release() helper"
    # The helper is CALLED only at done (after the whole handoff/jump path), so the
    # success path — which never returns from the jump — never frees the live blocks.
    call_pos = src.find("dmem_release();")
    stage11 = src.find("out.stage=11;save();")
    assert call_pos != -1 and call_pos > stage11, \
        "dmem_release() must be invoked on the done path, after the jump attempt"
    # DMEM placement happens AFTER the kernel+initrd images are loaded.
    place_pos = src.find("dmem_place(memory")
    kernel_img = src.find("image(kernel_path")
    assert place_pos != -1 and kernel_img != -1 and kernel_img < place_pos
    # It must be gated on Baikal (one source of truth for the family test).
    assert src.count("is_baikal=((sb>>16)==ATV_SB_FAMILY_BAIKAL)") == 1
    assert "if(is_baikal){\n  out.rc=dmem_place(" in src or "if(is_baikal)" in src
    # The retry loop must re-register the offsets (cancel clears the loader statics).
    assert "dmem_register(memory)" in src, "each staging retry must re-arm the DMEM offsets"


def test_b323_reserve_image_only_page_align_nowait():
    """b323 (field 2026-12-31): the reserve-image-only kernel + initrd reservations keep
    PAGE-granular alignment (0x1000) — the stock ps4-linux-pro loader uses align=1, and
    2 MiB gave ~8x fewer legal positions (b321b: 0 holes at 2 MiB). BUT M_WAITOK — copied
    from the stock loader's kmem_alloc_contig(M_ZERO|M_WAITOK) to allow reclaim — was
    REVERTED to M_NOWAIT: on THIS console it STALLED at stage 4 ("loops at stage 4") and
    STILL returned code 12, so reclaim does not assemble the block here and the stall is
    the banned code-60 behaviour. Conclusion: the stock loader's 100% dirty boot is NOT
    its alloc flags (same ask + page align still code-12s here) — the real difference is
    elsewhere. Guardrail: never regress alignment to 2 MiB, never reintroduce M_WAITOK
    (nowait=0) on these reservations."""
    c = (_KEXEC_DIR / "kexec.c").read_text()
    assert "u64 ro_kalign = 0x1000ULL" in c, \
        "ro_kalign must stay page-granular (0x1000), not 2 MiB"
    assert "ro_kcap, 3, 1, ro_kalign)" in c, \
        "ro_k must use M_NOWAIT (nowait=1) — M_WAITOK stalls and still fails on this console"
    assert c.count("3, 1, 0x1000ULL)") >= 2, \
        "both initramfs windows must be M_NOWAIT (nowait=1) + page align"
    # never regress ro_kalign to 2 MiB, and never reintroduce M_WAITOK (nowait=0)
    assert "ro_kalign = 0x200000" not in c, "ro_kalign must not regress to 2 MiB"
    assert "ro_kcap, 3, 0, " not in c, "ro_k must not use M_WAITOK (nowait=0)"
    assert "3, 0, 0x1000ULL)" not in c, "initramfs windows must not use M_WAITOK (nowait=0)"


def test_b323_dmem_path_gated_off_by_default():
    """b323: DMEM-destination is a CONFIRMED DEAD END (field 2026-12-31: the ~8.4 GiB
    owned direct memory is not usable as flat CPU RAM; dmem4 and dmem5 both froze
    deterministically pre-/init, 2-for-2 from a clean cold boot, and dmem5 could not
    even boot clean). The code stays for A/B but must default OFF, so Baikal uses the
    stock-matched reserve-image-only path, never DMEM."""
    src = (REL / "source" / "boot-payload.c").read_text()
    assert re.search(r"#define\s+ATV_BOOT_DMEM\s+0\b", src), \
        "ATV_BOOT_DMEM must be #defined to 0 (DMEM dead path off by default)"
    assert "if(is_baikal && ATV_BOOT_DMEM)" in src, \
        "the DMEM place + register calls must both be gated on ATV_BOOT_DMEM"
    # the dead path is KEPT for A/B, not deleted
    assert "dmem_place(" in src and "dmem_register(" in src, \
        "the gated DMEM code must be retained for A/B"


def test_b326_low_placement_restored_and_b330_high_probe_retired():
    """b326 (2026-12-31) restored the proven low kernel placement (b325's high-first
    placement regressed the clean boot) and added a read-only high-RAM probe. b330
    RETIRES that high-RAM probe: the field confirmed the 5-10 GiB RAM is NOT pool-
    allocatable by kmem_alloc_contig (project_high_ram_not_pool_allocatable), so its
    probe call + 64-bit cap constant (x20 blobs) is reclaimed for the payload ceiling the
    b330 32-band free map needs. The low placement guardrails stay; old_method is now the
    low-window probe only (1 = a fitting block is free, 2 = none)."""
    c = (_KEXEC_DIR / "kexec.c").read_text()
    stage = (REL / "source" / "boot-stage.c").read_text()
    # the b325 high-first placement must stay reverted (no regression of the clean boot)
    assert "ATV_KERNEL_HIGH_FIRST" not in c, \
        "b325 high-first placement must be removed — it regressed the clean boot"
    assert "ro_k_hi" not in c, "the high-placement allocation must be reverted"
    # the proven low initrd fallback is restored (uses kernel_dest, always low here)
    assert "kernel_alloc_contig_in(initrd_span, ATV_STAGE_FLOOR,\n                                          kernel_dest, 3, 1, 0x1000ULL)" in c, \
        "the initrd fallback must be the proven low path (bounded by kernel_dest)"
    # b330: the high-RAM probe and its cap constant are RETIRED (reclaim the ceiling)
    assert "hiprobe" not in c, "b330 must retire the high-RAM probe (confirmed dead end)"
    assert "ATV_KERNEL_HI_CAP" not in c, "the high-RAM cap constant must be reclaimed"
    assert "prepared.old_method = probe ? 1 : 2;" in c, \
        "old_method must now encode the low-window probe only"
    assert "ATVw" not in c, "the dead b324 klog probe must stay removed"
    # the app no longer renders a high-RAM verdict (the bit is gone; the FreeMap replaces it)
    assert "High 5-10GiB block" not in stage, \
        "log_memory must drop the retired high-RAM clause"


def test_b327_baikal_pre_reserves_before_mapping_when_dmem_off():
    """b327 (2026-12-31): the b321 cut-footprint pre-reserve (ATV_BOOT_RESERVE from the
    header ALONE, BEFORE mapping the ~20 MiB kernel+initrd source) was gated !is_baikal —
    so Baikal fell through to map-then-reserve: it mapped its own source into low RAM
    first, which ate the ~9 MiB contiguous hole, then code-12'd at staging (field b326).
    With the DMEM path a confirmed dead end and default OFF, Baikal must ALSO pre-reserve,
    so the hole is sought when low RAM is least fragmented (nothing of ours resident).
    Guardrails: the gate admits Baikal when DMEM is off; a failed pre-reserve is NON-fatal
    for Baikal (fall through to the old map+stage path — zero regression) while non-Baikal
    keeps its fatal-on-failure behaviour; and the DMEM A/B still excludes Baikal from the
    pre-reserve when re-enabled."""
    src = (REL / "source" / "boot-payload.c").read_text()
    # The old Baikal-excluding gate must be gone; the new gate admits Baikal when DMEM off.
    assert "if(!is_baikal){\n  out.rc=FN(kexec_load" not in src, \
        "the old !is_baikal-only pre-reserve gate must be replaced"
    assert "if(!is_baikal || !ATV_BOOT_DMEM){" in src, \
        "Baikal must pre-reserve when the DMEM path is off"
    # The pre-reserve is only fatal for non-Baikal; Baikal falls through on failure.
    assert "if(rr && !is_baikal){" in src, \
        "a failed pre-reserve must be fatal for non-Baikal only (Baikal falls through)"
    # Still before the full-source maps (the whole point of the cut-footprint reserve).
    reserve_pos = src.find("if(!is_baikal || !ATV_BOOT_DMEM){")
    kernel_map_pos = src.find("image(kernel_path")
    initrd_map_pos = src.find('image(ATV_BOOT_DIR "/initramfs')
    assert reserve_pos != -1 and kernel_map_pos != -1 and initrd_map_pos != -1
    assert reserve_pos < kernel_map_pos and reserve_pos < initrd_map_pos, \
        "the pre-reserve must still precede mapping the full kernel+initrd source"


def test_b328_launcher_teardown_before_reserve_and_premap_probe():
    """b328 (2026-12-31, user "fix the app itself then properly"): test whether our app's
    resident footprint is what shuts the ~9.6 MiB low hole. The launcher tears its display
    + 8 MiB framebuffer down at stage 2 (BEFORE the payload reserves) and acks via
    control.reserved; the payload waits (bounded) for that ack, then runs the pre-reserve
    at our lightest footprint and records the PRE-MAP free-block verdict to
    boot-path-check.log (old_method 1/3 = a low block is free -> teardown opened the hole;
    2 = none even torn down -> the app is NOT the wall, pivot to the stock loader).
    Guardrails: the launcher releases the display at stage 2 gated on !display_closed; the
    payload waits on control.reserved before the pre-reserve; the pre-map verdict is
    written. A pre-ARM failure must still re-init the display (fail_with_detail) to paint
    the reason, so "HDMI shows why" is preserved."""
    payload = (REL / "source" / "boot-payload.c").read_text()
    stage = (REL / "source" / "boot-stage.c").read_text()
    # Launcher tears down at stage 2, before the reserve, and acks via control.reserved.
    assert "if(status.stage>=2&&!display_closed){" in stage, \
        "launcher must release the display at stage 2 (before the payload reserves)"
    assert "flag_at(offsetof(struct atv_launch_control,reserved))" in stage, \
        "launcher must ack the teardown via control.reserved"
    # The failure path must still re-init the display to paint the reason (HDMI-shows-why).
    assert "(void)installer_ui_init();installer_ui_boot_error(" in stage, \
        "a pre-ARM failure must re-init the display to paint the reason"
    # Payload waits for the ack, then records the pre-map verdict.
    assert "!read_control(&c)&&c.reserved" in payload, \
        "payload must wait (bounded) for the launcher teardown ack before the pre-reserve"
    assert 'write_boot_path_note("premap",rr?"premap_reserve_fail":"premap_reserve_ok",(int)out.report.old_method' in payload, \
        "payload must record the pre-map free-block verdict (old_method) to the HDD"
    # The wait must be BOUNDED (never blocks the boot path indefinitely).
    assert "for(int w=0;w<24;w++){struct atv_launch_control c;" in payload, \
        "the teardown-ack wait must be bounded (~1.2 s), not unbounded"


def test_b329_largest_free_block_sweep():
    """b329 (2026-12-31): the dirty-boot wall is SIZE, not the loader. Proof: the Baikal
    quiesce (disableMSI/GPU/IOMMU) runs in linux_boot.c at JUMP time, AFTER the reserve;
    code 12 is a prepare-phase reserve failure. ps4-linux-pro boots dirty with a 7.45 MiB
    image + 6.6 MiB initrd; our Android is 9.16 MiB + 9.72 MiB (both bigger) → no hole.
    b329 sweeps the low window for the LARGEST free contiguous block (1 MiB steps, 4..13
    MiB), records it in smallest_piece on the HDD report, and the launcher logs it — so one
    boot test tells us exactly how far the Android image must shrink to fit a dirty pool.
    Guardrails: the sweep exists and bounds 4..13 MiB; smallest_piece carries the result;
    old_method's low bit is derived from whether the swept best fits the image; the launcher
    renders the largest-free-block ceiling."""
    c = (_KEXEC_DIR / "kexec.c").read_text()
    stage = (REL / "source" / "boot-stage.c").read_text()
    assert "for (unsigned long long sz = 0x400000ULL; sz <= 0xd00000ULL; sz += 0x100000ULL)" in c, \
        "b329 must sweep 4..13 MiB in 1 MiB steps for the largest free low block"
    assert "prepared.smallest_piece = (unsigned)sweep_best;" in c, \
        "the swept largest-free-block must be recorded in smallest_piece (HDD report)"
    assert "int probe = (sweep_best >= uap->image_size);" in c, \
        "old_method's low bit must derive from whether the largest free block fits the image"
    assert "LARGEST free low block" in stage, \
        "the launcher must render the largest-free-block ceiling to launcher.log"
    # b330: the sweep must use the REAL ro_k floor (ATV_STAGE_FLOOR=16 MiB), not the wrong
    # ~134 MiB window b329 used; and a full 32-band free map must be built + rendered.
    assert "u64 lo_win = ATV_STAGE_FLOOR;" in c, \
        "b330 must sweep from ATV_STAGE_FLOOR (the real ro_k floor), not ATV_KERNEL_DEST+init_size"
    assert "u64 lo_win = (ATV_KERNEL_DEST + header.init_size + 0x3fff) & ~0x3fffULL;" not in c, \
        "the old (too-high ~134 MiB) sweep floor must be removed"
    assert "for (int b = 0; b < 32; b++)" in c and "prepared.image_crc32 = bandmap;" in c, \
        "b330 must build a 32-band free map and carry it in image_crc32"
    assert "FreeMap" in stage, \
        "the launcher must render the full 32-band free map to launcher.log"


def test_b322_dmem_closes_all_known_gaps():
    """No-gaps guardrail: the three things that would stop or corrupt the DMEM boot
    must each be handled, and the gate-skips must be DMEM-only so the known-good
    path is unchanged."""
    src = (REL / "source" / "boot-payload.c").read_text()
    c = (_KEXEC_DIR / "kexec.c").read_text()
    # GAP 1: the loader can't CRC data it never gathered -> the app CRC gate must be
    # skipped for DMEM only (gated on !g_dmem_ok), not removed outright.
    assert "!g_dmem_ok&&(out.report.magic!=ATV_BOOT_REPORT_MAGIC" in src, \
        "CRC gate must be skipped for the DMEM path only"
    # GAP 2: the DMEM initrd is high BY DESIGN -> the initrd_pa>initrd_addr_max gate
    # must likewise be DMEM-only.
    assert "!g_dmem_ok&&out.report.initrd_pa>" in src, \
        "initrd-above-max gate must be skipped for the DMEM path only"
    # GAP 3: the initrd must not land inside the kernel decompression workspace.
    # The app sizes the kernel block to the full init_size workspace (reads @0x260),
    assert "+0x260" in src and "init_size" in src, \
        "the kernel DMEM block must be sized to init_size, not just the image"
    # and the loader validates initrd/workspace disjointness (not 'by construction').
    assert "initrd_dst + initramfs_size <= kernel_dest || initrd_dst >= dest_end" in c, \
        "layout_ok must verify the initrd is disjoint from [kernel_dest, dest_end)"


def test_b322_dmem_kernel_initrd_are_e820_ram_not_reserved():
    """e820 typing must be chosen by LOAD HEIGHT, never hard-coded. Field b322 Boot B
    proved a kernel marked E820_RESERVED at 8 GiB dies pre-decompress; so a high load
    must be RAM. The b322 copy-to-low fix now lands the kernel LOW, where RESERVED is
    correct (Boot A booted that way) and this predicate evaluates to RESERVED — but the
    height-based decision must stay (defensive + single source for the 2 GiB line) so
    any high load is typed RAM, never reserved-out of memory."""
    lb = (_KEXEC_DIR / "linux_boot.c").read_text()
    # One source of truth for the DMEM line, reused by the cap and the e820 typing.
    assert lb.count("#define ATV_HIGH_MEM_LINE") == 1, "the DMEM line must be defined once"
    assert "0x80000000ULL" not in lb.split("#define ATV_HIGH_MEM_LINE", 1)[1].split("\n", 1)[1] \
        or lb.count("ATV_HIGH_MEM_LINE") >= 3, \
        "the 2 GiB line must be referenced via ATV_HIGH_MEM_LINE, not re-literalled"
    # The kernel/initrd e820 type is chosen by load height, not hard-coded RESERVED.
    assert "atv_load_is_high()" in lb, "a single high-load predicate must exist"
    assert "atv_load_type = atv_load_is_high() ? SMAP_TYPE_MEMORY : SMAP_TYPE_RESERVED" in lb, \
        "DMEM(high)->RAM, gather(low)->RESERVED, from one decision"
    # Both the kernel window and the initrd use that computed type (not a literal).
    body = lb.split("atv_load_type =", 1)[1]
    assert body.count("nix_info.image_pa,") >= 1 and "atv_load_type)" in body, \
        "the kernel window must be typed by atv_load_type"
    assert body.count("atv_load_type)") >= 2, \
        "both kernel and initrd regions must use atv_load_type"


def test_b322_dmem_copies_to_low_not_runs_high():
    """b322 COPY-TO-LOW (field: the DMEM kernel can't start at 8 GiB — clean handoff,
    kernel_in_ram=1, then pre-decompress death, twice). DMEM is only a staging buffer:
    the kernel must RUN from the low window and the copy-list copies owned-DMEM -> low
    at jump time. The loader must NOT point the kernel at the high DMEM offset, must
    feed the DMEM offsets into the copy-list with LOW dests via the shared add_copy
    helper, and the jump identity map must still reach the high copy SOURCES."""
    c = (_KEXEC_DIR / "kexec.c").read_text()
    lb = (_KEXEC_DIR / "linux_boot.c").read_text()
    bv = (_KEXEC_DIR / "boot-validation.h").read_text()
    # The kernel must run LOW, never execute at the 8 GiB DMEM offset.
    assert "kernel_dest = atv_dmem_k" not in c, \
        "the kernel must not RUN at the DMEM offset (decompressor dies at 8 GiB)"
    assert "kernel_dest = ATV_KERNEL_DEST" in c, "the DMEM kernel must run from the low window"
    # The owned DMEM blocks are copy-list SOURCES; destinations are the low layout.
    assert "add_copy(atv_dmem_k, kernel_dest" in c, "kernel: owned DMEM -> low via copy-list"
    assert "add_copy(atv_dmem_i, initrd_dst" in c, "initrd: owned DMEM -> low via copy-list"
    # One copy-list helper, reused by the firmware copy too (no duplicated blocks).
    assert "static void add_copy(" in c, "a single add_copy helper must exist"
    assert "add_copy(DM_TO_ID(firmware)" in c, "the GPU-firmware copy must reuse add_copy"
    assert "copies[copy_count].src = DM_TO_ID(firmware)" not in c, \
        "the firmware copy must not re-duplicate the copies[] block"
    # High (>=4 GiB) copy sources are accepted by the per-copy layout check.
    assert "atv_src_outside(" in c, "per-copy layout check must accept high DMEM sources"
    assert "static int atv_src_outside(" in bv, "atv_src_outside must be defined once"
    assert "address >= 0x100000000ULL || atv_valid_range(" in bv, \
        "atv_src_outside: high src is disjoint, else fall through to atv_valid_range"
    # The jump identity map must extend to the high copy SOURCES, not just the dests.
    assert "nix_info.copies[i].src + nix_info.copies[i].len" in lb, \
        "the identity map must reach the high DMEM copy sources so the trampoline can read them"


def test_b322_dmem_released_on_return_to_orbis():
    """Field test-2 root cause: a failed Baikal attempt returned to Orbis without
    freeing its DMEM, leaking ~40 MiB of owned+mapped direct memory into GoldHEN's
    long-lived host process and crashing the NEXT launch at entry. The payload must
    unmap the VAs AND release the physicals whenever it reaches done (= no jump), so a
    failed attempt self-cleans and can be relaunched from the menu with no power cycle."""
    src = (REL / "source" / "boot-payload.c").read_text()
    # A dedicated release helper exists and is called on the done (return-to-Orbis) path.
    assert "static void dmem_release(void)" in src, \
        "a dmem_release() helper must exist"
    done_pos = src.find("done:save();notice_failure();")
    assert done_pos != -1 and "dmem_release();" in src[done_pos:done_pos + 400], \
        "dmem_release() must run on the done (no-jump) path"
    # It must both unmap the VAs and free the physical reservation (not just one).
    assert "sceKernelReleaseDirectMemory" in src, \
        "the physical DMEM reservation must be released, not just unmapped"
    assert "g_dmem_kva" in src and "g_dmem_iva" in src, \
        "the mapped VAs must be retained so they can be unmapped on abort"
    # Idempotent: clears g_dmem_ok so the success path (no done reached) is unaffected
    # and a second call is a no-op.
    rel = src[src.find("static void dmem_release(void)"):]
    assert "if(!g_dmem_ok)return;" in rel and "g_dmem_ok=0;" in rel, \
        "dmem_release() must be guarded by and clear g_dmem_ok (idempotent)"
