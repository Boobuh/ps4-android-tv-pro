"""Regression tests for the b313-b316 kexec gather-destination RELOCATION.

Each test encodes a failure that cost console boots this session; see
docs/BAIKAL-BOOT-EXPERIMENT-LOG.md (rows b313-b316) and graph-discoveries.json.

The relocation lets the loader gather the Linux kernel somewhere other than the
wired 0x6000000 window when that is occupied. The invariants below are what make
it boot (b316) instead of hang (b313/b315) or refuse-too-often (b314):

  * the gather-destination reserve is M_NOWAIT only - an M_WAITOK reserve of the
    ~50 MiB run blocks on reclaim that never completes -> stage-4 stall and a
    field ETIMEDOUT ("code 60"); it must never come back;
  * the relocated block is aligned to the kernel's real min_alignment (2 MiB for
    bzImage-baikal), not the 8x-stricter kernel_alignment (16 MiB) that made a
    free run too rare to find (b314 rc 12);
  * the whole layout shifts together, by a non-negative shift;
  * the long-mode entry jumps at the RUNTIME image_pa (r8)+0x200, not a hardcoded
    0x6000200, and image_pa is threaded all the way through.
"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KEXEC_DIR = ROOT / "releases" / "release-1.0" / "loader-source" / "linux" / "ps4-kexec-common"
KEXEC_C = KEXEC_DIR / "kexec.c"
THUNK_S = KEXEC_DIR / "linux_thunk.S"
LINUX_BOOT_C = KEXEC_DIR / "linux_boot.c"
LINUX_BOOT_H = KEXEC_DIR / "linux_boot.h"
CONTIG_H = KEXEC_DIR / "contiguous-allocation.h"
DISCOVERIES = ROOT / "docs" / "graph-discoveries.json"

MAC_RE = re.compile(r"\b([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b")


def _dest_hold_calls(src: str) -> list[list[str]]:
    """Positional args of every `dest_hold = kernel_alloc_contig_in(...)` call.

    Signature: kernel_alloc_contig_in(size, low, high, tries, nowait, align).
    """
    out = []
    for args in re.findall(r"dest_hold\s*=\s*kernel_alloc_contig_in\(([^;]*)\)", src):
        out.append([a.strip() for a in args.split(",")])
    return out


def test_gather_dest_reserve_is_mnowait_only():
    # b313/b315: an M_WAITOK reserve of the ~50 MiB gather destination blocks on
    # page reclaim that never finishes -> stage-4 stall; a kernel watchdog then
    # returns ETIMEDOUT (field "code 60"). Every dest_hold reserve must be
    # NON-blocking (nowait=1, the 5th positional arg).
    calls = _dest_hold_calls(KEXEC_C.read_text())
    assert calls, "no dest_hold reservation found in kexec.c"
    for parts in calls:
        assert len(parts) == 6, f"unexpected kernel_alloc_contig_in arity: {parts}"
        assert parts[4] == "1", f"gather-dest reserve must be M_NOWAIT (nowait=1): {parts}"


def test_no_mwaitok_compaction_fallback_returns():
    # b315's M_WAITOK compaction fallback (nowait=0) was removed in b316 because it
    # hung. Guard against it being reintroduced for the gather destination.
    src = KEXEC_C.read_text()
    block = src[src.index("u64 dest_span"):src.index("ATV refuse doomed launch")]
    for parts in _dest_hold_calls(block):
        assert parts[4] != "0", f"gather-dest reserve must not use M_WAITOK (nowait=0): {parts}"


def test_relocation_aligns_to_min_alignment_not_kernel_alignment():
    # b314: aligning the relocated dest to kernel_alignment (16 MiB) made a free
    # ~50 MiB run 8x rarer -> rc 12 on a dirty console. b316 aligns to the kernel's
    # real min_alignment (2 MiB for bzImage-baikal), with a 2 MiB floor and a
    # 1ULL<<min_alignment undefined-behaviour guard.
    src = KEXEC_C.read_text()
    m = re.search(r"u64 align\s*=\s*(.*?);", src, re.DOTALL)
    assert m, "align computation not found in kexec.c"
    expr = m.group(1)
    assert "header.min_alignment" in expr, "relocation must align to min_alignment"
    assert "kernel_alignment" not in expr, "relocation must NOT align to kernel_alignment (b314 bug)"
    assert "< 64" in expr, "must guard 1ULL << min_alignment against undefined behaviour"
    tail = src[m.start():m.start() + 300]
    assert "0x200000" in tail, "must enforce a 2 MiB alignment floor"


def test_relocation_shifts_whole_layout_by_one_nonnegative_shift():
    # The relocated dest must move initrd_dst AND dest_end by the same shift, and
    # shift = kernel_dest - ATV_KERNEL_DEST can never underflow because the alloc
    # low bound IS ATV_KERNEL_DEST (so kernel_dest >= ATV_KERNEL_DEST).
    src = KEXEC_C.read_text()
    assert "u64 shift = kernel_dest - ATV_KERNEL_DEST;" in src
    assert "initrd_dst += shift;" in src
    assert "dest_end += shift;" in src
    assert re.search(
        r"dest_hold\s*=\s*kernel_alloc_contig_in\(dest_span,\s*ATV_KERNEL_DEST,\s*allocation_high",
        src,
    ), "relocation alloc low bound must be ATV_KERNEL_DEST (keeps shift >= 0)"


def test_no_free_block_refuses_fast_and_never_blocks():
    # b312/b316: when no block is free the loader must refuse (ENOMEM) and return
    # control to Orbis, not wait - so the screen never stalls and no timeout fires.
    src = KEXEC_C.read_text()
    assert "err = ENOMEM;" in src
    assert "ATV refuse doomed launch" in src


def test_thunk_jumps_to_runtime_image_pa_not_hardcoded():
    # b313: the long-mode entry must jump at image_pa (r8) + 0x200, not the old
    # hardcoded 0x6000200, or a relocated kernel jumps into the wrong place.
    s = THUNK_S.read_text()
    assert "lea r14, [r8 + 0x200]" in s, "thunk must jump at r8 (image_pa) + 0x200"
    assert "0x6000200" not in s, "thunk must not hardcode the old 0x6000200 entry"


def test_image_pa_threaded_through_boot_info():
    # image_pa must flow kexec.c -> set_nix_info/nix_info -> jmp_to_linux 5th arg.
    c = LINUX_BOOT_C.read_text()
    assert "nix_info.image_pa = image_pa;" in c
    assert "u64 image_pa;" in c
    h = LINUX_BOOT_H.read_text()
    assert "image_pa" in h, "set_nix_info prototype must carry image_pa"


def test_contig_helper_has_nowait_and_align_params():
    # The one allocator (single source) must expose the nowait and align knobs the
    # relocation relies on; align defaults to a sane value when zero.
    h = CONTIG_H.read_text()
    assert "kernel_alloc_contig_in(size_t size, vm_paddr_t low, vm_paddr_t high," in h
    assert "unsigned tries, int nowait, u64 align" in h
    assert "if (!align) align = 0x4000;" in h


def test_graph_discoveries_has_no_raw_bt_addresses():
    # A finding once pasted raw BT MAC addresses; the commit classifier blocked it.
    # Findings must stay masked (<bt-addr>), never a raw colon-separated hex MAC.
    assert not MAC_RE.search(DISCOVERIES.read_text()), (
        "graph-discoveries.json must not contain raw BT/MAC addresses - mask them"
    )
