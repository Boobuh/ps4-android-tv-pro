/* Keep ownership of the original kernel VA. The Linux boot code receives a
 * DMAP alias, but kmem_free must receive the allocation's original VA/size.
 * Boot buffers remain owned until shutdown or explicit failure cleanup.
 *
 * The kernel image and initramfs are staged in pieces rather than as two
 * large contiguous blocks: a busy or Pro console often has no single free
 * run of 10+ MiB in low memory, but always has plenty of smaller ones. The
 * transition stub gathers the pieces into place once Orbis is gone.
 */
#define ATV_BOOT_SLOTS 192
struct boot_allocation { void *alias; vm_offset_t original; size_t bytes; };
static struct boot_allocation boot_allocations[ATV_BOOT_SLOTS];
static vm_paddr_t boot_low, boot_high;

int kernel_set_allocation_range(vm_paddr_t low, vm_paddr_t high)
{
    if (!low || high <= low) return 0;
    for (unsigned slot = 0; slot < ATV_BOOT_SLOTS; slot++)
        if (boot_allocations[slot].alias) return 0;
    boot_low = low;
    boot_high = high;
    return 1;
}

/* nowait=0: block (M_WAITOK) and let Orbis reclaim contiguous memory (the normal
 * staging path). nowait=1: NON-BLOCKING (M_NOWAIT) — a miss returns at once instead
 * of stalling ~15 s per try. b312 uses nowait=1 to reserve the gather destination
 * [ATV_KERNEL_DEST, dest_end): that fixed low window is normally held WIRED by Orbis,
 * which reclaim can NEVER free, so M_WAITOK there did not "let a busy console boot" —
 * it only froze the launcher at ~1 fps for ~30 s (2 tries) and then failed anyway
 * (b311 field report 2026-12-29: "stuck on stage 4, 1 fps, not frozen"). On a clean
 * boot the window IS free and M_NOWAIT succeeds instantly, exactly as M_WAITOK did, so
 * the clean-boot path is unchanged. The reserved block is kept (as any alloc here is). */
void *kernel_alloc_contig_in(size_t size, vm_paddr_t low, vm_paddr_t high,
                             unsigned tries, int nowait, u64 align)
{
    unsigned slot;
    if (!align) align = 0x4000;
    for (slot = 0; slot < ATV_BOOT_SLOTS; slot++)
        if (!boot_allocations[slot].alias) break;
    if (!size || slot == ATV_BOOT_SLOTS || high <= low || size > high - low)
        return NULL;

    for (unsigned attempt = 1; attempt <= tries; attempt++) {
        vm_offset_t raw = kern.kmem_alloc_contig(*kern.kernel_map, size,
                M_ZERO | (nowait ? M_NOWAIT : M_WAITOK), low, high, align, 0,
                VM_MEMATTR_DEFAULT);
        if (!raw) continue;
        vm_paddr_t physical = kern.pmap_extract(kern.kernel_pmap_store, raw);
        if (physical < low || physical >= high ||
            size > high - physical) {
            kern.kmem_free(*kern.kernel_map, raw, size);
            return NULL;
        }
        void *alias = (void *)PA_TO_DM(physical);
        boot_allocations[slot].alias = alias;
        boot_allocations[slot].original = raw;
        boot_allocations[slot].bytes = size;
        return alias;
    }
    return NULL;
}

void *kernel_alloc_contig(size_t size)
{
    void *alias = kernel_alloc_contig_in(size, boot_low, boot_high, 3, 0, 0);
    if (!alias)
        kern.printf("ATV boot allocation failed: %zu bytes\n", size);
    return alias;
}

void kernel_free_contig(void *alias, size_t size)
{
    (void)size;
    if (!alias) return;
    for (unsigned slot = 0; slot < ATV_BOOT_SLOTS; slot++) {
        if (boot_allocations[slot].alias != alias) continue;
        kern.kmem_free(*kern.kernel_map, boot_allocations[slot].original,
                boot_allocations[slot].bytes);
        boot_allocations[slot].alias = NULL;
        boot_allocations[slot].original = 0;
        boot_allocations[slot].bytes = 0;
        return;
    }
    kern.printf("freebad\n");  /* refused to free an unowned boot buffer */
}

void kernel_free_all_contig(void)
{
    for (unsigned slot = 0; slot < ATV_BOOT_SLOTS; slot++)
        if (boot_allocations[slot].alias)
            kernel_free_contig(boot_allocations[slot].alias, 0);
}

/* Whether one block of `size` is free in [low, high) right now, without
 * waiting for Orbis to reclaim memory (a miss with M_WAITOK stalls for about
 * 15 seconds); the block is released immediately. b324: page-granular (0x1000),
 * matching the stock fail0verflow / ps4-linux-pro loader's kernel_alloc_contig
 * align=1 — a hardcoded constant (no align arg) to stay under the payload ceiling. */
int kernel_probe_contig(size_t size, vm_paddr_t low, vm_paddr_t high)
{
    vm_offset_t raw = kern.kmem_alloc_contig(*kern.kernel_map, size, M_NOWAIT,
            low, high, 0x1000, 0, VM_MEMATTR_DEFAULT);
    if (!raw) return 0;
    kern.kmem_free(*kern.kernel_map, raw, size);
    return 1;
}

/* b318 "clean it first": actively reclaim a contiguous, aligned run so a
 * fragmented Orbis can still boot first-try, WITHOUT the M_WAITOK block that
 * trips the code-60 watchdog. vm_page_reclaim_contig migrates/frees pages to
 * form the run and returns bounded; the caller then retries the normal
 * M_NOWAIT reservation. A no-op returning 0 when the kernel does not export the
 * symbol (resolved non-fatally), so a console that lacks it never regresses.
 * req = VM_ALLOC_SYSTEM (2) lets the reclaim dip into system reserves, matching
 * a kernel allocation; PS4 base page is 4 KiB. */
#ifndef VM_ALLOC_SYSTEM
#define VM_ALLOC_SYSTEM 2
#endif
int kernel_reclaim_contig(size_t size, vm_paddr_t low, vm_paddr_t high, u64 align)
{
    if (!kern.vm_page_reclaim_contig || !size || high <= low) return 0;
    unsigned long npages = (unsigned long)((size + 0xFFFULL) / 0x1000ULL);
    unsigned long alignment = align ? (unsigned long)align : 0x1000UL;
    return kern.vm_page_reclaim_contig(VM_ALLOC_SYSTEM, npages, low, high,
                                       alignment, 0) ? 1 : 0;
}
