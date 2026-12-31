# Baikal Pro (CUH-7216B) — kernel blocker (not profiles)

**Experiment history (builds b151–b162, FTP outcomes):** [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md).

> **Era note.** Everything below the `--- EARLIER ERA ---` divider is the **6.15.4
> kernel / `initrd_addr_max`** investigation (b151–b162). It is kept as history but is
> **superseded**: the shipping kernel is now **neocine 5.4** (profile `android-pro-54`),
> which *does* boot — **b316 reached Android**. The live blocker is **code 12**, below.

---

## CURRENT BLOCKER (b330, 2026-12-31): there is NO ≥2 MiB hole on a dirty console — bypass the reserve, don't shrink the image

**code 12 on a dirty console is a FRAGMENTATION wall, not a size problem and not a loader-quiesce
problem.** b330's full free-map (field, startup #41) settled it:
```
LARGEST free low block: 0 KB
FreeMap [0..2GiB], 64MiB bands, #=has>=2MiB free: ................................   (all 32 empty)
```
Not one 2 MiB-aligned 2 MiB block exists anywhere in [16 MiB, 2 GiB]. The kernel pool
(`kmem_alloc_contig` on `*kern.kernel_map`) is fragmented **below 2 MiB granularity everywhere** —
free RAM aplenty, but only in sub-2 MiB crumbs. b321b measured the same 0 MiB independently.

**This REFUTES "shrink the image to fit a hole."** Shrinking the Android kernel from 9.16 MiB
toward ps4-linux-pro's 7.45 MiB cannot help a path that needs one ≥2 MiB contiguous block when
**zero** exist. (b327–b329 chased the size/app-footprint theory and b328 also exonerated the app —
display+framebuffer released, source unmapped, still no hole — but the map shows the real reason:
no hole at any size.) The reserve is a pure "is there a 2 MiB-aligned block this big" test, which
the current build (`ATV_RESERVE_IMAGE_ONLY=1`) always fails on dirty → `0 pieces` → code 12. Why
the stock loader boots dirty: it does **not** reserve a big contiguous block — it gathers from the
fragmented pool and lands at a fixed low window after Orbis is dead.

**The lever is to BYPASS the kernel-pool reservation.** Two no-reserve paths exist; b327–b330 were
a detour on the (dead) reserve path:
1. **land-without-reserve (b320):** reached stage 9 and jumped on a dirty console (small-piece
   staging worked where the big reserve cannot), but froze pre-`/init` (live DMA into the
   unreserved window). Mitigation `ATV_STOCK_BAIKAL_DMA_OFF` built, pending.
2. **DMEM copy-to-low (b322 field #4):** OWNED Orbis direct memory (a different pool, not `kmem`),
   copied to the low window at jump — owned pages can't be DMA-reissued, the fix for #1's flaw.
   **Built but never field-tested** (the b327–b330 detour intervened). b321b already concluded
   DMEM-destination is the only live path; the b330 map re-confirms why.

Next: field-test DMEM copy-to-low, or re-enable land-without-reserve + DMA-off; a cheaper probe is
to shrink the *staging piece size* below 2 MiB so the gather can draw from the fragmented pool.
Full detail: [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md) "b330 FIELD RESULT".

---

## PARTLY SOLVED (b320, 2026-12-30): dirty boot WORKS but is NON-DETERMINISTIC (~1/3)

**`code 12` is beaten; the pre-`/init` dirty death is not yet.** Android booted on a dirty
console for the first time ever — but only 1 of 3 attempts with the same PKG. Status by layer:

1. **`ATV_LAND_WITHOUT_RESERVE=1` — SOLVED the `code 12` refuse.** On a fragmented console the
   loader no longer demands an Orbis reservation of the gather window; it stages the kernel in
   pieces and lands at the fixed `ATV_KERNEL_DEST` (0x6000000), exactly as the stock loader does
   ("land at a fixed window, never reserve it"). Every dirty boot now reaches stage 9 and jumps.
2. **`ATV_STOCK_BAIKAL_MSI=1` — NOT sufficient for reliability.** MSI-off on Baikal funcs 0-7
   let one dirty boot through, but the next two froze pre-`/init` with identical bytes. MSI-off
   stops interrupts, not in-flight bus-master DMA.
3. **`ATV_STOCK_BAIKAL_DMA_OFF=1` — SHIPPED, PENDING field test.** Clears PCI Command bit2 (Bus
   Master Enable) on Baikal funcs 0-7 before the gather, to stop devices already holding a DMA
   descriptor from writing into the unreserved gather window after the gather.

**Field result 2026-12-30 (MSI build):** 1 boot (dmesg `/init` at 14.6s, HDMI up, launcher
reachable) + 2 freezes pre-`/init` — attempt 2 after an app hang+reboot, attempt 3 after sitting
a while in the Orbis menu. All three reached stage 9, released display, jumped
(`image_pa=0x6000000 layout_ok=1`); the freezes die in the unobservable `[jump → ~13s]` window.
This is `preinit_deaths_nondeterministic` on the dirty path.

**Leading hypothesis (why "sitting a while" fails):** the longer Orbis runs before the kexec, the
more it fragments RAM and the more live device DMA descriptors point into `[0x6000000, dest_end)` —
the window we deliberately do NOT reserve. A device mid-DMA at jump time corrupts the gathered
kernel. Hence the b320 DMA-off (bus-master disable) follow-up. If that still isn't reliable, the
next step is OBSERVABILITY (UART serial, or a hard-power-surviving pre-`/init` checkpoint) — not
another blind quiesce guess (iron law: no fix without localizing the death).

**Why land-without-reserve is safe (proven, not hoped):** every staged source is confined to
`stage_low/high[0,1]`, which both EXCLUDE `[ATV_KERNEL_DEST, dest_end)`; the loader's control
structs sit below `ATV_STAGE_FLOOR`; after the secondary-CPU quiesce Orbis is dead.
`atv_valid_range` (kexec.c:746) still PROVES source/dest disjointness and fails `EINVAL` (never a
corrupt boot) if violated. The pre-b310 `probe`-success path already gathered with no reservation
and booted; the flag only drops the refusal when the probe window is also occupied.

Payload: MSI build 1,023,601 B; DMA-off build 1,024,241 B (both ≤ 1,024,241 B ceiling).

**Still to confirm:** whether DMA-off makes dirty boot deterministic (repeat 3×+), and A/B a
clean-state boot (no regression).

## OPEN (post-boot, NOT a boot blocker): heavy app → black screen / framework hang

2026-12-30: after the successful boot, launching **Instagram** (heavy, memory-hungry) led to a
**black screen** and the console dropped off the network (adb at the DHCP-assigned IP timed out) —
a hard framework hang needing a reboot. Likely OOM on this memory-tight console or the known
display/`system_server` watchdog hang (see `project_display_off_hangs_system_server`). Matters for
the MLBB goal (also heavy). Pull `dmesg`/logcat after the next such hang to confirm OOM vs watchdog.

---

## SOLVED BLOCKER (b313–b319): code 12 — no free contiguous block for `init_size`

> **Resolved in b320** by `ATV_LAND_WITHOUT_RESERVE` (see the current-blocker section above).
> Kept below as the full characterisation of *why* the refuse existed and why removing it is safe.

**Symptom.** Launching Android fails at launcher stage 4 (`kexec_load` / prepare) with
`error 12` (ENOMEM, "no free block"). `launcher.log`: `kernel in 0 pieces, initramfs in
0 pieces`, `prepare_us=0`.

**Root cause (fully characterised).** The loader must reserve **one physically
contiguous, 2 MiB-aligned block** for the decompressed kernel. That block size is the
kernel's **`init_size`** (bzImage setup header, offset **`0x260`**) — currently
**40,333,312 B ≈ 38.5 MiB**. Usable RAM is only **~2 GiB**: `linux_boot.c`'s hardcoded
e820/SMAP marks everything above `0x80000000` **RESERVED** (VRAM sits at 4 GiB). That
2 GiB is fragmented and pinned at launch time by GoldHEN + the BinLoader payload host +
the resident Android TV app, so no 38.5 MiB hole is guaranteed.

Why the obvious escapes don't work:

- **`M_WAITOK` reclaim** (block until a hole frees) is **banned** — it trips the code-60
  (`ETIMEDOUT`) watchdog. Reservations are `M_NOWAIT` only; worst case is the instant
  code-12 refuse, never a stall.
- **Load high** (use RAM > 2 GiB): impossible — that range is e820-RESERVED.
- **Free low RAM on demand** (`vm_page_reclaim_contig`): **does not exist.** Orbis OS is
  **FreeBSD 9.0**; `vm_page_reclaim_contig` is a FreeBSD **10.0** addition. No PS4 scene
  offset DB has it; `magic.h` has no `kern_off` for it. The active-reclaim path in
  `kexec.c` is compiled out (`ATV_ENABLE_RECLAIM 0`) and is permanently dormant.
- **App's own memory**: the launcher UI's only direct-memory block is the 8 MiB
  framebuffer (`installer-ui.c MEMORY_BYTES`) — far short of 38.5 MiB, and it is not
  released until after prepare anyway.

**This is a reliability problem, not a hard wall.** b316 booted Android from a *clean
cold* state (a 38.5 MiB hole existed). code 12 appears when memory is fragmented. Two
independent mitigations:

1. **b318 — decouple** (loader, `kexec.c`): when the one coupled ~50 MiB block can't be
   reserved, reserve the kernel (38.5 MiB) and initrd (~10 MiB) as **two** separate
   2 MiB-aligned `M_NOWAIT` blocks. Shipped; **field-failed** — only removed the ~10 MiB
   initrd from the ask; the 38.5 MiB kernel block is still the binding constraint.
2. **b319 — shrink `init_size`** (kernel): make the contiguous requirement smaller so it
   fits more fragmented states. See next section.

### Shrinking `init_size` (b319+)

`init_size = max(ZO_INIT_SIZE, VO_INIT_SIZE)`, dominated by **`VO_INIT_SIZE` = the
decompressed kernel** (text + data + bss). Measured on the shipping vmlinux (~34.5 MB):

| Section | Size | Note |
|---------|------|------|
| `.text` | 18.9 MB | the bulk; mostly display-critical (amdgpu/DC) |
| `.rodata` | 6.65 MB | |
| **`.orc_unwind` + `.orc_unwind_ip` + `.orc_lookup`** | **~4.26 MB** | **ORC unwinder metadata — zero runtime function** |
| `.bss` | 1.99 MB | incl. `amd_ucode_patch` 768 KB (AMD microcode buffer) |
| `.data` | 0.87 MB | |

Levers found, highest-confidence first:

- **`UNWINDER_ORC → UNWINDER_GUESS`** — removes the full **~4.26 MB** of ORC metadata.
  **No `.text` growth** (frame pointers stay off), oops/panic backtraces still work (less
  precise). Nothing selects ORC (no `LIVEPATCH`). **This is b319.**
- `MICROCODE_AMD=n` — frees the 768 KB `amd_ucode_patch` bss (Orbis already applies CPU
  microcode; it persists across the kexec). Candidate for a later build.
- Unused crypto (`TWOFISH_*`), `DEBUG_BUGVERBOSE` (`__bug_table` 140 KB) — small.

**Dead end, ruled out without a build:** switching the compressor (XZ→gzip/lz4) saves
nothing — this kernel's `BOOT_HEAP_SIZE` is already the minimal `0x10000` (64 KiB) for XZ;
only `BZIP2` gets the 4 MiB heap (`arch/x86/include/asm/boot.h`).

### How the kernel is actually built (important — two paths)

The **shipping** Baikal kernel is **neocine 5.4**, built by
`scripts/android-tv-kernel-neocine-android-build.sh` (self-spawns its own amd64 Docker):

- Inputs come from the **sibling `ps4-linux-pro`** checkout: kernel tree
  `build/neocine-mts/kernel`, base config
  `downloads/ps4-linux-baikal/config-neocine-1.1-mts`, `ps4_gbe` driver, EXTRA_FIRMWARE.
- It copies `base.config` → `.config`, applies Android `scripts/config --enable/--disable`
  tweaks (binder, quota, cpusets, iptables, SELinux, ION, amdgpu/DC, …), runs
  `make olddefconfig`, then builds. Output → `build/neocine-android/out/bzImage`, then a
  **manual** copy to `build/android-tv-assets/bzImage-baikal`.
- **Pinned-config gate** (`PIN`, default **0**): when `ATV_NEOCINE_PIN=1`, a Python gate
  fails the build if *any* base symbol changes — this is how the proven config is frozen.
  A config experiment runs with `PIN=0`.
- The b319 unwinder change is gated behind **`ATV_KERNEL_SHRINK_UNWINDER=1`**, so the
  default build stays **byte-identical** to the proven kernel (single source of truth;
  announced boot experiment).

Not this path:
- `scripts/android-tv-build-live.sh kernel` → `android-tv-kernel-docker-run.sh` →
  `android-tv-kernel-baikal-build.sh` builds the **6.15** kernel, which is **not shipped**.
  Don't use it to change the shipping kernel.
- `releases/release-1.0/kernel/baikal/config-neocine-1.1-mts-android.b273` is a **dead
  reference snapshot** — not consumed by any build (only mentioned in
  `docs/BAIKAL-CLEARLY-BREAKS.md`). Editing it changes nothing.

**Loader/payload-only build** (kernel frozen), used for b317/b318:
`ATV_BOOT_PROFILE=android-pro-54 ATV_KERNEL_ART=$PWD/$ATV_KNOWN_GOOD_KERNEL
ATV_SKIP_INITRAMFS_REPACK=1 ATV_BOOT_EXPERIMENT=1 bash scripts/android-tv-build-live.sh
release`. The payload `#include`s **all 20** firmware loader blobs, so loader *code*
growth counts **×20**; the payload must stay ≤ **1,024,241 B**.

---

## --- EARLIER ERA (6.15.4 kernel, `initrd_addr_max`; superseded) ---

## Proven on FTP (b151+)

| Layer | Status |
|-------|--------|
| GoldHEN / payload | OK |
| `kexec_load` / CRC / `e820_entries=19` | OK (`launcher.log` **Kexec layout:** lines) |
| Stage 7 display release | OK |
| Linux **`bootstrap.log`** | **Never appears** |

Failure is **after** the kexec jump, **before** `rdinit=/init`. Rotating **boot profile** does not fix the core bug — see b151 on **profile 1** with neocine cmdline: still no Linux logs.

## Root cause (b152): initramfs above `initrd_addr_max`

Kexec places the Android initramfs at **`~0x86MB`** (`launcher.log` **Kexec layout:** `initrd_pa=0x8600000`). Stock **6.15** `bzImage-baikal` had **`initrd_addr_max ≈ 0x03000000` (48MB)** in its setup header. The kernel then **disables or crashes on initrd** before `/init` — no `bootstrap.log`.

**Fix (b152–b157):** post-process `bzImage-baikal` (`atv-bzimage-initrd-max.py`), kexec header clamp, inject `ps4_high_initrd_ok()` in `arch/x86/mm/initrd.c`, payload abort if `initrd_pa > initrd_addr_max`. Full matrix: [KERNEL-BOOT-FAILURE-MODES.md](KERNEL-BOOT-FAILURE-MODES.md).

**Fix (b153):** Ship **`vram.txt` = 4096** on Pro and try **4G VRAM first** on boot profile 0 (b152 still used 1024 first → bad e820/MTRR). Align package `bootargs.txt` with ps4-linux Baikal neocine path.

## Working reference on the same console

**PS4 Linux (neocine 5.4)** boots. **Android TV (6.15.4 + Android initramfs)** does not. Android cannot swap in the 5.4 kernel without a full Android kernel/module stack rebuild.

## Engineering track (kernel-only)

1. **6.15 Baikal + Gladius** — v60 display/southbridge slices validated on **Slim**; **Pro `0x9924`** still unconfirmed upstream.
2. **Early boot** — diag markers (`ATV early boot: start_kernel`, `setup_arch`, `bpcie_probe`) are in the shipped image; we need them on HDD via `bootstrap.log` (requires reaching `/init`) or UART.
3. **Loader `prepare_boot_params` e820** — same algorithm family as [ps4-kexec `linux_boot.c`](https://github.com/fail0verflow/ps4-kexec/blob/master/linux_boot.c) plus ATV `initrd_addr_max` clamp and low-initrd layout. **Unlikely sole cause** while `layout_ok=1` and neocine boots on the same box; still compare `kexec-e820.log` to **ps4-linux-baikal** when available. See **Kexec vs kernel** in [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md).
4. **No more profile sweeps** until `bootstrap.log` exists once.

## Console policy

Do **not** relaunch Android TV for “profile 2 / 3 / …” tests. **b160+** maps the kexec initrd at ~0x86MB in both `reserve_initrd()` and **`relocate_initrd()`** (avoids *Copy RAMDISK failed* when pfn mapping is not ready). **b158–b159** only patched `reserve_initrd`.