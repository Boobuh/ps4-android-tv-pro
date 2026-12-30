/*
 * ps4-kexec - a kexec() implementation for Orbis OS / FreeBSD
 *
 * Copyright (C) 2015-2016 shuffle2 <godisgovernment@gmail.com>
 * Copyright (C) 2015-2016 Hector Martin "marcan" <marcan@marcan.st>
 *
 * This code is licensed to you under the 2-clause BSD license. See the LICENSE
 * file for more information.
 */

#include "kernel.h"
#include "linux_boot.h"
#include "x86.h"
#include "kexec.h"
#include "firmware.h"
#include "string.h"
#include "acpi.h"
#include "../sb_detect.h"
#include "crc32.h"
#include "boot-control.h"
#include "boot-validation.h"

#ifndef ATV_SKIP_GPU_FW
#define ATV_SKIP_GPU_FW 0
#endif
#ifndef ATV_SKIP_GPU_FREQ
#define ATV_SKIP_GPU_FREQ 0
#endif
#ifndef ATV_ORBIS_GPU_CLEAR
#define ATV_ORBIS_GPU_CLEAR 0
#endif
#ifndef ATV_ORBIS_GPU_HALT
#define ATV_ORBIS_GPU_HALT 0
#endif

#if ATV_ORBIS_GPU_CLEAR
/*
 * Banned (b261 K1-h): softreset bits in Orbis → pre-/init hang (G1/K1-f class).
 * Kept compiled-out for ban documentation; do not enable.
 */
static void atv_orbis_gpu_clear_dirty(void)
{
    kern.printf("ATV kexec: Orbis-side GPU clear (pre-quiesce)\n");
    *(volatile u64 *)PA_TO_DM(0xe480c300) = 0; /* Halt RLC */
    *(volatile u64 *)PA_TO_DM(0xe48086d8) = 0x15000000; /* Halt CP */
    *(volatile u64 *)PA_TO_DM(0xe4808234) = 0x50000000; /* Halt MEC */
    *(volatile u64 *)PA_TO_DM(0xe480d048) = 1; /* Halt SDMA0 */
    *(volatile u64 *)PA_TO_DM(0xe480d848) = 1; /* Halt SDMA1 */
    *(volatile u64 *)PA_TO_DM(0xe4808020) |= 0x10003;
    udelay(50);
    *(volatile u64 *)PA_TO_DM(0xe4808020) &= ~0x10003;
    udelay(50);
    *(volatile u64 *)PA_TO_DM(0xe4800e60) |= 0x00100140;
    udelay(50);
    *(volatile u64 *)PA_TO_DM(0xe4800e60) &= ~0x00100140;
    udelay(50);
}
#endif

#if ATV_ORBIS_GPU_HALT
/*
 * K1-i: halt engines only while Orbis alive — NO softreset (0x8020 / 0xe60).
 * Softreset in Orbis (K1-h) and quiesce (G1/K1-f) both hang pre-/init.
 * Quiesce stays G2 configure_vram only (b239 anchor).
 */
static void atv_orbis_gpu_halt_engines(void)
{
    kern.printf("ATV kexec: Orbis-side GPU halt-only (no softreset)\n");
    *(volatile u64 *)PA_TO_DM(0xe480c300) = 0; /* Halt RLC */
    *(volatile u64 *)PA_TO_DM(0xe48086d8) = 0x15000000; /* Halt CP */
    *(volatile u64 *)PA_TO_DM(0xe4808234) = 0x50000000; /* Halt MEC */
    *(volatile u64 *)PA_TO_DM(0xe480d048) = 1; /* Halt SDMA0 */
    *(volatile u64 *)PA_TO_DM(0xe480d848) = 1; /* Halt SDMA1 */
    udelay(50);
}
#endif

u8 sb_id = 0;

static int k_copyin(const void *uaddr, void *kaddr, size_t len)
{
    if (!uaddr || !kaddr)
        return EFAULT;
    memcpy(kaddr, uaddr, len);
    return 0;
}

static int k_copyinstr(const void *uaddr, void *kaddr, size_t len, size_t *done)
{
    const char *ustr = (const char*)uaddr;
    char *kstr = (char*)kaddr;
    size_t ret;
    if (!uaddr || !kaddr)
        return EFAULT;
    ret = strlcpy(kstr, ustr, len);
    if (ret >= len) {
        if (done)
            *done = len;
        return ENAMETOOLONG;
    } else {
        if (done)
            *done = ret + 1;
    }
    return 0;
}

static int k_copyout(const void *kaddr, void *uaddr, size_t len)
{
    if (!uaddr || !kaddr)
        return EFAULT;
    memcpy(uaddr, kaddr, len);
    return 0;
}

#define KEXEC_VRAM_MASK 0xFFFFu
#define KEXEC_FW_MASK   0xFFFu
#define KEXEC_SB_MASK   0xFu

static u16 kexec_get_vram_mb(int packed)
{
    return (u16)((u32)packed & KEXEC_VRAM_MASK);
}

static u16 kexec_get_fw_ver(int packed)
{
    // Shift past VRAM, then mask for 12 bits
    return (u16)(((u32)packed >> 16) & KEXEC_FW_MASK);
}

static u8 kexec_get_sb_id(int packed)
{
    // Shift to the very end for the 4-bit SB ID
    return (u8)(((u32)packed >> 28) & KEXEC_SB_MASK);
}

static const char* kexec_get_sb_name(u8 id)
{
    switch (id) {
        case SB_AEOLIA:  return "Aeolia";
        case SB_BELIZE:  return "Belize";
        case SB_BAIKAL:  return "Baikal";
        case SB_BELIZE2: return "Belize2";
        default:         return "Unknown Southbridge";
    }
}

static void kexec_print_banner(u16 fw_ver, u16 vram_mb, u8 sb_id)
{
    kern.printf("====\n");
    kern.printf("PS4 Linux AIO\n");
    if (fw_ver) {
        kern.printf("FW %u.%02u (%u)\n",
            (unsigned int)(fw_ver / 100),
            (unsigned int)(fw_ver % 100),
            (unsigned int)fw_ver);
    } else {
        kern.printf("FW unknown\n");
    }
    kern.printf("VRAM %u MB\n", (unsigned int)vram_mb);
    kern.printf("SB %s\n", kexec_get_sb_name(sb_id));
    kern.printf("====\n");
}

static struct atv_boot_report prepared;

/* Staging: the kernel and initramfs are copied in as pieces of up to 2 MiB
 * wherever Orbis has free memory, and the transition stub gathers them into
 * place. Window 0 sits above the gathered layout, window 1 below it. */
#define ATV_PIECE_MAX (2u << 20)
#define ATV_PIECE_MIN (64u << 10)
static struct atv_copy copies[ATV_MAX_COPIES];
static unsigned copy_count, smallest_piece;
static u64 stage_low[2], stage_high[2];

static void *alloc_whole(size_t bytes)
{
    for (unsigned w = 0; w < 2; w++) {
        void *p = kernel_alloc_contig_in(bytes, stage_low[w], stage_high[w], 3, 0, 0);
        if (p) return p;
    }
    kern.printf("ATV alloc fail %zu\n", bytes);
    return NULL;
}

static void *alloc_piece(size_t want, size_t *got)
{
    size_t size = want < ATV_PIECE_MAX ? want : ATV_PIECE_MAX;
    for (;;) {
        for (unsigned w = 0; w < 2; w++) {
            void *p = kernel_alloc_contig_in(size, stage_low[w], stage_high[w], 1, 0, 0);
            if (p) { *got = size; return p; }
        }
        if (size <= ATV_PIECE_MIN) return NULL;
        size = size / 2 > ATV_PIECE_MIN ? size / 2 : ATV_PIECE_MIN;
    }
}

typedef int (*copyin_t)(const void *uaddr, void *kaddr, size_t len);

static int stage(copyin_t copyin, const u8 *user, size_t bytes, u64 dst,
                 u32 *crc, const char *what)
{
    size_t done = 0;
    unsigned first = copy_count;
    while (done < bytes) {
        size_t got;
        void *piece = copy_count < ATV_MAX_COPIES ?
            alloc_piece(bytes - done, &got) : NULL;
        if (!piece) {
            kern.printf("ATV stage %s fail %zu/%zu %up\n",
                        what, done, bytes, copy_count - first);
            return ENOMEM;
        }
        int err = copyin(user + done, piece, got);
        if (err) return err;
        *crc = crc32(*crc, piece, got);
        if (!smallest_piece || got < smallest_piece) smallest_piece = got;
        copies[copy_count].src = DM_TO_ID(piece);
        copies[copy_count].dst = dst + done;
        copies[copy_count].len = got;
        kern.printf("ATV %s p%u %zu@%llx\n", what,
                    copy_count - first, got, copies[copy_count].src);
        copy_count++;
        done += got;
    }
    kern.printf("ATV staged %s %zu %up\n",
                what, bytes, copy_count - first);
    if (what[0] == 'k') prepared.kernel_pieces = copy_count - first;
    else prepared.initrd_pieces = copy_count - first;
    return 0;
}


static void cancel_preparation(void)
{
    kernel_free_all_contig();
    copy_count = 0;
    memset(&prepared, 0, sizeof(prepared));
}

static int boot_control(void *td, struct sys_kexec_args *uap)
{
    if (uap->image_size == ATV_BOOT_QUERY) {
        if (uap->initramfs_size != sizeof(prepared)) return EINVAL;
        return td ? kern.copyout(&prepared, uap->initramfs, sizeof(prepared)) :
                    k_copyout(&prepared, uap->initramfs, sizeof(prepared));
    }
    if (uap->image_size == ATV_BOOT_E820_DUMP) {
        char stack[2048];
        size_t want;
        int n;
        if (prepared.state < 1 || !uap->initramfs || uap->initramfs_size < 32)
            return EINVAL;
        n = atv_format_e820_map(stack, sizeof(stack));
        if (n <= 0)
            return EINVAL;
        want = (size_t)n + 1;
        if (want > uap->initramfs_size)
            want = uap->initramfs_size;
        stack[want - 1] = 0;
        return td ? kern.copyout(stack, uap->initramfs, want) :
                    k_copyout(stack, uap->initramfs, want);
    }
    if (uap->image_size == ATV_BOOT_SCRATCH_DUMP) {
        char stack[256], hx[12], hx2[12];
        const char *decode, *p, *src;
        size_t pos = 0, want;
        volatile u32 *meta = (volatile u32 *)PA_TO_DM(ATV_EARLY_SCRATCH_PA_META);
        u32 primary = *(volatile u32 *)PA_TO_DM(ATV_EARLY_SCRATCH_PA);
        u32 mirror = *(volatile u32 *)PA_TO_DM(ATV_EARLY_SCRATCH_PA_MIRROR);
        u32 meta_stamp = (meta[0] == ATV_EARLY_SCRATCH_MAGIC) ? meta[1] : 0;
        u32 scratch = primary;
        if (!uap->initramfs || uap->initramfs_size < 32)
            return EINVAL;
        /* Prefer a known ATV* from any surviving slot (b204 multi-mirror). */
        {
            u32 cands[3] = { primary, mirror, meta_stamp };
            int ci;
            for (ci = 0; ci < 3; ci++) {
                u32 c = cands[ci];
                if (c == ATV_EARLY_SCRATCH_QUIESCE || c == ATV_EARLY_SCRATCH_THUNK ||
                    c == ATV_EARLY_SCRATCH_EXTRACT || c == ATV_EARLY_SCRATCH_START ||
                    c == ATV_EARLY_SCRATCH_PREJUMP || c == ATV_EARLY_SCRATCH_DECOMP ||
                    c == ATV_EARLY_SCRATCH_ENTRY) {
                    scratch = c;
                    break;
                }
            }
        }
        /* b320 diag: read the battery-backed CMOS checkpoint (survives hard
         * power, unlike the RAM scratch above), then re-enable NMI (idx bit7=0). */
        outb(0x70, ATV_CMOS_IDX_MAGIC); u8 cmos_magic = inb(0x71);
        outb(0x70, ATV_CMOS_IDX_STAGE); u8 cmos_stage = inb(0x71);
        outb(0x70, 0x0d); (void)inb(0x71);
        /* CMOS magic present => it survived the hard power; trust its stage over
         * the (wiped) RAM scratch so the decode below reflects the real stage. */
        if (cmos_magic == ATV_CMOS_MAGIC)
            scratch = cmos_stage == ATV_CMOS_STAGE_THUNK ? ATV_EARLY_SCRATCH_THUNK :
                      cmos_stage == ATV_CMOS_STAGE_QUIESCE ? ATV_EARLY_SCRATCH_QUIESCE :
                      scratch;
        *(volatile u32 *)PA_TO_DM(ATV_EARLY_SCRATCH_PA) = 0;
        *(volatile u32 *)PA_TO_DM(ATV_EARLY_SCRATCH_PA_MIRROR) = 0;
        meta[0] = meta[1] = meta[2] = meta[3] = 0;
        /* Compact tokens (payload ceiling): ATV0=after_cpus_halted QUIESCE,
         * ATV1=thunk_before_jump(at lretq), ATV2=extract_kernel, ATV3=start_kernel,
         * ATV4=hw_cleanup_prejump, ATV5=decompress_ok, ATV6=enter_decompressed,
         * unk=nonzero(hard-power/nvs-wipe), 0=zero. */
        decode = scratch == ATV_EARLY_SCRATCH_QUIESCE ? "ATV0" :
                 scratch == ATV_EARLY_SCRATCH_THUNK ? "ATV1" :
                 scratch == ATV_EARLY_SCRATCH_EXTRACT ? "ATV2" :
                 scratch == ATV_EARLY_SCRATCH_START ? "ATV3" :
                 scratch == ATV_EARLY_SCRATCH_PREJUMP ? "ATV4" :
                 scratch == ATV_EARLY_SCRATCH_DECOMP ? "ATV5" :
                 scratch == ATV_EARLY_SCRATCH_ENTRY ? "ATV6" :
                 scratch ? "unk" : "0";
        {
            static const char *hexd = "0123456789abcdef";
            unsigned v = scratch, v2 = mirror;
            int i;
            for (i = 0; i < 8; i++)
                hx[7 - i] = hexd[v & 15], v >>= 4;
            hx[8] = 0;
            for (i = 0; i < 8; i++)
                hx2[7 - i] = hexd[v2 & 15], v2 >>= 4;
            hx2[8] = 0;
        }
        for (p = "scratch=0x"; *p && pos + 1 < sizeof(stack); p++)
            stack[pos++] = *p;
        for (p = hx; *p && pos + 1 < sizeof(stack); p++)
            stack[pos++] = *p;
        for (p = " mirror=0x"; *p && pos + 1 < sizeof(stack); p++)
            stack[pos++] = *p;
        for (p = hx2; *p && pos + 1 < sizeof(stack); p++)
            stack[pos++] = *p;
        for (p = "\ndecode="; *p && pos + 1 < sizeof(stack); p++)
            stack[pos++] = *p;
        for (p = decode; *p && pos + 1 < sizeof(stack); p++)
            stack[pos++] = *p;
        src = "\nnote=scratch=CMOS(survives hard power) when ATV0/ATV1\n";
        for (p = src; *p && pos + 1 < sizeof(stack); p++)
            stack[pos++] = *p;
        stack[pos] = 0;
        want = pos + 1;
        if (want > uap->initramfs_size)
            want = uap->initramfs_size;
        stack[want - 1] = 0;
        return td ? kern.copyout(stack, uap->initramfs, want) :
                    k_copyout(stack, uap->initramfs, want);
    }
    if (uap->image_size == ATV_BOOT_CANCEL) {
        if (prepared.state == 2) return EINVAL;
        cancel_preparation();
        return 0;
    }
    if (uap->image_size != ATV_BOOT_ARM || prepared.state != 1) return EINVAL;
    /* No display teardown, allocation, or network operation after this call. */
    if (!kernel_hook_install(hook_icc_query_nowait, kern.icc_query_nowait))
        return EINVAL;
    prepared.state = 2;
    kern.printf("ATV hook ok\n");
    return 0;
}

int sys_kexec(void *td, struct sys_kexec_args *uap)
{
    if (!uap->image) return boot_control(td, uap);
    if (prepared.state || uap->image_size < sizeof(struct boot_params) ||
        uap->image_size > 128 * 1024 * 1024 || !uap->initramfs ||
        !uap->initramfs_size || uap->initramfs_size > 128 * 1024 * 1024)
        return EINVAL;
    int err = 0;
    size_t initramfs_size = uap->initramfs_size;
    void *image = NULL;
    void *firmware = NULL;
    size_t firmware_size = 0;
    struct boot_params *bp = NULL;
    size_t cmd_line_maxlen = 0;
    char *cmd_line = NULL;
    u16 vram_mb = kexec_get_vram_mb(uap->vram_gb);
    u16 fw_ver = kexec_get_fw_ver(uap->vram_gb);
    sb_id = kexec_get_sb_id(uap->vram_gb);

    int (*copyin)(const void *uaddr, void *kaddr, size_t len) = td ? kern.copyin : k_copyin;
    int (*copyinstr)(const void *uaddr, void *kaddr, size_t len, size_t *done) = td ? kern.copyinstr : k_copyinstr;

    struct setup_header header;
    err = copyin((u8 *)uap->image + offsetof(struct boot_params, hdr),
                 &header, sizeof(header));
    if (err) return err;
    /* bzImage post-patch should be 0x7effffff; tolerate stale headers read from assets. */
    if (header.initrd_addr_max < 0x7effffffU)
        header.initrd_addr_max = 0x7effffffU;
    u64 initrd_dst, dest_end, allocation_high;
    if (!atv_valid_header(&header, uap->image_size))
        return EINVAL;
    /* b168: prefer high initrd after kernel workspace (ps4-linux / neocine on Pro).
     * Low @ 0x01800000 was for stale initrd_addr_max; header is 0x7fffffff now.
     * b232: ATV_SKIP_GPU_FW omits FW_CPIO prepend (neocine init already has edid). */
    size_t fw_budget = ATV_SKIP_GPU_FW ? 0 : (size_t)FW_CPIO_SIZE;
    if (atv_boot_layout(&header, uap->initramfs_size + fw_budget,
                        &initrd_dst, &dest_end, &allocation_high))
        kern.printf("ATV hi initrd %#llx e %#llx\n",
                    (unsigned long long)initrd_dst,
                    (unsigned long long)dest_end);
    else if (atv_boot_layout_low_initrd(&header, uap->initramfs_size + fw_budget,
                                        &initrd_dst, &dest_end, &allocation_high))
        kern.printf("ATV lo initrd %#llx ws %#llx\n",
                    (unsigned long long)initrd_dst,
                    (unsigned long long)dest_end);
    else {
        kern.printf("ATV no layout fits\n");
        return EINVAL;
    }
    stage_low[0] = (dest_end + 0x3fff) & ~0x3fffULL;
    stage_high[0] = allocation_high;
    stage_low[1] = ATV_STAGE_FLOOR;
    stage_high[1] = ATV_KERNEL_DEST;
    copy_count = 0;
    smallest_piece = 0;
    prepared.kernel_pieces = prepared.initrd_pieces = 0;
    prepared.smallest_piece = 0;

    // Diagnostic only: would the pre-1.1 loader's single kernel block have
    // been available? Taken from the same window it used, then released
    // straight away so staging sees the same memory.
    int probe = kernel_probe_contig(uap->image_size,
            (ATV_KERNEL_DEST + header.init_size + 0x3fff) & ~0x3fffULL,
            allocation_high);
    prepared.old_method = probe ? 1 : 2;
    kern.printf("ATV old1.1 %zu B %s\n", uap->image_size,
                probe ? "free" : "nofit12");
    kern.printf("ATV lay k=%llx i=%llx e=%llx s=%llx..%llx,%llx..%llx\n",
                ATV_KERNEL_DEST, initrd_dst, dest_end, stage_low[0], stage_high[0],
                stage_low[1], stage_high[1]);

    /* b310/b312: reserve the gather destination [ATV_KERNEL_DEST, dest_end) up front.
     * The transition stub copies the kernel there after Orbis is gone; if Orbis still
     * owns live pages in that range the gather clobbers them and Linux dies before /init
     * (the "no free block" deaths). A whole-window request can only land at
     * ATV_KERNEL_DEST. b312: reserve it NON-BLOCKING (nowait=1, M_NOWAIT), not M_WAITOK.
     * That fixed low window is normally held WIRED by Orbis, which reclaim can never free,
     * so M_WAITOK did not "let a busy console boot" — it stalled the launcher at ~1 fps
     * for ~30 s (2 tries x ~15 s) and then failed anyway (b311 field report 2026-12-29:
     * "stuck on stage 4, 1 fps, not frozen"). M_NOWAIT succeeds instantly on a clean boot
     * (the window is free) and fails instantly on a dirty one, so the launcher paints the
     * reason and stays, with no stall. Held through to the jump (freed only on cleanup).
     * b313: when 0x6000000 is NOT free we no longer refuse outright — we relocate the
     * destination to a free aligned block and shift the layout (see just below). */
    u64 dest_span = dest_end - ATV_KERNEL_DEST;
    u64 kernel_dest = ATV_KERNEL_DEST;
    int high_layout = (initrd_dst >= ATV_KERNEL_DEST);
    /* b318d: set when the kernel and initrd are reserved as two SEPARATE blocks
     * (the decouple fallback), with initrd_span the initrd block's size. */
    int decoupled = 0;
    u64 initrd_span = high_layout ? (dest_end - initrd_dst) : 0;
    u64 kernel_span = high_layout ? (initrd_dst - ATV_KERNEL_DEST) : dest_span;
    /* First try the historical 0x6000000 window: when it is free the boot is
     * byte-identical to pre-b313 (no relocation, no shift). */
    void *dest_hold = kernel_alloc_contig_in(dest_span, ATV_KERNEL_DEST, dest_end, 2, 1, 0);
    if (!dest_hold && high_layout) {
        /* b313 "allocate where it is actually free": 0x6000000 is occupied
         * (common even on a clean boot — GoldHEN, its BinLoader host and the
         * Android TV app pin low memory, and reclaim cannot free WIRED pages).
         * Reserve the gather destination anywhere it fits instead: a
         * kernel_alignment-aligned block of the SAME span in usable low RAM,
         * and relocate the whole layout there by a fixed shift. The gather
         * (linux_thunk.S) and the long-mode entry jump are address-agnostic
         * once image_pa is threaded through, and every staged piece is
         * reserved-disjoint from this block, so the copy never overlaps a
         * destination it has not yet read. Only the high-initrd layout (the
         * one bzImage-baikal uses) relocates; the low-initrd fallback keeps its
         * pre-b313 behaviour. kernel_alignment is >=2 MiB, which also keeps the
         * shifted (2 MiB-aligned) initrd address 2 MiB-aligned. bzImage-baikal
         * needs ~50 MiB contiguous, 16 MiB-aligned (init_size 38.5 MiB + initrd).
         *
         * b316 (fixes the b313/b315 stage-4 stall and its ETIMEDOUT=60 field
         * failure, AND b314's refuse-too-often): align the relocated block to the
         * kernel's REAL minimum, 2 MiB. bzImage-baikal has min_alignment = 2^21
         * and relocatable_kernel=1, so it legally runs at ANY 2 MiB-aligned
         * physical address; 16 MiB was kernel_alignment, merely the *preferred*
         * value, ~8x stricter than required and the reason M_NOWAIT found no block
         * on a dirty console (same ~50 MiB contiguity, 1/8 as many legal start
         * positions). A 50 MiB run that may begin on any 2 MiB boundary is far
         * more likely to already be free.
         *
         * M_NOWAIT ONLY — NEVER M_WAITOK. On this Orbis a 50 MiB M_WAITOK contig
         * does NOT give up quickly: it blocks on page reclaim that never completes
         * until a kernel watchdog fires ETIMEDOUT (field "code 60", b315) or it
         * simply sits at payload stage 4 (b313). The earlier "bounded ~15 s" note
         * was from a tiny wired-window alloc and does not hold at 50 MiB. So if no
         * 2 MiB-aligned block is instantly free we refuse fast (b312 paint-and-stay,
         * rc below) — control ALWAYS returns to Orbis, the screen never stalls and
         * no timeout can fire. A console so fragmented that no 50 MiB run exists
         * anywhere still needs a cold power-off; the loader cannot conjure
         * contiguous RAM that is not there without blocking, so it never tries. */
        u64 align = header.min_alignment && header.min_alignment < 64
                        ? (1ULL << header.min_alignment) : 0x200000ULL;
        if (align < 0x200000ULL) align = 0x200000ULL;
        dest_hold = kernel_alloc_contig_in(dest_span, ATV_KERNEL_DEST,
                                           allocation_high, 3, 1, align);
        if (dest_hold) {
            kernel_dest = DM_TO_ID(dest_hold);
            u64 shift = kernel_dest - ATV_KERNEL_DEST;
            initrd_dst += shift;
            dest_end += shift;
        }
    }
    /* b318 "clean it first": if no 2 MiB-aligned ~50 MiB run is free anywhere
     * (the residual code-12, now seen even on a cold boot because GoldHEN + the
     * BinLoader host + the Android TV app pin enough low RAM that no run is free),
     * actively RECLAIM one and retry. BOUNDED and M_NOWAIT only: each
     * kernel_reclaim_contig() returns after a bounded relocation pass (it is NOT
     * the M_WAITOK reclaim that blocks until the code-60 watchdog), and the retry
     * reservation is still non-blocking, so the worst case is the same instant
     * refuse below, never a stall. This is Android's substitute for the stock
     * linux loader's VRAM/GPU-reset cleanup, which frees a big contiguous region
     * for free (ATV_MINIMAL_STOCK_BAIKAL=1 reached Android boot animation on the
     * 5.4 kernel at b280; the quiesce-matrix "No" verdicts b190-b239 were 6.15-only).
     * Reclaiming system RAM directly is the no-device-cleanup alternative. Inert (and
     * logged "unavailable") on a kernel that does not export vm_page_reclaim_contig.
     * COMPILED OUT by default (ATV_ENABLE_RECLAIM 0): without a kern_off for the symbol
     * it can only ever log "unavailable", and the payload size budget (~640 B headroom)
     * has no room for dead code — the decouple fallback below is the active code-12 fix.
     * Define ATV_ENABLE_RECLAIM=1 once a real kern_off_vm_page_reclaim_contig exists. */
#ifndef ATV_ENABLE_RECLAIM
#define ATV_ENABLE_RECLAIM 0
#endif
#if ATV_ENABLE_RECLAIM
    if (!dest_hold && high_layout) {
        u64 ralign = header.min_alignment && header.min_alignment < 64
                         ? (1ULL << header.min_alignment) : 0x200000ULL;
        if (ralign < 0x200000ULL) ralign = 0x200000ULL;
        for (unsigned r = 0; r < 4u && !dest_hold; r++) {
            int freed = kernel_reclaim_contig(dest_span, ATV_KERNEL_DEST,
                                              allocation_high, ralign);
            kern.printf("ATV reclaim %u/4: %s\n", r + 1,
                        !kern.vm_page_reclaim_contig ? "unavailable"
                            : (freed ? "freed a run" : "no run yet"));
            if (!kern.vm_page_reclaim_contig) break;
            dest_hold = kernel_alloc_contig_in(dest_span, ATV_KERNEL_DEST,
                                               allocation_high, 3, 1, ralign);
            if (dest_hold) {
                kernel_dest = DM_TO_ID(dest_hold);
                u64 shift = kernel_dest - ATV_KERNEL_DEST;
                initrd_dst += shift;
                dest_end += shift;
            }
        }
    }
#endif
    /* b318d DECOUPLE fallback: still no single ~50 MiB run even after relocation
     * and reclaim. Split the one block in two — the kernel (init_size workspace,
     * relocatable so it may sit at ANY 2 MiB base) and the initrd (initrd_size,
     * must stay < initrd_addr_max) each get their OWN 2 MiB-aligned block. Two
     * smaller runs (~38.5 MiB + ~10 MiB) are far likelier BOTH free than one
     * 50 MiB run on a fragmented Orbis — this is the real attack on code 12. The
     * gather already copies each staged piece to its own absolute dst (copy_list),
     * and the kernel is staged to kernel_dest while the initrd is staged to
     * initrd_dst, so decoupling needs only two separate reservations here; the
     * entry jump uses image_pa = kernel_dest and boot_params ramdisk = initrd_dst.
     * M_NOWAIT only (never blocks); if either block is missing we free and fall
     * through to the refuse below. High (coupled) layout only. */
    if (!dest_hold && high_layout) {
        u64 dalign = header.min_alignment && header.min_alignment < 64
                         ? (1ULL << header.min_alignment) : 0x200000ULL;
        if (dalign < 0x200000ULL) dalign = 0x200000ULL;
        void *k_hold = kernel_alloc_contig_in(kernel_span, ATV_KERNEL_DEST,
                                              allocation_high, 3, 1, dalign);
        void *i_hold = k_hold ? kernel_alloc_contig_in(initrd_span, ATV_KERNEL_DEST,
                                              allocation_high, 3, 1, dalign) : NULL;
        if (k_hold && i_hold) {
            kernel_dest = DM_TO_ID(k_hold);
            initrd_dst  = DM_TO_ID(i_hold);
            dest_end    = kernel_dest + kernel_span;  /* validation span = kernel block */
            dest_hold   = k_hold;                     /* non-NULL: skip the refuse path */
            decoupled   = 1;
            kern.printf("ATV decpl k@%llx i@%llx\n",
                        (unsigned long long)kernel_dest, (unsigned long long)initrd_dst);
        } else if (k_hold) {
            kernel_free_contig(k_hold, kernel_span);
        }
    }
    /* kernel_dest != 0x6000000 here means the b313 relocation, b318 reclaim or b318d decouple fired. */
    kern.printf("ATV dest %llx..%llx %s%s\n", kernel_dest, dest_end,
                dest_hold ? "held" : "nofit", decoupled ? " dc" : "");
#ifndef ATV_LAND_WITHOUT_RESERVE
#define ATV_LAND_WITHOUT_RESERVE 0
#endif
    if (!dest_hold && !probe) {
#if ATV_LAND_WITHOUT_RESERVE
        /* Port of the stock ps4-linux-loader's behaviour: land the kernel at a
         * FIXED window after quiesce, never asking Orbis to RESERVE it. The stock
         * loader (which boots dirty every time) quiesces, resets VRAM/GPU, and
         * writes the kernel to a fixed physical address with no OS reservation; we
         * do the same here. When no reservation is free (the dirty-console code 12)
         * keep the historical ATV_KERNEL_DEST window — no relocation / decouple
         * fired, so kernel_dest is already ATV_KERNEL_DEST — and proceed.
         *
         * Safe WITHOUT a reservation because:
         *   1. Every staged source is confined to stage_low/stage_high[0,1], which
         *      both EXCLUDE [ATV_KERNEL_DEST, dest_end) (stage_high[1]=ATV_KERNEL_DEST,
         *      stage_low[0]=dest_end), so the gather never reads a source it has
         *      already overwritten.
         *   2. The loader's own control structures (page tables @0x1000,
         *      GDT/thunk/boot_params/copy-list @~0x3000) all sit below
         *      ATV_STAGE_FLOOR (0x1000000) << ATV_KERNEL_DEST (0x6000000).
         *   3. After the secondary-CPU quiesce Orbis is dead; the dest window can
         *      hold only abandoned Orbis pages, never anything the handoff needs.
         *   4. The atv_valid_range layout check below PROVES 1+2 and fails with
         *      EINVAL (not a corrupt boot) if any piece lands inside the window.
         * This is the SAME no-reservation gather the probe-success path already
         * takes (and boots); the flag only drops the extra refusal when the
         * pre-1.1 probe window is also occupied. */
        (void)kernel_dest;  /* no log string: payload at the 1,024,241 B ceiling (rodata counts x20) */
#else
        /* No free block and the destination is not free: arming would gather onto live
         * memory and freeze before /init. Refuse here (instantly, no stall) so the runner
         * returns to Orbis with a notice (rc 12), not a frozen or 1-fps screen; a full
         * power-off clears the fragmentation. */
        kern.printf("ATV refuse\n");
        err = ENOMEM;
        goto cleanup;
#endif
    }

    kern.printf("sys_kexec invoked\n");
    kexec_print_banner(fw_ver, vram_mb, sb_id);
    kern.printf("sys_kexec %p %zu %p %zu %s\n", uap->image,
        uap->image_size, uap->initramfs, uap->initramfs_size, uap->cmd_line);

    // Look up our shutdown hook point
    void *icc_query_nowait = kern.icc_query_nowait;
    if (!icc_query_nowait) {
        err = ENOENT;
        goto cleanup;
    }


#if ATV_SKIP_GPU_FREQ
    /* b233: leave Orbis GPU clocks alone (Pro set_gpu_freq/pstate/vddnp). */
    kern.printf("SKIP GPU freq\n");
#else
    // Set gpu frequencies and pstate
    //                      FAT&SLIM / PRO
    if (kern.gpu_devid_is_9924()){
        // PS4 PRO
        kern.set_gpu_freq(1, 853); //673 //853
        kern.set_gpu_freq(2, 711); //610 //711
        kern.set_gpu_freq(4, 911); //800 //911
        kern.set_gpu_freq(5, 800); //711 //800
        kern.set_gpu_freq(6, 984); //711 //984

        kern.set_cu_power_gate(0x24);
    }else{
        // PS4 FAT/SLIM
        kern.set_pstate(3);
        kern.set_gpu_freq(0, 800); //800 //800
        kern.set_gpu_freq(1, 673); //673 //853
        kern.set_gpu_freq(2, 609); //610 //711
        kern.set_gpu_freq(4, 800); //800 //911
        kern.set_gpu_freq(5, 711); //711 //800
        kern.set_gpu_freq(6, 711); //711 //984

        kern.set_cu_power_gate(0x12);
    }
    // Both PRO & FAT/SLIM
    kern.set_pstate(3);
    kern.set_gpu_freq(0, 800); //800 //800
    kern.set_gpu_freq(3, 800); //800 //800
    kern.set_gpu_freq(7, 673); //673 //673
    kern.update_vddnp(0x12);
#endif

#if ATV_ORBIS_GPU_CLEAR
    atv_orbis_gpu_clear_dirty();
#elif ATV_ORBIS_GPU_HALT
    /* Halt-only dirty-GPU nudge (no softreset). Quiesce stays G2-only. */
    atv_orbis_gpu_halt_engines();
#endif

    // Copy in the kernel's setup sectors whole (boot params are built from
    // them), then stage its protected-mode code in pieces bound for
    // ATV_KERNEL_DEST.
    size_t setup_bytes = ((size_t)header.setup_sects + 1) * 512;
    u32 image_crc = 0, initrd_crc = 0;
    image = alloc_whole(setup_bytes);
    if (!image) {
        kern.printf("Failed to allocate image\n");
        err = ENOMEM;
        goto cleanup;
    }
    err = copyin(uap->image, image, setup_bytes);
    if (err) {
        kern.printf("Failed to copy in image\n");
        goto cleanup;
    }

    if (!atv_valid_header(&((struct boot_params *)image)->hdr, uap->image_size) ||
        ((struct boot_params *)image)->hdr.init_size != header.init_size ||
        ((struct boot_params *)image)->hdr.setup_sects != header.setup_sects ||
        uap->image_size - setup_bytes > header.init_size) {
        kern.printf("ATV bad hdr\n");
        err = EINVAL;
        goto cleanup;
    }
    image_crc = crc32(0, image, setup_bytes);
    err = stage(copyin, (const u8 *)uap->image + setup_bytes,
                uap->image_size - setup_bytes, kernel_dest, &image_crc,
                "kernel");
    if (err) goto cleanup;

#if ATV_SKIP_GPU_FW
    /* b232: do not prepend Orbis-extracted Gladius FW cpio (R2 neocine A/B). */
    kern.printf("ATV kexec: SKIP GPU FW prepend (b232)\n");
    firmware_size = 0;
    (void)firmware;
    err = stage(copyin, uap->initramfs, initramfs_size, initrd_dst, &initrd_crc,
                "initramfs");
    if (err) goto cleanup;
#else
    // The GPU firmware archive goes first in the initramfs, followed by the
    // initramfs from the launcher.
    firmware = alloc_whole(FW_CPIO_SIZE);
    if (!firmware) {
        kern.printf("Failed to allocate initramfs\n");
        err = ENOMEM;
        goto cleanup;
    }

    err = firmware_extract(((u8*)firmware));
    if (err <= 0 || err > FW_CPIO_SIZE) {
        kern.printf("GPU fw fail\n");
        err = EINVAL;
        goto cleanup;
    } else {
        firmware_size = err;
    }
    copies[copy_count].src = DM_TO_ID(firmware);
    copies[copy_count].dst = initrd_dst;
    copies[copy_count].len = firmware_size;
    copy_count++;

    err = stage(copyin, uap->initramfs, initramfs_size,
                initrd_dst + firmware_size, &initrd_crc, "initramfs");
    if (err) goto cleanup;
    initramfs_size += firmware_size;
#endif

    // Copy in cmdline
    cmd_line_maxlen = ((struct boot_params *)image)->hdr.cmdline_size + 1;
    cmd_line = alloc_whole(cmd_line_maxlen);
    if (!cmd_line) {
        kern.printf("Failed to allocate cmdline\n");
        err = ENOMEM;
        goto cleanup;
    }
    err = copyinstr(uap->cmd_line, cmd_line, cmd_line_maxlen, NULL);
    if (err) {
        kern.printf("Failed to copy in cmdline\n");
        goto cleanup;
    }
    cmd_line[cmd_line_maxlen - 1] = 0;

    kern.printf("kexec k=%zu i=%zu(%zu)@%llx c=%s\n",
                uap->image_size, initramfs_size, uap->initramfs_size,
                initrd_dst, cmd_line);

    // Allocate our boot params
    bp = alloc_whole(sizeof(*bp));
    if (!bp) {
        kern.printf("Failed to allocate bp\n");
        err = ENOMEM;
        goto cleanup;
    }

    // Initialize bp
    // TODO should probably do this from cpu_quiesce_gate, then bp doesn't
    // need to be allocated here, just placed directly into low mem
    set_nix_info(image, bp, initrd_dst, initramfs_size, cmd_line, (int)vram_mb,
                 copies, copy_count, kernel_dest);

    prepare_boot_params(bp, image);
    kern.printf("ATV vram=%u e820=%u imax=%#x idst=%#llx\n",
        (unsigned int)vram_mb, (unsigned int)bp->e820_entries,
        bp->hdr.initrd_addr_max, (unsigned long long)initrd_dst);
    if (kern.gpu_devid_is_9924 && kern.gpu_devid_is_9924())
        kern.printf("ATV kexec: Gladius/Pro GPU path (devid 9924)\n");
    else
        kern.printf("ATV kexec: non-9924 GPU path (Slim/Liverpool class)\n");

    // No staged buffer may sit inside the gathered layout.
    u64 workspace = dest_end - kernel_dest;
    int layout_ok = atv_valid_range(DM_TO_ID(image), setup_bytes, kernel_dest, workspace) &&
        atv_valid_range(DM_TO_ID(bp), sizeof(*bp), kernel_dest, workspace) &&
        atv_valid_range(DM_TO_ID(cmd_line), cmd_line_maxlen, kernel_dest, workspace) &&
        (decoupled
             /* initrd sits in its own reserved block [initrd_dst, +initrd_span);
              * it is disjoint from the kernel block by construction and sized to
              * hold the FW+initramfs (initramfs_size <= initrd_span). */
             ? (initramfs_size <= initrd_span)
             : (initrd_dst >= kernel_dest
                 ? initrd_dst + initramfs_size <= dest_end
                 : initrd_dst + initramfs_size <= kernel_dest));
    for (unsigned i = 0; layout_ok && i < copy_count; i++) {
        layout_ok = atv_valid_range(copies[i].src, copies[i].len, kernel_dest, workspace);
        /* When decoupled, no staged source may overlap the separate initrd block either. */
        if (layout_ok && decoupled)
            layout_ok = atv_valid_range(copies[i].src, copies[i].len, initrd_dst, initrd_span);
    }
    if (!layout_ok) {
        kern.printf("ATV bad layout\n");
        err = EINVAL;
        goto cleanup;
    }
    prepared.report_version = 2;
    prepared.vram_mb = (unsigned int)vram_mb;
    prepared.initrd_addr_max = bp->hdr.initrd_addr_max;
    prepared.packed_vram_arg = (unsigned int)uap->vram_gb;
    prepared.dest_end = dest_end;
    prepared.layout_ok = layout_ok ? 1 : 0;
    prepared.gpu_gladius = (kern.gpu_devid_is_9924 && kern.gpu_devid_is_9924()) ? 1 : 0;
    prepared.reserved_diag[0] =
        atv_e820_region_is_ram(kernel_dest, uap->image_size) ? 1 : 0;
    prepared.reserved_diag[1] =
        atv_e820_region_is_ram(initrd_dst, initramfs_size) ? 1 : 0;
    prepared.magic = ATV_BOOT_REPORT_MAGIC;
    prepared.state = 1;
    prepared.image_pa = kernel_dest;
    prepared.image_bytes = uap->image_size;
    prepared.initrd_pa = initrd_dst;
    prepared.initrd_bytes = initramfs_size;
    prepared.params_pa = DM_TO_ID(bp);
    prepared.cmdline_pa = DM_TO_ID(cmd_line);
    prepared.hook_address = (uintptr_t)icc_query_nowait;
    prepared.hook_target = (uintptr_t)hook_icc_query_nowait;
    prepared.image_crc32 = image_crc;
    prepared.initrd_crc32 = initrd_crc;
    prepared.firmware_bytes = firmware_size;
    prepared.e820_entries = bp->e820_entries;
    prepared.smallest_piece = smallest_piece;
    kern.printf("ATV prepared no hook\n");
    return 0;

cleanup:
    prepared.smallest_piece = smallest_piece;
    kernel_free_all_contig();
    copy_count = 0;
    return err;

}

int kexec_init(void *_early_printf, sys_kexec_t *sys_kexec_ptr)
{
    int rv = 0;

    // potentially needed to write early_printf
    u64 flags = intr_disable();
    u64 wp = write_protect_disable();

    if (kernel_init(_early_printf) < 0) {
        rv = -1;
        goto cleanup;
    }

    kern.printf("sys_kexec #%d\n", SYS_KEXEC);
    kernel_syscall_install(SYS_KEXEC, sys_kexec, SYS_KEXEC_NARGS);
    kern.printf("kexec_init ok\n");

    if (sys_kexec_ptr)
        *sys_kexec_ptr = sys_kexec;

cleanup:
    write_protect_restore(wp);
    if (kern.sched_unpin && wp & CR0_WP) {
        // If we're returning to a state with WP enabled, assume the caller
        // wants the thread unpinned. Else the caller is expected to
        // call kern.sched_unpin() manually.
        kern.sched_unpin();
    }
    intr_restore(flags);
    return rv;
}
