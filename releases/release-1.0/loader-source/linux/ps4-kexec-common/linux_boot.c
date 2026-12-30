/*
 * ps4-kexec - a kexec() implementation for Orbis OS / FreeBSD
 *
 * Copyright (C) 2015-2016 shuffle2 <godisgovernment@gmail.com>
 * Copyright (C) 2015-2016 Hector Martin "marcan" <marcan@marcan.st>
 *
 * This code is licensed to you under the 2-clause BSD license. See the LICENSE
 * file for more information.
 */

#include "linux_boot.h"
#include "types.h"
#include "string.h"
#include "x86.h"
#include "kernel.h"
#include "uart.h"
#include "acpi.h"
#include "reboot.h"
#include "boot-control.h"
#include "baikal-quiesce.h"
#include "../sb_detect.h"

#ifndef ATV_L1_PREJUMP_DRY_RUN
#define ATV_L1_PREJUMP_DRY_RUN 0
#endif
#ifndef ATV_L2_SKIP_MTRR
#define ATV_L2_SKIP_MTRR 0
#endif
#ifndef ATV_L2_SKIP_ORBIS_IDENT
#define ATV_L2_SKIP_ORBIS_IDENT 0
#endif
#ifndef ATV_L2_SKIP_PAGE0_MEMSET
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#endif

extern u8 sb_id;

void uart_write_byte(u8 b);

static u64 vram_base = 0x100000000;
// Current code assumes it's a power of two.
static u64 vram_size = 1024 * 1024;  /* 1 MB unit - value is now in MB */
static int vram_mb = 2048;  /* default 2 GB expressed in MB */

#define DM_PML4_BASE ((kern.dmap_base >> PML4SHIFT) & 0x1ff)

struct desc_ptr {
    u16 limit;
    u64 address;
} __attribute__((packed));

// For baikal
#define MSR_GS_BASE     0xc0000101 /* 64bit GS base */

struct desc_struct {
    u16 limit0;
    u16 base0;
    u16 base1: 8, type: 4, s: 1, dpl: 2, p: 1;
    u16 limit: 4, avl: 1, l: 1, d: 1, g: 1, base2: 8;
} __attribute__((packed));

typedef void (*jmp_to_linux_t)(uintptr_t copy_list, uintptr_t bootargs,
                               uintptr_t new_cr3, uintptr_t gdt_ptr,
                               uintptr_t image_pa);
extern uint8_t *jmp_to_linux;
extern size_t jmp_to_linux_size;

// FreeBSD DMAP addresses
struct linux_boot_info {
    void *linux_image;
    u64 initramfs_pa;
    size_t initramfs_size;
    struct boot_params *bp;
    char *cmd_line;
    struct atv_copy copies[ATV_MAX_COPIES + 1];
    unsigned copy_count;
    u64 image_pa;   /* b313: runtime kernel gather dest (ATV_KERNEL_DEST or relocated). */
    u64 dest_end;   /* b320: end of the kernel gather window; [image_pa,dest_end) reserved in e820. */
};
static struct linux_boot_info nix_info;

void set_nix_info(void *linux_image, struct boot_params *bp, u64 initramfs_pa,
                  size_t initramfs_size, char *cmd_line, int v,
                  const struct atv_copy *copies, unsigned copy_count,
                  u64 image_pa, u64 dest_end)
{
    nix_info.linux_image = linux_image;
    nix_info.bp = bp;
    nix_info.initramfs_pa = initramfs_pa;
    nix_info.initramfs_size = initramfs_size;
    nix_info.cmd_line = cmd_line;
    nix_info.image_pa = image_pa;
    nix_info.dest_end = dest_end;
    vram_mb = v;
    if (copy_count > ATV_MAX_COPIES) copy_count = ATV_MAX_COPIES;
    memcpy(nix_info.copies, copies, copy_count * sizeof(*copies));
    memset(&nix_info.copies[copy_count], 0, sizeof(*copies));
    nix_info.copy_count = copy_count;
}

static volatile int halted_cpus = 0;

static void bp_add_smap_entry(struct boot_params *bp, u64 addr, u64 size,
                              u32 type)
{
    uint8_t idx = bp->e820_entries;
    bp->e820_map[idx].addr = addr;
    bp->e820_map[idx].size = size;
    bp->e820_map[idx].type = type;
    bp->e820_entries++;
}

/* b322: the 2 GiB line above which a load address is Orbis direct memory (DMEM), not
 * low system RAM. SINGLE SOURCE for every DMEM/high-load decision below — the initrd
 * placement cap and the e820 typing of the kernel/initrd regions. 0x80000000 is also
 * where VRAM begins in the static map, so nothing the gather path (dest 0x06000000)
 * ever uses is at or above it. */
#define ATV_HIGH_MEM_LINE 0x80000000ULL

/* True when the kernel and/or initrd were placed in DMEM (≈8 GiB), i.e. the b322
 * DMEM-destination path, as opposed to the low gathered path (≤0x06000000+workspace). */
static inline int atv_load_is_high(void)
{
    return nix_info.image_pa >= ATV_HIGH_MEM_LINE ||
           nix_info.initramfs_pa + nix_info.initramfs_size > ATV_HIGH_MEM_LINE;
}

/* b322 DMEM-destination: the initrd placement cap. When the initrd sits above 2 GiB
 * (Orbis DMEM is ~8 GiB) the kernel must be told it may keep/relocate it anywhere in
 * the u32 range (the 64-bit source is in ext_ramdisk_image); a low known-good initrd
 * keeps the historical 0x7fffffff so its boot_params are byte-identical. Used by both
 * the staged boot_params and the low handoff copy. */
static inline u32 atv_initrd_addr_max(void)
{
    return (nix_info.initramfs_pa + nix_info.initramfs_size > ATV_HIGH_MEM_LINE)
               ? 0xffffffffU : 0x7fffffffU;
}

void prepare_boot_params(struct boot_params *bp, u8 *linux_image)
{
    memset(bp, 0, sizeof(struct boot_params));
    struct boot_params *bp_src = (struct boot_params *)linux_image;
    memcpy(&bp->hdr, &bp_src->hdr, offsetof(struct setup_header, header) +
                                   ((u8 *)&bp_src->hdr.jump)[1]);

    // These values are from fw 1.01
    bp_add_smap_entry(bp, 0x0000000000, 0x0000008000, SMAP_TYPE_MEMORY);
    bp_add_smap_entry(bp, 0x0000008000, 0x0000078000, SMAP_TYPE_RESERVED);
    bp_add_smap_entry(bp, 0x0000080000, 0x000001a000, SMAP_TYPE_MEMORY);
    bp_add_smap_entry(bp, 0x000009a000, 0x0000006000, SMAP_TYPE_RESERVED);
    bp_add_smap_entry(bp, 0x00000a0000, 0x0000020000, SMAP_TYPE_RESERVED);
    bp_add_smap_entry(bp, 0x00000e0000, 0x0000010000, SMAP_TYPE_ACPI_RECLAIM);
    bp_add_smap_entry(bp, 0x0000100000, 0x0000300000, SMAP_TYPE_MEMORY);
    bp_add_smap_entry(bp, 0x0000400000, 0x0000080000, SMAP_TYPE_RESERVED);
    bp_add_smap_entry(bp, 0x0000480000, 0x0000200000, SMAP_TYPE_MEMORY);
    bp_add_smap_entry(bp, 0x0000680000, 0x0000080000, SMAP_TYPE_RESERVED);
    bp_add_smap_entry(bp, 0x0000700000, 0x007e8e8000, SMAP_TYPE_MEMORY);
    bp_add_smap_entry(bp, 0x007efe8000, 0x0000008000, SMAP_TYPE_ACPI_NVS);
    bp_add_smap_entry(bp, 0x007eff0000, 0x0000010000, SMAP_TYPE_ACPI_RECLAIM);
    // This used to be VRAM, but we reclaim it as RAM
    bp_add_smap_entry(bp, 0x007f000000, 0x0001000000, SMAP_TYPE_MEMORY);
    bp_add_smap_entry(bp, 0x0080000000, 0x0060000000, SMAP_TYPE_RESERVED);
    bp_add_smap_entry(bp, 0x00e0000000, 0x0018000000, SMAP_TYPE_RESERVED);
    bp_add_smap_entry(bp, 0x00f8000000, 0x0004000000, SMAP_TYPE_RESERVED);
    // Instead, carve out VRAM from the beginning of high memory
    bp_add_smap_entry(bp, vram_base, vram_mb * vram_size, SMAP_TYPE_RESERVED);
    bp_add_smap_entry(bp, vram_base + vram_mb * vram_size, 0x017f000000 - vram_mb * vram_size,
                      SMAP_TYPE_MEMORY);
    /* The kernel window [image_pa,dest_end) and the initrd must appear in e820, but
     * the correct TYPE depends on where they were placed:
     *
     *  - LOW gather path (land-without-reserve, dest 0x06000000): the pages were
     *    gathered into a window the static map above calls usable RAM, so they are
     *    fenced RESERVED — an overlapping RESERVED entry wins in the kernel's e820
     *    sanitisation, and Linux's early allocator (decompressor output, boot page
     *    tables, memblock) never reuses them. The decompressed kernel runs from a
     *    decompressor-chosen usable region; only the compressed image + initrd are
     *    fenced. (Boot A, 00:58 — reached Android this way.)
     *
     *  - HIGH DMEM path (b322, ≈8 GiB OWNED direct memory): the kernel must actually
     *    execute and decompress IN PLACE at its load address (that is what the bzImage
     *    CAN_BE_LOADED_ABOVE_4G flag enables), and memblock must be able to reserve it.
     *    A kernel cannot run from, nor can memblock reserve, a region it is told is not
     *    memory. Field b322 (Boot B, 22:44): kernel+initrd marked RESERVED -> Linux
     *    died before the decompressor emitted one dmesg line (e820_kernel_ram=0), black
     *    HDMI, power-off. So on the DMEM path they are E820_RAM. The kernel self-protects
     *    its own image and the initrd (ext_ramdisk_image), so RAM is correct and safe. */
    u32 atv_load_type = atv_load_is_high() ? SMAP_TYPE_MEMORY : SMAP_TYPE_RESERVED;
    if (nix_info.dest_end > nix_info.image_pa)
        bp_add_smap_entry(bp, nix_info.image_pa,
                          nix_info.dest_end - nix_info.image_pa, atv_load_type);
    if (nix_info.initramfs_size)
        bp_add_smap_entry(bp, nix_info.initramfs_pa,
                          nix_info.initramfs_size, atv_load_type);
    /* Belt-and-suspenders: kexec initrd is always high; header may be stale. */
    bp->hdr.initrd_addr_max = atv_initrd_addr_max();
    if (bp->hdr.hardware_subarch != X86_SUBARCH_PS4)
        bp->hdr.hardware_subarch = X86_SUBARCH_PS4;
}

static void atv_u64_hex(char *dst, size_t cap, u64 v)
{
    static const char hex[] = "0123456789abcdef";
    size_t i;
    if (cap < 17)
        return;
    for (i = 0; i < 16; i++)
        dst[15 - i] = hex[v & 0xf], v >>= 4;
    dst[16] = 0;
}

static void atv_u32_dec(char *dst, size_t cap, u32 v)
{
    char tmp[12];
    size_t n = 0, i;
    if (!cap)
        return;
    if (!v) {
        dst[0] = '0';
        dst[1] = 0;
        return;
    }
    while (v && n < sizeof(tmp)) {
        tmp[n++] = (char)('0' + (v % 10));
        v /= 10;
    }
    for (i = 0; i < n && i + 1 < cap; i++)
        dst[i] = tmp[n - 1 - i];
    dst[i] = 0;
}

int atv_e820_region_is_ram(u64 addr, u64 len)
{
    struct boot_params *bp = nix_info.bp;
    u64 end;
    u8 i;

    if (!bp || !len)
        return 0;
    end = addr + len;
    for (i = 0; i < bp->e820_entries; i++) {
        const struct e820entry *e = &bp->e820_map[i];
        if (e->type != SMAP_TYPE_MEMORY)
            continue;
        if (addr >= e->addr && end <= e->addr + e->size)
            return 1;
    }
    return 0;
}

int atv_format_e820_map(char *buf, size_t cap)
{
    struct boot_params *bp = nix_info.bp;
    size_t pos = 0;
    u8 i;
    char hx[20], ty[8];

    if (!buf || cap < 32 || !bp)
        return 0;
    while (pos + 4 < cap) {
        buf[pos++] = 'v';
        buf[pos++] = 'r';
        buf[pos++] = 'a';
        buf[pos++] = 'm';
        buf[pos++] = '=';
        atv_u32_dec(ty, sizeof(ty), (u32)vram_mb);
        for (i = 0; ty[i] && pos + 1 < cap; i++)
            buf[pos++] = ty[i];
        if (pos + 1 < cap)
            buf[pos++] = '\n';
        break;
    }
    for (i = 0; i < bp->e820_entries && pos + 48 < cap; i++) {
        const struct e820entry *e = &bp->e820_map[i];
        size_t j;
        atv_u64_hex(hx, sizeof(hx), e->addr);
        for (j = 0; hx[j] && pos + 1 < cap; j++)
            buf[pos++] = hx[j];
        if (pos + 3 < cap) {
            buf[pos++] = '+';
            buf[pos++] = ' ';
        }
        atv_u64_hex(hx, sizeof(hx), e->size);
        for (j = 0; hx[j] && pos + 1 < cap; j++)
            buf[pos++] = hx[j];
        if (pos + 4 < cap) {
            buf[pos++] = ' ';
            buf[pos++] = 't';
            buf[pos++] = '=';
        }
        atv_u32_dec(ty, sizeof(ty), e->type);
        for (j = 0; ty[j] && pos + 1 < cap; j++)
            buf[pos++] = ty[j];
        if (pos + 1 < cap)
            buf[pos++] = '\n';
    }
    if (pos < cap)
        buf[pos] = 0;
    return (int)pos;
}

#define WR32(a, v) *(volatile u32 *)PA_TO_DM(a) = (v)

#define MC_VM_FB_LOCATION 0x2024
#define MC_VM_FB_OFFSET 0x2068
#define HDP_NONSURFACE_BASE 0x2c04
#define CONFIG_MEMSIZE 0x5428

static void configure_vram(void)
{
    u64 mmio_base = 0xe4800000;
    u64 fb_base = 0x0f00000000;
    u64 fb_top = fb_base + vram_mb * vram_size - 1;

    WR32(mmio_base + MC_VM_FB_LOCATION, 0);
    WR32(mmio_base + HDP_NONSURFACE_BASE, 0);

    WR32(mmio_base + MC_VM_FB_LOCATION,
         ((fb_top >> 24) << 16) | (fb_base >> 24));
    WR32(mmio_base + MC_VM_FB_OFFSET, vram_base >> 22);
    WR32(mmio_base + HDP_NONSURFACE_BASE, fb_base >> 8);
    WR32(mmio_base + CONFIG_MEMSIZE, vram_mb * vram_size >> 20);
}

/* Write CONFIG_MEMSIZE / MC_VM_FB_* so amdgpu does not see VRAM:0M (b237). */
static void baikal_gpu_configure_vram_only(void)
{
    uart_write_str("kexec: Reconfiguring VRAM...\n");
    configure_vram();
}

#if defined(ATV_MINIMAL_GPU_SDMA_RESET) && ATV_MINIMAL_GPU_SDMA_RESET
/*
 * SDMA-only halt + softreset (fail0verflow subset). b258 K1-f: No — same
 * pre-/init hang class as full G1 softreset. Keep behind flag; do not enable.
 */
static void baikal_gpu_sdma_halt_reset(void)
{
    uart_write_str("kexec: SDMA halt+softreset (b258)...\n");
    *(volatile u64 *)PA_TO_DM(0xe480d048) = 1; /* Halt SDMA0 */
    *(volatile u64 *)PA_TO_DM(0xe480d848) = 1; /* Halt SDMA1 */
    *(volatile u64 *)PA_TO_DM(0xe4800e60) |= 0x00100140; /* Softreset SDMA/GRBM */
    udelay(50);
    *(volatile u64 *)PA_TO_DM(0xe4800e60) &= ~0x00100140;
    udelay(50);
}
#endif

/* tihmstar/eeply Baikal softreset + HDMI pin defaults (ref loader). */
static void baikal_gpu_softreset(void)
{
    uart_write_str("kexec: Resetting GPU...\n");
    *(volatile u64 *)PA_TO_DM(0xe48086d8) = 0x15000000;
    *(volatile u64 *)PA_TO_DM(0xe4808234) = 0x50000000;
    *(volatile u64 *)PA_TO_DM(0xe480d048) = 1;
    *(volatile u64 *)PA_TO_DM(0xe480d848) = 1;
    *(volatile u64 *)PA_TO_DM(0xe480c300) = 0;
    *(volatile u64 *)PA_TO_DM(0xe480c1a8) &= ~0x180000;
    *(volatile u64 *)PA_TO_DM(0xe4808020) |= 0x30005;
    *(volatile u64 *)PA_TO_DM(0xe4808020) &= ~0x30005;
    *(volatile u64 *)PA_TO_DM(0xe4800e60) |= 0x00100140;
    *(volatile u64 *)PA_TO_DM(0xe4800e60) &= ~0x00100140;

    *(volatile u64 *)PA_TO_DM(0xe4805e00) = 0x154;
    *(volatile u64 *)PA_TO_DM(0xe4805e04) = 0x80000000;
    *(volatile u64 *)PA_TO_DM(0xe4805e18) = 0x154;
    *(volatile u64 *)PA_TO_DM(0xe4805e1c) = 0x80000000;
    *(volatile u64 *)PA_TO_DM(0xe4805e30) = 0x154;
    *(volatile u64 *)PA_TO_DM(0xe4805e34) = 0x80000000;
    *(volatile u64 *)PA_TO_DM(0xe4813404) = 1;
    *(volatile u64 *)PA_TO_DM(0xe481340c) = 1;
    *(volatile u64 *)PA_TO_DM(0xe4805e00) = 0x156;
    *(volatile u64 *)PA_TO_DM(0xe4805e04) = 0x185600f0;
    *(volatile u64 *)PA_TO_DM(0xe4805e18) = 0x156;
    *(volatile u64 *)PA_TO_DM(0xe4805e1c) = 0x500000f0;
    *(volatile u64 *)PA_TO_DM(0xe4805e30) = 0x156;
    *(volatile u64 *)PA_TO_DM(0xe4805e34) = 0x014510f0;
}

static void baikal_gpu_vram_reset(void)
{
    baikal_gpu_configure_vram_only();
    baikal_gpu_softreset();
}

#if !ATV_L2_SKIP_MTRR
#define IA32_MTRR_DEF_TYPE 0x2ff
#define MTRR_BASE(i) (0x200 + 2*i)
#define MTRR_MASK(i) (0x201 + 2*i)

static void setup_mtrr(void)
{
    disable_interrupts();
    u64 cr0 = cr0_read();
    cr0_write((cr0 | CR0_CD) & (~(u64)CR0_NW));
    wbinvd();
    cr3_write(cr3_read()); // TLB flush

    wrmsr(IA32_MTRR_DEF_TYPE, 0); // MTRRs disabled

    // Low memory (0GB-2GB) = WB
    wrmsr(MTRR_BASE(0), 0x0000000006);
    wrmsr(MTRR_MASK(0), 0xff80000800);
    // High memory (4GB-8GB) = WB
    wrmsr(MTRR_BASE(1), 0x0100000006);
    wrmsr(MTRR_MASK(1), 0xff00000800);
    // High memory (8GB-10GB) = WB
    wrmsr(MTRR_BASE(2), 0x0200000006);
    wrmsr(MTRR_MASK(2), 0xff80000800);
    // VRAM (4GB-4GB+vram_size) = UC
    wrmsr(MTRR_BASE(3), 0x0100000000);
    wrmsr(MTRR_MASK(3), (0xffffffffff - vram_mb * vram_size + 1) | 0x800);

    wbinvd();
    cr3_write(cr3_read()); // TLB flush
    wrmsr(IA32_MTRR_DEF_TYPE, (3<<10)); // MTRRs enabled, default uncachable
    cr0_write(cr0);
    enable_interrupts();
}
#endif

static void cleanup_interrupts(void)
{
    int i;
    disable_interrupts();

    // Reset APIC stuff (per-CPU)
    *(volatile u32 *)PA_TO_DM(0xfee00410) = 1;
    for (i = 0x320; i < 0x380; i += 0x10)
        *(volatile u32 *)PA_TO_DM(0xfee00000 + i) = 0x10000;
    for (i = 0x480; i < 0x500; i += 0x10)
        *(volatile u32 *)PA_TO_DM(0xfee00000 + i) = 0xffffffff;
    for (i = 0x500; i < 0x540; i += 0x10)
        *(volatile u32 *)PA_TO_DM(0xfee00000 + i) = 0x10000;
    *(volatile u32 *)PA_TO_DM(0xfee00410) = 0;

    // Fix the LVT offset for thresholding
    wrmsr(0x413, (1L<<24) | (1L<<52));
    wrmsr(0xc0000408, (1L<<24) | (1L<<52));
}
// For baikal
#define DEFAULT_STACK	0

#define DPL0		0x0
#define DPL3		0x3

#define BPCIE_BAR2              0xc8800000
#define BPCIE_HPET_BASE         0x109000
#define BPCIE_HPET_SIZE         0x400
// End baikal
static void cpu_quiesce_gate(void *arg)
{
    int i;

    // Ensure we can write anywhere
    cr0_write(cr0_read() & ~CR0_WP);

    // Interrupt stuff local to each CPU
    cleanup_interrupts();

#if ATV_L2_SKIP_MTRR
    /* L2 / b223: skip loader MTRR rewrite alone (still jumps). */
    uart_write_str("kexec: L2 skip setup_mtrr\n");
#else
    // We want to set up MTRRs on all CPUs
    setup_mtrr();
#endif

    if (curcpu() != 0) {
        // We're not on BSP. Try to halt.
        __sync_fetch_and_add(&halted_cpus, 1);
        cpu_stop();
    }

    uart_write_str("kexec: Waiting for secondary CPUs...\n");

    // wait for all cpus to halt
    while (!__sync_bool_compare_and_swap(&halted_cpus, 7, 7));

    uart_write_str("kexec: Secondary CPUs quiesced\n");

    /* b194/b204: stamp after halt — dual NVS+soft-RAM mirror (UART proxy). */
    atv_early_scratch_set(ATV_EARLY_SCRATCH_QUIESCE);

    u64 *pml4_base;
    u64 *pdp_base;
    /* b322 DMEM-destination: GiB of 1-GiB identity pages to map, covering image_pa
     * and the initrd (Orbis DMEM is ~8 GiB). Clamps to [4,512]; low (known-good)
     * layouts clamp to 4, leaving both identity maps byte-identical. */
    u64 atv_top = nix_info.dest_end;
    if (nix_info.initramfs_pa + nix_info.initramfs_size > atv_top)
        atv_top = nix_info.initramfs_pa + nix_info.initramfs_size;
    /* b322 COPY-TO-LOW: the trampoline copies FROM the owned DMEM sources (~8 GiB) to
     * the low destinations under THIS identity map, so it must also reach the highest
     * copy source — not just the (now low) destinations. Low gather sources are all
     * <4 GiB, so this leaves the known-good map clamped to 4 GiB (byte-identical). */
    for (unsigned i = 0; i < nix_info.copy_count; i++) {
        u64 src_end = nix_info.copies[i].src + nix_info.copies[i].len;
        if (src_end > atv_top) atv_top = src_end;
    }
    u64 atv_topgb = (atv_top >> 30) + 2;
    if (atv_topgb < 4) atv_topgb = 4;
    if (atv_topgb > 512) atv_topgb = 512;
#if ATV_L2_SKIP_ORBIS_IDENT
    /* L2 / b224: skip rewriting Orbis current-CR3 identity PDPs (still build new PTs). */
    uart_write_str("kexec: L2 skip Orbis-ident map\n");
#else
    //* Put ident mappings in current page tables
    // Should not be needed, but maybe helps for debugging?
    cr4_pge_disable();
    pml4_base = (u64 *)PA_TO_DM(cr3_read() & 0x000ffffffffff000ull);
    pdp_base = (u64 *)PA_TO_DM(*pml4_base & 0x000ffffffffff000ull);
    for (u64 i = 0; i < atv_topgb; i++) {
            pdp_base[i] = (i << 30) | PG_RW | PG_V | PG_U | PG_PS;
    }
#endif

#if ATV_L2_SKIP_PAGE0_MEMSET
    /* L2 / b225: leave page0 / EBDA bytes alone (still build new PTs @ 0x1000). */
    uart_write_str("kexec: L2 skip page0 memset\n");
#else
    // Clear (really) low mem.
    // Linux reads from here to try and access EBDA...
    // get_bios_ebda reads u16 from 0x40e
    // reserve_ebda_region reads u16 from 0x413
    // Writing zeros causes linux to default to marking
    // LOWMEM_CAP(0x9f000)-1MB(0x100000) as reserved.
    // It doesn't match the ps4 e820 map, but that seems OK.
    memset((void *)0, 0, 0x1000);
#endif

    // Create a new page table hierarchy out of the way of linux
    // Accessed via freebsd direct map
    pml4_base = (u64 *)PA_TO_DM(0x1000); // "boot loader" as per linux boot.txt
    // We only use 1Gbyte mappings. So we need 2 * 0x200 * 8 = 0x2000 bytes :|
    memset(pml4_base, 0, 512 * sizeof(u64) * 2);
    pdp_base = pml4_base + 512;
    u64 pdpe = DM_TO_ID(pdp_base) | PG_RW | PG_V | PG_U;
    pml4_base[0] = pdpe;
    // Maintain the freebsd direct map
    pml4_base[DM_PML4_BASE] = pdpe;
    /* b322 DMEM-destination: this is the map loaded into CR3 just before the lretq
     * into the kernel entry at image_pa, so it must cover image_pa and the initrd
     * (atv_topgb, computed above). */
    for (u64 i = 0; i < atv_topgb; i++) {
            pdp_base[i] = (i << 30) | PG_RW | PG_V | PG_U | PG_PS;
    }

    uart_write_str("kexec: Setting up GDT...\n");

    struct desc_ptr gdt_ptr; //for baikal desc_ptr gdt_ptr;
    struct desc_struct *desc = (struct desc_struct *)(pdp_base + 512);
    gdt_ptr.limit = sizeof(struct desc_struct) * 0x100 - 1;
    gdt_ptr.address = DM_TO_ID(desc);

    // clear
    memset(desc, 0, gdt_ptr.limit + 1);
    // Most things are ignored in 64bit mode, and we will never be in
    // 32bit/compat modes, so just setup another pure-64bit environment...
    // Linux inits it's own GDT in secondary_startup_64
    // 0x10
    desc[2].limit0 = 0xffff;
    desc[2].base0 = 0x0000;
    desc[2].base1 = 0x0000;
    desc[2].type = SEG_TYPE_CODE | SEG_TYPE_EXEC_READ;
    desc[2].s = 1;
    desc[2].dpl = 0;
    desc[2].p = 1;
    desc[2].limit = 0xf;
    desc[2].avl = 0;
    desc[2].l = 1;
    desc[2].d = 0;
    desc[2].g = 0;
    desc[2].base2 = 0x00;
    // 0x18
    desc[3].limit0 = 0xffff;
    desc[3].base0 = 0x0000;
    desc[3].base1 = 0x0000;
    desc[3].type = SEG_TYPE_DATA | SEG_TYPE_READ_WRITE;
    desc[3].s = 1;
    desc[3].dpl = 0;
    desc[3].p = 1;
    desc[3].limit = 0xf;
    desc[3].avl = 0;
    desc[3].l = 0;
    desc[3].d = 0;
    desc[3].g = 0;
    desc[3].base2 = 0x00;
    // Task segment value
    // 0x20
    desc[4].limit0 = 0x0000;
    desc[4].base0 = 0x0000;
    desc[4].base1 = 0x0000;
    desc[4].type = SEG_TYPE_TSS;
    desc[4].s = 1;
    desc[4].dpl = 0;
    desc[4].p = 1;
    desc[4].limit = 0x0;
    desc[4].avl = 0;
    desc[4].l = 0;
    desc[4].d = 0;
    desc[4].g = 0;
    desc[4].base2 = 0x00;

    uart_write_str("kexec: Relocating stub...\n");

    // Relocate the stub and jump to it
    // TODO should thunk_copy be DMAP here?
    void *thunk_copy = (void *)(gdt_ptr.address + gdt_ptr.limit + 1);
    memcpy(thunk_copy, &jmp_to_linux, jmp_to_linux_size);
    // XXX The +0x200 is for the iret stack in linux_thunk.S
    uintptr_t lowmem_pos = DM_TO_ID(thunk_copy) + jmp_to_linux_size + 0x200;

    uart_write_str("kexec: Setting up boot params...\n");

    // XXX we write into this bootargs and pass it to the kernel, but in
    // jmp_to_linux we use the bootargs from the image as input. So they
    // MUST MATCH!
    struct boot_params *bp_lo = (struct boot_params *)lowmem_pos;
    *bp_lo = *nix_info.bp;
    /* b175: memset(0, offsetof(hdr)) cleared e820_entries — do not scrub pre-hdr here.
     * b205: zero screen_info so decompress console/VGA does not poke Orbis garbage MMIO. */
    memset(&bp_lo->screen_info, 0, sizeof(bp_lo->screen_info));
    lowmem_pos += sizeof(struct boot_params);

    struct setup_header *shdr = &bp_lo->hdr;
    shdr->cmd_line_ptr = lowmem_pos;
    shdr->ramdisk_image = nix_info.initramfs_pa & 0xffffffff;
    shdr->ramdisk_size = nix_info.initramfs_size & 0xffffffff;
    bp_lo->ext_ramdisk_image = nix_info.initramfs_pa >> 32;
    bp_lo->ext_ramdisk_size = nix_info.initramfs_size >> 32;
    shdr->hardware_subarch = X86_SUBARCH_PS4;
    /* b322: the low handoff copy the kernel actually reads — same cap, one source. */
    shdr->initrd_addr_max = atv_initrd_addr_max();
    // This needs to be nonzero for the initramfs to work
    shdr->type_of_loader = 0xd0; // kexec

    strlcpy((char *)DM_TO_ID(shdr->cmd_line_ptr), nix_info.cmd_line,
        nix_info.bp->hdr.cmdline_size);
    lowmem_pos += strlen(nix_info.cmd_line) + 1;

    // The gather list the stub follows once it is on its own page tables.
    lowmem_pos = (lowmem_pos + 0xf) & ~0xfULL;
    struct atv_copy *copies_lo = (struct atv_copy *)PA_TO_DM(lowmem_pos);
    memcpy(copies_lo, nix_info.copies,
           (nix_info.copy_count + 1) * sizeof(struct atv_copy));
    lowmem_pos += (nix_info.copy_count + 1) * sizeof(struct atv_copy);

    uart_write_str("kexec: Cleaning up hardware...\n");

    kern.printf("Current sb_id: %u\n", (unsigned int)sb_id);
    kern.printf("SB_BAIKAL constant: %u\n", (unsigned int)SB_BAIKAL);

    if (sb_id == SB_BAIKAL) {
        unsigned q = ATV_BAIKAL_QUIESCE_MASK;
        /*
         * Quiesce matrix CLOSED (b200): all 8 cells No. b201 keeps mask 0 —
         * no Baikal IOMMU/MSI/GPU MMIO before jump (probe + minimal kernel).
         */
        kern.printf("kexec: Baikal quiesce cell=%u mask=0x%x (IOMMU=%d MSI=%d GPU=%d)\n",
                    (unsigned)ATV_BAIKAL_QUIESCE_CELL, q,
                    !!(q & ATV_BQ_IOMMU), !!(q & ATV_BQ_MSI), !!(q & ATV_BQ_GPU));
#if !defined(ATV_MINIMAL_BOOT) || !ATV_MINIMAL_BOOT
        if (q & ATV_BQ_IOMMU)
            *(volatile u64 *)PA_TO_DM(0xfc000018) &= ~1;

        if (q & ATV_BQ_MSI) {
            disableMSI(0xf80a00e0); /* func0 ACPI */
            disableMSI(0xf80a10e0); /* Ethernet */
            disableMSI(0xf80a20e0); /* SATA */
            disableMSI(0xf80a30e0); /* SD/MMC */
            disableMSI(0xf80a40e0); /* PCIe glue */
            disableMSI(0xf80a50e0); /* DMA */
            disableMSI(0xf80a60e0); /* DDR3/SPM */
            disableMSI(0xf80a70e0); /* xHCI */
        }

        (void)BPCIE_BAR2;
        (void)BPCIE_HPET_BASE;
        (void)BPCIE_HPET_SIZE;

        if (q & ATV_BQ_GPU)
            baikal_gpu_vram_reset();
#else
        (void)q;
        (void)BPCIE_BAR2;
        (void)BPCIE_HPET_BASE;
        (void)BPCIE_HPET_SIZE;
        /*
         * Correction 2026-12-27 (disassembly of linux-1024mb.elf kexec_1100):
         * the stock Baikal path DOES disableMSI on funcs 0-7, after IOMMU off
         * and before VRAM + GPU reset; its hook also calls wlanbt(2).
         * ATV_STOCK_BAIKAL_MSI adds the MSI step (default 0: loader unchanged).
         * The quiesce matrix that "ruled out" MSI ran on 6.15, never on K1.
         * b270: ATV_MINIMAL_STOCK_BAIKAL mirrors working linux-1024mb:
         *   IOMMU off + Reconfiguring VRAM + Resetting GPU.
         * b238 softreset-only (no IOMMU) hung; stock does both and works.
         * b239: configure_vram only (softreset off) + Orbis log clear.
         */
#if defined(ATV_MINIMAL_STOCK_BAIKAL) && ATV_MINIMAL_STOCK_BAIKAL
        uart_write_str("kexec: ATV stock-parity Baikal (IOMMU+VRAM+GPU reset, linux-1024mb)\n");
        *(volatile u64 *)PA_TO_DM(0xfc000018) &= ~1;
#if defined(ATV_STOCK_BAIKAL_MSI) && ATV_STOCK_BAIKAL_MSI
        /* Funcs 0-7: ACPI, Ethernet, SATA, SD/MMC (Wi-Fi/BT card), PCIe glue,
         * DMA, DDR3/SPM, xHCI. A loop and no log string: the bundled payload
         * must stay <= 1,024,241 B (largest proven-booting). */
        for (u64 msi = 0xf80a00e0; msi <= 0xf80a70e0; msi += 0x1000) {
            disableMSI(msi);
#if defined(ATV_STOCK_BAIKAL_DMA_OFF) && ATV_STOCK_BAIKAL_DMA_OFF
            /* Clear PCI Command bit2 (Bus Master Enable) at func-base+0x04:
             * MSI-off stops interrupts, this stops in-flight DMA engines
             * writing into the unreserved gather window post-gather (b320). */
            *(volatile u16 *)PA_TO_DM(msi - 0xdc) &= (u16)~4u;
#endif
        }
#endif
        baikal_gpu_vram_reset();
#elif defined(ATV_MINIMAL_GPU_VRAM) && ATV_MINIMAL_GPU_VRAM
#if defined(ATV_MINIMAL_GPU_SOFTRESET) && ATV_MINIMAL_GPU_SOFTRESET
        uart_write_str("kexec: ATV_MINIMAL_BOOT — IOMMU/MSI omitted; VRAM+GPU reset\n");
        baikal_gpu_vram_reset();
#else
        uart_write_str("kexec: ATV_MINIMAL_BOOT — IOMMU/MSI omitted; VRAM only (b239)\n");
        baikal_gpu_configure_vram_only();
#if defined(ATV_MINIMAL_GPU_SDMA_RESET) && ATV_MINIMAL_GPU_SDMA_RESET
        /* G2 + SDMA-only (not full G1 softreset). */
        baikal_gpu_sdma_halt_reset();
#endif
#endif
#else
        uart_write_str("kexec: ATV_MINIMAL_BOOT — Baikal IOMMU/MSI/GPU MMIO omitted\n");
#endif
#endif
    } else {
        *(volatile u64 *)PA_TO_DM(0xfc000018) &= ~1;
        kern.printf("kexec: Detected non Baikal Southbridge, disabling MSI and HPET...\n");
        for (i = 0; i < 8; i++)
            *(volatile u32 *)PA_TO_DM(0xd03c844c + i*4) = 0;

        *(volatile u64 *)PA_TO_DM(0xd0382010) = 0;
        *(volatile u64 *)PA_TO_DM(0xd0382100) = 0;
        *(volatile u64 *)PA_TO_DM(0xd0382120) = 0;
        *(volatile u64 *)PA_TO_DM(0xd0382140) = 0;
        *(volatile u64 *)PA_TO_DM(0xd0382160) = 0;

        baikal_gpu_vram_reset();
    }

    atv_early_scratch_set(ATV_EARLY_SCRATCH_PREJUMP);
    uart_write_str("kexec: About to relocate and jump to kernel\n");

#if ATV_L1_PREJUMP_DRY_RUN
    /* L1: quiesce + ATV4 done; do not cr3-switch / lretq. Try Orbis return. */
    uart_write_str("kexec: L1 dry-run skip lretq; kern_reboot\n");
    (void)thunk_copy;
    (void)copies_lo;
    (void)bp_lo;
    (void)pml4_base;
    (void)gdt_ptr;
    if (kern.kern_reboot)
        kern.kern_reboot(RB_NOSYNC);
    for (;;)
        __asm__ volatile("hlt");
#else
    ((jmp_to_linux_t)thunk_copy)(
            DM_TO_ID(copies_lo),
            DM_TO_ID(bp_lo),
            DM_TO_ID(pml4_base),
            (uintptr_t)&gdt_ptr,
            (uintptr_t)nix_info.image_pa   /* b313: physical kernel dest; thunk jumps image_pa+0x200 */
            );

    // should never reach here
    uart_write_str("kexec: unreachable (?)\n");
#endif
}

// Hook for int icc_query_nowait(u8 icc_msg[0x7f0])
int hook_icc_query_nowait(u8 *icc_msg)
{
    kern.printf("hook_icc_query_nowait called\n");

#if !defined(ATV_MINIMAL_BOOT) || !ATV_MINIMAL_BOOT || (defined(ATV_WLANBT_RESET) && ATV_WLANBT_RESET)
    /* Reset BT/WiFi before jump (re-enabled by Linux). b283: also under MINIMAL
     * on K1 5.4 (ATV_WLANBT_RESET) — without it Linux inherits Orbis's Marvell
     * 88W8897 FW ("WLAN FW already running! Skip FW dnld") and btmrvl fails
     * module_cfg_cmd(f1) → Bluetooth never starts. linux-pro's loader resets. */
    kern.wlanbt(0x2);
#else
    /* b234 wlanbt-under-MINIMAL → same 15s hard as b232/b233 (L4 No).
     * Soft baseline remains b227 (wlanbt skipped under MINIMAL). */
#endif

    /* ACPI fix is required for the Linux boot contract — keep even in minimal. */
    fix_acpi_tables((void*)PA_TO_DM(0xe0000), 0xe0000);
    kern.printf("ACPI tables fixed\n");

    /* Transition to BSP and halt other cpus. smp_no_rendevous_barrier is nullsub
     * but treated specially by smp_rendezvous; we never return from the gate. */
    kern.smp_rendezvous(kern.smp_no_rendevous_barrier,
                        cpu_quiesce_gate,
                        kern.smp_no_rendevous_barrier, NULL);

    kern.printf("hook_icc_query_nowait: unreachable (?)\n");
    return 0;
}
