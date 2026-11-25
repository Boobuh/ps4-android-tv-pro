#!/usr/bin/env python3
"""Raise initrd_addr_max in bzImage setup header (offset 0x2d4).

Android TV kexec places initramfs at ~0x86MB (see launcher Kexec layout). Stock
6.15 headers ship ~0x03000000 (48MB), so Linux rejects the ramdisk before init.
Neocine 5.4 PS4 Linux tolerates high initrd; 6.15 does not unless we lift the cap.
"""
from __future__ import annotations

import struct
import sys
from pathlib import Path

HDR_SIG = 0x53726448
BOOT_FLAG = 0xAA55
INITRD_ADDR_MAX_OFF = 0x2D4
INITRD_ADDR_MAX_VAL = 0x7EFFFFFF


def patch(path: Path) -> tuple[int, int]:
    data = bytearray(path.read_bytes())
    if struct.unpack_from("<H", data, 510)[0] != BOOT_FLAG:
        raise SystemExit(f"{path}: missing boot flag")
    if struct.unpack_from("<I", data, 0x202)[0] != HDR_SIG:
        raise SystemExit(f"{path}: missing setup_header signature")
    before = struct.unpack_from("<I", data, INITRD_ADDR_MAX_OFF)[0]
    if before >= INITRD_ADDR_MAX_VAL:
        return before, before
    struct.pack_into("<I", data, INITRD_ADDR_MAX_OFF, INITRD_ADDR_MAX_VAL)
    path.write_bytes(data)
    return before, INITRD_ADDR_MAX_VAL


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} <bzImage>")
    before, after = patch(Path(sys.argv[1]))
    print(f"initrd_addr_max: {before:#x} -> {after:#x}")


if __name__ == "__main__":
    main()