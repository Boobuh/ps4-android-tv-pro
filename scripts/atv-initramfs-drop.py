#!/usr/bin/env python3
"""Remove dead entries from build/android-tv-assets/initramfs.cpio.xz (e.g. 6.15
modules that cannot load on the K1 5.4 kernel) to make room under the initramfs
size ceiling (docs/BAIKAL-WHAT-WORKS.md). Recompresses with the exact settings of
repack-runtime.py and updates runtime-inputs.json.  usage: atv-initramfs-drop.py PREFIX...
"""
import hashlib
import json
import lzma
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ASSET = ROOT / "build" / "android-tv-assets" / "initramfs.cpio.xz"
INPUTS = ROOT / "releases" / "release-1.0" / "runtime-inputs.json"


def main(prefixes):
    raw = lzma.decompress(ASSET.read_bytes())
    out, i, dropped = bytearray(), 0, []
    while raw[i:i + 6] in (b"070701", b"070702"):
        h = raw[i:i + 110]
        fsz, nsz = int(h[54:62], 16), int(h[94:102], 16)
        name = raw[i + 110:i + 110 + nsz - 1].decode()
        j = (i + 110 + nsz + 3) & ~3
        end = (j + fsz + 3) & ~3
        if name != "TRAILER!!!" and any(name == p or name.startswith(p.rstrip("/") + "/") for p in prefixes):
            dropped.append(name)
        else:
            out += raw[i:end]
        i = end
        if name == "TRAILER!!!":
            break
    data = lzma.compress(bytes(out), format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32,
                         filters=[{"id": lzma.FILTER_X86}, {"id": lzma.FILTER_LZMA2, "dict_size": 8 * 1024 * 1024, "preset": 6}])
    ASSET.write_bytes(data)
    inp = json.loads(INPUTS.read_text())
    inp["initramfs_sha256"] = hashlib.sha256(data).hexdigest()
    inp["initramfs_bytes"] = len(data)
    if "expanded_bytes" in inp:
        inp["expanded_bytes"] = len(out)
        inp["expanded_sha256"] = hashlib.sha256(bytes(out)).hexdigest()
    INPUTS.write_text(json.dumps(inp, indent=2) + "\n")
    print("dropped:", *dropped, sep="\n  ")
    print(f"initramfs now {len(data)} B (expanded {len(out)} B)")


if __name__ == "__main__":
    main(sys.argv[1:] or ["lib/modules/6.15.4-androidtv-ps4-aeolia"])
