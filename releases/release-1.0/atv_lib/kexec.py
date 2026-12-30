"""Kexec build cache, firmware defines, and confirmed-hash policy."""
from __future__ import annotations

import hashlib
import json
import os
import re
from pathlib import Path


def loader_source_fingerprint(loader_root: Path) -> dict[str, str]:
    return {
        str(p.relative_to(loader_root)): hashlib.sha256(p.read_bytes()).hexdigest()
        for p in sorted(loader_root.rglob("*"))
        if p.is_file()
    }


def parse_magic_defines(magic_h_text: str) -> list[str]:
    defines = re.findall(
        r"^#(?:if|elif) defined\s+(PS4_\d+_\d+)|^#ifdef\s+(PS4_\d+_\d+)",
        magic_h_text,
        re.MULTILINE,
    )
    names = [a or b for a, b in defines]
    if len(names) != len(set(names)):
        raise ValueError("duplicate firmware defines in magic.h")
    return names


def fw_code_from_define(define: str) -> int:
    major, minor = define.split("_")[1:]
    return int(major) * 100 + int(minor)


# The single source of truth for which loader toggles reach the kexec compiler
# is source/build-id.h: every `#define ATV_x {0|1}  /* loader-cflag */` line.
# build-kexec.py parses them here and nothing else lists them, so a new flag is
# plumbed by adding one marked #define -- no second list to keep in sync.
LOADER_CFLAG_MARKER = "loader-cflag"
_LOADER_CFLAG_RE = re.compile(
    r"^\s*#define\s+(ATV_\w+)\s+([01])\b[^\n]*" + re.escape(LOADER_CFLAG_MARKER)
)


def loader_cflags_from_build_id(build_id_text: str) -> dict[str, str]:
    """Return {ATV_FLAG: '0'|'1'} for every loader toggle in build-id.h.

    A loader toggle is a ``#define ATV_x {0|1}`` whose line carries the
    ``loader-cflag`` marker comment. This is the one list of loader flags:
    build-kexec.py turns each into ``-DATV_x=<value>`` for the cross-compile and
    uses the same dict as the rebuild cache key, so build-id.h alone decides
    both which flags exist and their values. Insertion order follows the file.
    """
    flags: dict[str, str] = {}
    for line in build_id_text.splitlines():
        m = _LOADER_CFLAG_RE.match(line)
        if m:
            name, value = m.group(1), m.group(2)
            if name in flags and flags[name] != value:
                raise ValueError(f"conflicting loader-cflag value for {name}")
            flags[name] = value
    if not flags:
        raise ValueError("no loader-cflag markers found in build-id.h")
    return flags


def try_kexec_cache(
    out_dir: Path,
    loader_root: Path,
    *,
    env: dict[str, str] | None = None,
) -> bool:
    env = env if env is not None else os.environ
    stamp = out_dir / "kexec-build.json"
    header = out_dir / "kexec-images.h"
    if env.get("ATV_KEXEC_FORCE") == "1":
        return False
    if not stamp.is_file() or not header.is_file():
        return False
    try:
        old = json.loads(stamp.read_text())
    except json.JSONDecodeError:
        return False
    return old.get("source_sha256") == loader_source_fingerprint(loader_root)


def kexec_confirmed_check(
    fw: int,
    blob: bytes,
    confirmed: dict[int, str],
    *,
    env: dict[str, str] | None = None,
) -> None:
    """Raise AssertionError on strict mismatch; otherwise caller may log warnings."""
    env = env if env is not None else os.environ
    if fw not in confirmed:
        return
    got = hashlib.sha256(blob).hexdigest()
    pinned = confirmed[fw]
    if got == pinned:
        return
    strict = (
        env.get("ATV_KEXEC_STRICT_CONFIRMED") == "1"
        and env.get("ATV_KEXEC_RELAX_CONFIRMED") != "1"
    )
    if strict:
        raise AssertionError(fw)
    # Non-strict: no exception (update CONFIRMED pin when loader changes deliberately)


def per_fw_cache_hit(
    directory: Path,
    src_sig: str,
    *,
    env: dict[str, str] | None = None,
) -> bool:
    env = env if env is not None else os.environ
    marker = directory / ".source_stamp"
    bin_out = directory / "kexec.bin"
    if env.get("ATV_KEXEC_FORCE_FW"):
        return False
    if not marker.is_file() or not bin_out.is_file():
        return False
    return marker.read_text() == src_sig


def build_kexec_manifest(
    images: list[tuple[int, bytes]],
    loader_root: Path,
    upstream_lines: list[str],
    confirmed: dict[int, str],
) -> dict:
    return {
        "upstream": upstream_lines,
        "images": {
            str(fw): {
                "bytes": len(blob),
                "sha256": hashlib.sha256(blob).hexdigest(),
                "console_confirmed": fw in confirmed,
            }
            for fw, blob in images
        },
        "source_sha256": loader_source_fingerprint(loader_root),
    }


def render_kexec_images_h(images: list[tuple[int, bytes]]) -> str:
    data = b"".join(blob for _, blob in images)
    rows = [",".join(f"0x{b:02x}" for b in data[i : i + 16]) for i in range(0, len(data), 16)]
    table = []
    offset = 0
    for fw, blob in images:
        table.append(f"{{{fw},{offset},{len(blob)}}}")
        offset += len(blob)
    return (
        "struct atv_kexec_image{unsigned short firmware;unsigned int offset,bytes;};\n"
        f"#define ATV_KEXEC_MAX_BYTES {max(len(b) for _, b in images)}\n"
        + "static const struct atv_kexec_image atv_kexec_images[]={"
        + ",".join(table)
        + "};\n"
        + "static const unsigned char atv_kexec_data[]={\n"
        + ",\n".join(rows)
        + "\n};\n"
    )