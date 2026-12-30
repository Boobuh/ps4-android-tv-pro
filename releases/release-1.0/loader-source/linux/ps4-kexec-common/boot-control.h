#ifndef ATV_BOOT_CONTROL_H
#define ATV_BOOT_CONTROL_H
/* Private protocol on syscall 153. A NULL image distinguishes control calls
 * from preparation. No control operation requests shutdown. */
#define ATV_BOOT_QUERY  0x41545601ULL
#define ATV_BOOT_ARM    0x41545602ULL
#define ATV_BOOT_CANCEL 0x41545603ULL
#define ATV_BOOT_E820_DUMP 0x41545604ULL
/* b192: copy prior-boot early scratch word (ramoops PA) then clear it. */
#define ATV_BOOT_SCRATCH_DUMP 0x41545605ULL
#define ATV_BOOT_REPORT_MAGIC 0x41545631U
/*
 * b204: soft-reboot scratch is a UART substitute (no physical UART).
 * Primary: ACPI NVS / ramoops @ 0x7efe8000 (b192+). Console b203 still saw
 * unknown_nonzero after soft path — NVS may be wiped on Orbis return.
 * Mirror: e820 type-1 soft RAM @ 0x7f000000 + structured slot @ +0x10.
 */
#define ATV_EARLY_SCRATCH_PA        0x7efe8000ULL
#define ATV_EARLY_SCRATCH_PA_MIRROR 0x7f000000ULL
#define ATV_EARLY_SCRATCH_PA_META   0x7efe8010ULL /* magic, stamp, prev, count */
#define ATV_EARLY_SCRATCH_MAGIC     0x41545653U   /* 'ATVS' */
#define ATV_EARLY_SCRATCH_QUIESCE 0x41545630U /* 'ATV0' — BSP after secondary CPUs halted */
#define ATV_EARLY_SCRATCH_THUNK   0x41545631U /* 'ATV1' — linux_thunk before lretq */
#define ATV_EARLY_SCRATCH_EXTRACT 0x41545632U /* 'ATV2' — extract_kernel entered */
#define ATV_EARLY_SCRATCH_START   0x41545633U /* 'ATV3' — x86_64_start_kernel */
#define ATV_EARLY_SCRATCH_PREJUMP 0x41545634U /* 'ATV4' — HW cleanup done, about to jump */
#define ATV_EARLY_SCRATCH_DECOMP  0x41545635U /* 'ATV5' — __decompress returned OK */
#define ATV_EARLY_SCRATCH_ENTRY   0x41545636U /* 'ATV6' — about to enter decompressed kernel */
/*
 * b320 diag: battery-backed CMOS NVRAM checkpoint — SURVIVES a hard-power hold
 * (unlike the NVS/soft-RAM scratch above, which b203/b204 saw wiped on Orbis
 * return). Legacy RTC/CMOS index/data ports 0x70/0x71; index bit7=1 keeps NMI
 * disabled during the access. Cells 0x40/0x41 are general-purpose battery RAM.
 *   idx 0x40 = magic 0xA5  (present => CMOS survived the power cut)
 *   idx 0x41 = last stage  (0x30 QUIESCE, 0x31 THUNK/at-lretq)
 * Read-back localises a pre-/init freeze: 0x31 => reached the jump (kernel-side
 * death); 0x30 => loader hung before lretq; no magic => CMOS not retained => UART.
 */
#define ATV_CMOS_IDX_MAGIC     0xC0  /* CMOS cell 0x40, NMI-disable bit set */
#define ATV_CMOS_IDX_STAGE     0xC1  /* CMOS cell 0x41, NMI-disable bit set */
#define ATV_CMOS_MAGIC         0xA5
#define ATV_CMOS_STAGE_QUIESCE 0x30
#define ATV_CMOS_STAGE_THUNK   0x31
/* L1 flag: set via build-kexec EXTRA_CFLAGS / source/build-id.h — not here (avoids -Wmacro-redefined). */
#ifdef PA_TO_DM
static inline void atv_early_scratch_set(unsigned stamp)
{
	volatile unsigned *meta = (volatile unsigned *)PA_TO_DM(ATV_EARLY_SCRATCH_PA_META);
	unsigned prev = *(volatile unsigned *)PA_TO_DM(ATV_EARLY_SCRATCH_PA);
	*(volatile unsigned *)PA_TO_DM(ATV_EARLY_SCRATCH_PA) = stamp;
	*(volatile unsigned *)PA_TO_DM(ATV_EARLY_SCRATCH_PA_MIRROR) = stamp;
	meta[0] = ATV_EARLY_SCRATCH_MAGIC;
	meta[2] = prev;
	meta[1] = stamp;
	meta[3] = meta[3] + 1;
}
#endif
struct atv_boot_report {
    unsigned int magic, state; /* 0 empty, 1 prepared, 2 armed */
    unsigned long long image_pa, image_bytes, initrd_pa, initrd_bytes;
    unsigned long long params_pa, cmdline_pa, hook_address, hook_target;
    unsigned int image_crc32, initrd_crc32, firmware_bytes, e820_entries;
    /* Memory diagnostics, filled in even when preparation fails. old_method:
     * 0 not checked, 1 the old single kernel block was free, 2 it was not
     * free without waiting. */
    unsigned int kernel_pieces, initrd_pieces, smallest_piece, old_method;
    /* v2: FTP-visible kexec diag (no UART). report_version 0/1 = legacy 104-byte report. */
    unsigned int report_version;
    unsigned int vram_mb;
    unsigned int initrd_addr_max;
    unsigned int packed_vram_arg;
    unsigned long long dest_end;
    unsigned char layout_ok;
    unsigned char gpu_gladius;
    /* reserved_diag[0]: kernel image in SMAP_TYPE_MEMORY; [1]: initrd region */
    unsigned char reserved_diag[2];
};
_Static_assert(sizeof(struct atv_boot_report) == 136, "boot report ABI");
#endif
