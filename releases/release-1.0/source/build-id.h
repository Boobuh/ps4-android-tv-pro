/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b331-lwrmsi"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "02.26"
/* The system the launcher starts, as every launcher screen and launcher log line names
 * it (user 2026-12-27: "Android TV 13" or "Android TV", never "Linux"). The one source
 * of the name. Kept as they are: the legacy marker the launcher searches for in old logs
 * ("authorizing the prepared Linux handoff"), file names (linux.elf) and the frozen
 * payload's own text (a boot file). */
#define ATV_OS_NAME "Android TV"
#define ATV_OS_FULL "Android TV 13"
/* b331 (restamped at the user's request, "1.1-b331-lwrmsi", SFO 02.26): REVERT TO LAND-WITHOUT-RESERVE
 * + MSI — the ONLY config that has ever booted Android on a DIRTY console. b330's field free-map
 * proved reserve-image-only is 0% on dirty: there is NO 2 MiB-aligned block anywhere in [0,2GiB]
 * (FreeMap all dots), so it can never reserve its ~9 MiB image block and no image shrink helps.
 * reserve-image-only was chosen because it boots CLEAN 100% and avoids the fixed-window freeze, but
 * the goal is DIRTY boot and it is 0% there. land-without-reserve stages the kernel in <=2 MiB crumbs
 * (alloc_piece halves down to 64 KiB, so it fits the sub-2 MiB-fragmented dirty pool) and lands at the
 * fixed 0x6000000 window after Orbis is dead — reaching the jump on essentially every dirty open. It
 * booted Android once dirty at b320 (dmesg /init at 14.6s) and froze the next two (non-deterministic
 * ~1/3): the fixed window can collide with a live page/DMA target. DMA-off is kept OFF — it was field-
 * tested on this path (b320 follow-up) and made it WORSE (froze, never booted). So b331 = the exact
 * b320 config (ATV_LAND_WITHOUT_RESERVE 1 + ATV_STOCK_BAIKAL_MSI 1, DMA-off 0), the best available
 * dirty-boot probability, re-shipped after the reserve-image-only detour (b320r..b330) was proven a
 * dead end by its own free-map. NON-DETERMINISTIC: expect ~1-in-3; re-open from the current state
 * (no power-cycle) a few times. NOT a guaranteed fix — the deterministic fix needs UART observability
 * of the post-jump freeze (boot-control.h: no software checkpoint survives the cold recovery on this
 * Baikal), which this console lacks. LOADER (kexec.bin) only; kernel + initramfs frozen.
 *
 * b330 (restamped at the user's request, "1.1-b330-memmap", SFO 02.25): FULL LOW-RAM FREE MAP
 * diagnostic. Root cause is now proven to be block SIZE, not the loader/quiesce: the Baikal
 * quiesce (disableMSI/GPU/IOMMU) runs in linux_boot.c at JUMP time, AFTER the kmem_alloc_contig
 * reserve, so code-12 (a prepare-phase reserve failure) cannot be helped by replicating the
 * stock loader's device cleanup. ps4-linux-pro boots dirty with a 7.45 MiB image + 6.6 MiB initrd;
 * our Android is 9.16 MiB + 9.72 MiB (both bigger), so its blocks do not fit the holes a dirty pool
 * leaves (b328: no 9.6 MiB block). b329 swept the WRONG window (from ~134 MiB) and misread 0 KB;
 * b330 fixes the floor to ATV_STAGE_FLOOR (16 MiB, the real ro_k floor) AND builds a full free map:
 * 32 bands x 64 MiB across [0,2GiB] (carried in the report's image_crc32) plus the largest free
 * contiguous block (smallest_piece), both rendered to launcher.log. One boot test then shows WHERE
 * the free holes are and how far the Android image must shrink to fit — so we never probe the wrong
 * window again. LOADER (kexec.c) + launcher (boot-stage.c) only; reserve-image-only path unchanged.
 * b320 (ACTIVE experiment, ATV_LAND_WITHOUT_RESERVE 1 + ATV_STOCK_BAIKAL_MSI 1): land-without-reserve
 * removed the code-12 refuse (field 2026-12-30: dirty handoff now JUMPS, reaches stage 9, releases
 * display, dies before /init); MSI-off on Baikal funcs 0-7 is now stacked on it to quiesce SATA/xHCI
 * DMA that can corrupt the gathered kernel on dirty (the stock loader's cleanup we were missing).
 * Details in the ATV_STOCK_BAIKAL_MSI note below. LOADER (kexec.bin) only, on the FORKED
 * kexec runner (the one that booted Android fully at b316) — NOT the stock-loader delivery below,
 * which is superseded. This ports the stock ps4-linux-loader's actual dirty-boot behaviour into
 * our loader: the stock loader never asks Orbis to RESERVE its gather window — it quiesces, resets
 * VRAM/GPU, and writes the kernel to a FIXED physical address. kexec.c's dirty-console code-12
 * refuse is over-conservative: every staged source is confined to stage_low/high[0,1], which both
 * EXCLUDE [ATV_KERNEL_DEST, dest_end), and the loader's control structs sit below ATV_STAGE_FLOOR,
 * so after the secondary-CPU quiesce (Orbis dead) the fixed dest window holds only abandoned pages
 * — gathering there is safe with NO reservation. The existing probe-success path already gathers
 * with dest_hold==NULL and boots; this flag drops the refusal when the pre-1.1 probe window is also
 * occupied. atv_valid_range (kexec.c:746) still PROVES source/dest disjointness and fails EINVAL
 * (never a corrupt boot) if violated. No vram_mb dependency (universal). Default OFF => b316 loader
 * byte-identical. Build it on the forked loader (do NOT set ATV_BUNDLE_STOCK_LOADER). ONE change vs
 * the b316 known-good forked loader. Stamp still says "stockl" (restamp only when told).
 * b320 (SUPERSEDED delivery): BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1). DELIVERY change only — the app sends the stock
 * ps4-linux-loader .bin (stock-loader/linux-1024mb-atv.bin, path-patched to read /data/atvtv/boot)
 * to GoldHEN 9090 instead of the forked kexec runner. Attacks code-12 by NOT reserving one
 * contiguous init_size block at all: the stock loader boots dirty by reclaiming a large contiguous
 * region via VRAM/GPU reset (what our forked kexec cannot do on FreeBSD-9 Orbis, kexec.c:500), as
 * the ps4-linux-pro "PS4 Linux" app boots Arch dirty from the same 9090 socket. Opt-in in the build
 * (ATV_BUNDLE_STOCK_LOADER=<file>); the forked-kexec payload is byte-identical by default.
 * Field result: the stock loader KEXEC'd dirty (Orbis FTP went down) but the bigger Android kernel
 * EARLY-HANGS before /init under it (Arch-tuned fixed blob) — a dead end, hence the forked-loader port above.
 * b319 (ORC-unwinder shrink) ABANDONED — UNWINDER_GUESS is EXPERT-gated and olddefconfig reverts it;
 * the superseded note below describes that dead path:
 * b319-OLD: KERNEL change (bzImage-baikal) + payload re-embed;
 * loader kexec.c unchanged from b318. Attacks code-12 at its root: the contiguous block the loader
 * must reserve IS the kernel's init_size (decompressed text+data+bss), ~38.5 MiB. Shrinks it by
 * dropping the ORC unwinder's ~4.26 MB of pure stack-trace metadata (.orc_unwind + .orc_unwind_ip +
 * .orc_lookup) via UNWINDER_ORC->UNWINDER_GUESS (no .text growth; oops/panic backtraces still work,
 * less precise). A smaller contiguous need fits more fragmented memory states -> higher boot
 * reliability. Opt-in in the build (ATV_KERNEL_SHRINK_UNWINDER=1); the proven kernel is byte-identical
 * by default. Baseline init_size 40,333,312 B; measure the new header 0x260 after build. b318 decouple
 * fallback stays in the loader. b318/known-good stays on the console as fallback.
 * b318: BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1). LOADER (kexec.bin) only; overlay and every
 * other boot file b317 byte-for-byte. THE code-12 ("no free block") fix for a fragmented/occupied
 * Orbis, even on a cold boot where GoldHEN + its BinLoader host + the Android TV app pin low RAM so
 * no single ~50 MiB (38.5 MiB init_size + ~10 MiB initrd) 2 MiB-aligned run is free. DECOUPLE: when
 * the one coupled block cannot be reserved, kexec.c reserves the kernel (relocatable, 38.5 MiB) and
 * the initrd (<2 GiB, ~10 MiB) as TWO separate 2 MiB-aligned M_NOWAIT blocks in [ATV_KERNEL_DEST,
 * allocation_high); two smaller runs are far likelier both free than one 50 MiB run. Staging already
 * builds per-piece dst, so kernel->kernel_dest / initrd->initrd_dst, image_pa = kernel block, boot_params
 * ramdisk = initrd block; validation checks BOTH blocks. Pure fallback: a clean boot where the single
 * block is found runs the exact b316/b317 path (zero regression). M_NOWAIT only -- worst case stays the
 * instant code-12 refuse, never the banned code-60 M_WAITOK stall. The dormant vm_page_reclaim_contig
 * active-reclaim stays compiled out (ATV_ENABLE_RECLAIM 0; no Orbis kern_off for the FreeBSD-10 symbol).
 * Payload stays under the 1,024,241 B ceiling (decouple is a bounded code path, reclaim loop removed).
 * UNTESTED until a live fire; b317/known-good stays on the console as fallback.
 * b317: HARDENING build - NO boot-file change (boot files byte-identical to b316, the first
 * build to boot Android through the relocation loader). Postmortem audit of the b313-b316
 * gather-destination relocation found it SOUND (no bug; consistent with b316 booting): shift
 * = kernel_dest - ATV_KERNEL_DEST is always >= 0 (alloc low bound IS ATV_KERNEL_DEST), dest_end
 * and initrd_dst shift together, 1ULL<<min_alignment is UB-guarded (&& < 64) with a 2 MiB
 * floor, M_WAITOK is gone (no hang), and the thunk jumps at the runtime image_pa (r8)+0x200
 * (no hardcoded 0x6000200). Added regression tests (tests/unit/test_kexec_relocation.py, 9)
 * that lock in these invariants so a future edit cannot silently reintroduce the b313/b315
 * stage-4 stall / code 60, the b314 over-alignment rc 12, or a hardcoded entry. Also a guard
 * that graph-discoveries.json carries no raw BT/MAC addresses (the commit-classifier catch).
 * Tests do not enter the PKG, so b317's boot files == b316: the safest possible build. SFO 02.24.
 * b316: BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1). LOADER (kexec.bin) only; b314 overlay and
 * every other file b314/b315 byte-for-byte. THE fix for the b313/b315 stage-4 stall and its
 * field "code 60" (ETIMEDOUT on Orbis = a kernel watchdog killing a never-returning M_WAITOK),
 * and for b314's refuse-too-often rc 12. Two root causes, both now fixed:
 *   (1) OVER-ALIGNMENT. The relocated gather destination was aligned to 16 MiB
 *       (header.kernel_alignment). The bzImage is relocatable_kernel=1 with min_alignment=2^21,
 *       so it legally runs at ANY 2 MiB boundary; 16 MiB was only the *preferred* value and made
 *       a free ~50 MiB run 8x rarer to find. b316 aligns to 2 MiB (header.min_alignment) — same
 *       contiguity, 8x more legal start positions, so M_NOWAIT now finds a block in far more
 *       dirty states. shift stays a 2 MiB multiple, so the shifted initrd stays 2 MiB-aligned.
 *   (2) BLOCKING. b315 fell back to M_WAITOK to "compact" the 50 MiB run; on this Orbis that
 *       alloc does not give up (the "bounded ~15 s" note was from a tiny wired alloc, false at
 *       50 MiB) — it blocks until a watchdog returns ETIMEDOUT (code 60) or sits at stage 4
 *       (b313). b316 removes M_WAITOK entirely: M_NOWAIT only (tries=3), then if no 2 MiB-aligned
 *       block is instantly free, the b312 refuse+paint+stay path (control returns at once, no
 *       stall, no timeout can fire). A console so fragmented no 50 MiB run exists anywhere still
 *       needs a cold power-off — the loader never blocks trying to force it. Prefer-0x6000000
 *       (M_NOWAIT) and all other relocation mechanics unchanged. No size growth (flags/align).
 * b315: BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1). LOADER (kexec.bin) only; the b314 overlay
 * (gpu-perf, cpu-online, net-tune, thermal-log, block-ota) and all other files are b314
 * byte-for-byte. THE dirty-state boot fix: the relocation reserve now COMPACTS memory.
 * Context (b314 field test 2026-12-29): bzImage-baikal needs ~50 MiB CONTIGUOUS, 16 MiB-
 * aligned (init_size 38.5 MiB + 10 MiB initrd). A dirty console never has that lying free,
 * so b314's M_NOWAIT relocation refused rc 12 in 84 ms (old_method=2: not even a 9.6 MiB
 * single block free). b313's M_WAITOK relocation could assemble it by reclaim but LOOKED
 * hung at stage 4. b315 does both, in order: (1) M_NOWAIT — instant when a block is ready;
 * (2) M_WAITOK over [0x6000000, allocation_high) — Orbis reclaims/compacts movable pages to
 * ASSEMBLE the 50 MiB run, exactly how the stock ps4-linux loader boots a dirty console. It
 * works over the full ~2 GiB range where it could not on the single WIRED 0x6000000 window
 * (b311). BOUNDED: this kernel's M_WAITOK contig gives up after ~15 s/try and returns NULL
 * (b311 evidence), so tries=2 caps stage 4 at ~30 s — it canNOT hang forever; b313's "stuck"
 * was this bounded compaction, quit early. If both miss, the b312 refuse+paint+stay applies.
 * EXPECT on a dirty open: stage 4 may sit up to ~30 s while it compacts (NORMAL, let it run),
 * then Android boots; or a fast refuse if the run truly cannot be assembled. Prefer-0x6000000
 * (M_NOWAIT) and every other relocation mechanic unchanged. No size growth (flags only).
 * b314: BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1). LOADER FIX + 5 HDD-overlay features.
 *   LOADER (kexec.bin): the b313 relocation reserve was M_WAITOK — when no ~dest_span
 *   contiguous block can be formed it SLEEPS instead of failing, hanging sys_kexec at
 *   payload stage 4 with the launcher still on screen (b313 field report 2026-12-29:
 *   "stuck on stage 4"; result stage=4 rc=0 elapsed=0). b314 makes that reserve M_NOWAIT
 *   (kexec.c: kernel_alloc_contig_in(..., nowait=1, align)): it takes a free aligned block
 *   immediately when one exists anywhere in [0x6000000, allocation_high) (~2 GiB, far more
 *   forgiving than the single wired 0x6000000 window) and fails fast otherwise, so a doomed
 *   launch refuses + paints + stays (b312 path) rather than freezing. The prefer-0x6000000
 *   path and every other b313 relocation mechanic are unchanged.
 *   OVERLAY (post-/init, cannot touch the pre-/init boot path; all late_start + oneshot at
 *   sys.boot_completed, kill-switched, universal, read-only unless the knob is writable,
 *   through the one atv-log emitter, no watcher/heal): atv-gpu-perf (force amdgpu DPM to
 *   'high' for steady MLBB frame pacing; persist.atv.gpuperf), atv-cpu-online (bring all 8
 *   Jaguar cores online for MLBB; persist.atv.cpuonline), atv-net-tune (TCP BBR if offered +
 *   larger socket buffers + tcp_low_latency for MLBB online and Discord/Telegram calls;
 *   persist.atv.nettune), atv-thermal-log (read-only one-shot CPU/GPU temp + throttle
 *   snapshot; persist.atv.thermallog), atv-block-ota (disable the Google TV system updater so
 *   the ported setup cannot self-update and break; reversible; persist.atv.blockota).
 *   Payload stays under the 1,024,241 B ceiling (loader change is one flag, no size growth).
 * b313: BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1). LOADER (kexec.bin) only; eboot, initramfs,
 * kernel, bootargs and the HDD overlay are b312 byte-for-byte. The real dirty-state fix b310
 * and b312 named but deferred: RELOCATE the kernel gather destination off the wired 0x6000000.
 * Before, the stub always gathered the kernel to the FIXED [0x6000000, dest_end) window; when
 * that window was occupied (GoldHEN + its BinLoader host + the Android TV app pin low memory,
 * and it is WIRED so reclaim can never free it) prepare refused with rc 12 -- even on a CLEAN
 * cold boot (field-confirmed on b312 2026-12-29, attempt #5 after a power-cycle: rc 12, 0.1 s
 * instant refuse). b313 keeps preferring 0x6000000 (when it is free the boot is byte-identical
 * to b312, zero regression to a path that ever worked), but when it is NOT free it allocates a
 * kernel_alignment-aligned block of the SAME span ANYWHERE in usable low RAM via
 * kernel_alloc_contig_in([0x6000000, allocation_high), M_WAITOK so reclaim/compaction can
 * produce a contiguous block -- productive here, unlike the wired window), relocates the whole
 * layout there by a fixed shift (initrd_dst, dest_end, the boot_params ramdisk address and
 * every gather destination move together; the staged pieces are reserved-disjoint from the
 * block, so the copy never overlaps), and jumps the kernel at image_pa+0x200. Wiring: the
 * runtime base threads kexec.c -> set_nix_info/nix_info -> a 5th jmp_to_linux arg (r8) ->
 * linux_thunk.S "lea r14,[r8+0x200]" (was "mov r14,0x6000200"). boot-validation.h's
 * atv_valid_range now takes the runtime base. kernel_alloc_contig_in gained an alignment arg.
 * Only the high-initrd layout (the one bzImage-baikal uses) relocates; the low-initrd fallback
 * is unchanged. If neither 0x6000000 nor any relocated block fits, the b312 refuse+paint+stay
 * path still applies (no freeze, no loop). A relocatable bzImage computes its own base from
 * where startup_64 is loaded, so any 2 MiB-aligned destination is valid. UNTESTED until a live
 * fire; expected to boot a dirty/occupied Orbis that b310-b312 could not.
 * b312: BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1). TWO changes vs b311, both on the FAILURE
 * path only (a clean boot behaves exactly as b311/b310 did -- zero regression to the
 * working path), fixing two b311 field regressions seen 2026-12-29:
 *   LOADER (kexec.bin): the destination reserve now uses M_NOWAIT, not M_WAITOK
 *   (kexec.c calls kernel_alloc_contig_in with the nowait=1 flag; one function, no
 *   duplicate -- single source of truth).
 *   contiguous-allocation.h's own comment documents that an M_WAITOK contig miss STALLS
 *   ~15 s while Orbis tries to reclaim; with tries=2 the wired 0x6000000 window gave ~30 s
 *   of thrashing at ~1 fps ("stuck on stage 4, 1 fps, not frozen") and then failed anyway
 *   -- reclaim can never free wired low memory. M_NOWAIT succeeds instantly when 0x6000000
 *   is free (clean boot) and fails instantly when it is not (dirty), so there is no stall.
 *   EBOOT (launcher, boot-stage.c): a pre-ARM failure paints the reason on HDMI and STAYS
 *   on it; it no longer warm-reboots. b311 warm-rebooted, but a warm reboot cannot clear a
 *   fragmented Orbis, so it rebooted into the same refuse and looped -- and the display did
 *   not re-init after the first reboot, so the loop ran black (field report: "said reboot
 *   because no memory, then a black boot loop until I hard-rebooted"). Staying is the only
 *   non-looping behaviour; the panel says to restart and a hard power-off clears the fault.
 *   b311's good parts are kept: the reason + "[attempt #N]" on HDMI, the payload rebooting
 *   only post-ARM (stage >= 8), the one emitter and /logs/attempts. Post-ARM reboot path
 *   (handoff_authorized) unchanged.
 * Net: a dirty open now refuses INSTANTLY, shows why, and stays (no 30 s stall, no loop).
 * It still does NOT boot a dirty Orbis -- that needs relocating the gather window off the
 * wired 0x6000000 (the next, separate kexec.bin experiment). Cold, block-free boot is the
 * reliable path today. The one-unified-log + full-write-permissions pass is the build after.
 */
/* b311: BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1) because it carries b310's loader
 * (kexec.bin 6036cb43, the never-freeze reservation + guard) UNCHANGED -- still differs
 * from the frozen known-good, so the gate flags it, but the loader bytes are b310's,
 * already proven to never freeze. No "harder reclaim/flush" was added: b310's logs show
 * the destination 0x6000000 is wired, so reclaim fails fast and flush cannot move it;
 * the real dirty-state fix is relocating the load address (a separate experiment). What
 * b311 changes vs b310 is the eboot (launcher + payload) and the HDD overlay:
 *   CORE -- the boot outcome is now shown on HDMI 100% of the time Orbis survives a
 *   failed start (which, thanks to b310's guard refusing instead of jumping when doomed,
 *   is every dirty-state "no free block" refuse). The payload no longer reboots before
 *   the ARM commit (boot-payload.c: only stage >= 8 reboots); before ARM Orbis -- and its
 *   HDMI output -- is still alive, so the launcher paints the reason (plain-English code,
 *   what to do, "[attempt #N]") on its own panel, holds it ~15 s, then warm-reboots to
 *   Orbis itself (boot-stage.c fail_hold). One failure emitter feeds both launcher.log
 *   and the on-screen panel, so they never disagree; a persisted /logs/attempts count
 *   gives the attempt number. b310 rebooted without showing why because the payload
 *   rebooted out from under the launcher -- fixed here.
 *   OVERLAY (post-/init, cannot touch the pre-/init boot path): atv-game-perf (pin the
 *   CPU governor to performance for MLBB), atv-stay-awake (keep the display on; never trip
 *   the KEYCODE_SLEEP system_server hang), atv-usb-storage (mount USB mass storage present
 *   at boot into Android), atv-mem-tune (raise vm.swappiness so cold pages compress into
 *   the 1 GiB zram instead of thrashing the HDD), atv-ui-tune (snappier TV UI via
 *   animation scales). All late_start + oneshot, kill-switched, universal, no watcher/heal.
 * b310: BOOT EXPERIMENT (ATV_BOOT_EXPERIMENT=1) -- the ONLY change vs b309 is the
 * loader (kexec.bin); the HDD overlay, initramfs and the other four boot files are
 * b309 byte-for-byte, so every b309 feature (audio picker, DualSense/DS4 audio,
 * TV+pad fan-out, atv-audio-boot) ships unchanged. May not boot: needs a cold-boot
 * A/B from a block-free state; b309/known-good stays on the console as fallback.
 * Fix (loader-source/.../kexec.c): the transition stub gathers the kernel into a
 * FIXED destination [ATV_KERNEL_DEST, dest_end) that the loader never reserved, so a
 * busy/fragmented Orbis holding live pages there made the gather clobber them and
 * Linux died before /init (the "no free block" deaths: no free block -> 7 of 8 died).
 * b310 reserves that whole window up front via kernel_alloc_contig_in (it can only
 * land at ATV_KERNEL_DEST; M_WAITOK also makes Orbis RECLAIM the range), so the gather
 * owns its destination. Never-freeze guard: if the destination cannot be reserved AND
 * no free block exists, prepare refuses with ENOMEM (rc 12) BEFORE arming the jump, so
 * the runner shows the "could not reserve startup memory; installation preserved"
 * notice and warm-reboots to Orbis instead of freezing on a blue screen -- a full
 * power-off then clears the fragmentation. Payload kept under the 1024241 B ceiling by
 * trimming UART-only diagnostic strings (no boot-behaviour change); loader rebuild is
 * byte-reproducible in the pinned Docker toolchain (unchanged source == known-good).
 * b309: b308 boot files byte-for-byte + a 15-char launcher stamp + HDD overlay only.
 * Overlay: DualSense/DualShock audio ships as a tool (atv-pad-audio, static, built with
 * its codecs) and the output picker atv-audio-out -- HDMI (default, stock path), the
 * DualSense, or both at once via the snd-aloop loopback + router (T31/T32, proven live
 * 2026-12-28: full chain to the pad, and TV+pad fan-out 74.4 s, 0 gaps/underruns). Wired
 * to boot here: atv-audio-boot (late_start, oneshot) applies the saved
 * persist.atv.audio.out once at sys.boot_completed so the chosen output comes up out of
 * the box. No heal, no watcher: there is no connect hook on this platform, so a pad
 * output re-applies when the picker is run with a pad connected (Settings UI later).
 * b308: b307 boot files byte-for-byte + a launcher text change + HDD overlay only.
 * Launcher: every screen and log line says Android TV instead of Linux (ATV_OS_NAME).
 * Overlay: the kernel log relay runs (atv-log -k ended under Android's mksh at the
 * "shift" with no arguments left, so b306/b307 never relayed a line); kernel warnings
 * and errors from before the relay starts are written to boot.log; read-ahead 128 KB on
 * every block layer, set by atv-storage at post-fs-data (the base image's 512 KB loop in
 * tweaks2.sh removed: a cold app start read 3x the data and took ~40 % longer, live A/B
 * on b307). */
/* b307: b305 boot files byte-for-byte (MSI-off back to 0: b306 died twice, both from
 * "no free block" launches) + a launcher UI change + HDD overlay only. Launcher: the boot
 * panel is the bottom band again (the TV picture stays visible) with one title and one
 * normalized row per stage; stages 7-9 no longer print multi-line CRC/profile blocks
 * (all of that stays in launcher.log, handoff-armed.log and boot-screen.log). Overlay:
 * the base image's /vendor/brtdtv scripts, which /system/etc/init.sh bootcomplete
 * sources as root, replaced by PS4 copies: tweaks.sh without "pm disable/enable
 * com.android.bluetooth" (the "change com.android.bluetooth" kill on every boot, T5);
 * tweaks2.sh without dirty ratios 80/50, sync + drop_caches, MTU, IGMP, thermal trip or
 * MAC changes (T13, T7); mount.sh does nothing (no USB, no remounts). atv-storage bounds
 * writeback at post-fs-data (16/64 MiB) and logs iowait after boot (T13); atv-boot-times
 * logs how long init.sh bootcomplete held init (106-121 s before, T19); the boot report
 * lists modules through /sys/module. b306's overlay (kernel log relay, BT timeline) gets
 * its first boot here.
 * b306: ANNOUNCED BOOT EXPERIMENT on b305: the stock linux-1024mb MSI-off step (Baikal
 * funcs 0-7, between IOMMU off and the VRAM/GPU reset), ATV_STOCK_BAIKAL_MSI 1, nothing
 * else. Why: 8 of 9 launches died pre-/init when Orbis had "no free block" at launch,
 * including b302 itself (booted first try earlier from a "block free" state), so the
 * console's state decides; the stock loader, which boots from dirty states, quiesces the
 * southbridge devices and ours did not. The payload grows past 1,024,241 B; that limit
 * came from b283-b286, whose deaths the state explains as well (size guard overridden).
 * Read every launch together with its free-block line (b305 booted from one, so the
 * line is a correlate, not the cause). Plus HDD overlay only (runs after /init, so the
 * pre-/init verdict stays clean): atv-kmsg (error-level kernel lines through the one
 * emitter while Android starts, raw console quiet), loaded-module checks through
 * /sys/module (b305 logged "grep: /proc/modules: Invalid argument"), and a Bluetooth
 * timeline line (b305: ON, user unlocked +4.9 s, the app's unlock handlers +14.3 s,
 * killed for "change com.android.bluetooth" 75 ms later).
 * b305: announced launcher experiment (eboot UI only) on top of b304: the boot panel's
 * on-screen log box has fixed slots from stage 1 on (status 1 line, detail 2 lines, log
 * 9 lines at 26 px), so it no longer moves or cuts the stage 7-9 text to 5 lines.
 * Linux boot files (kernel, initramfs, bootargs, payload, kexec) byte-identical to b302.
 * b304: b302 boot files byte-for-byte + HDD overlay only. The one emitter ported from
 * ps4-linux-pro: atv-log stamps every line ([date time], or [T+Ns] before the clock is
 * set), gives it a level (info/warn/error, Nazky marks on HDMI before the UI starts),
 * never logs an empty line, writes kernel log + logcat + /data/misc/atv/boot.log (one
 * file per boot, the previous one kept). Every overlay step runs through atv-run, so
 * its stray output becomes warnings and its result (ok / failed / signal + seconds) is
 * logged. Bluetooth: atv-bt-status logs what changed in the Bluetooth app's saved
 * components since boot (Android killed the stack for a "package change"), read-only.
 * b303: b302 boot files byte-for-byte + HDD overlay only (b302 BOOTS, margin 15.8 s,
 * bpfloader 0.25 s). Bluetooth still ended OFF: Android killed the stack ~120 ms after
 * user 0 unlocked ("change com.android.bluetooth") and every restart aborted stopping the
 * Storage Module. Diagnostics for the real fix: atv-logbuf (4 MiB log buffers from
 * post-fs-data), atv-bt-status says why on a problem, atv-boot-times (per-boot timing line),
 * scripts/atv-pull-boot-logs.sh (one way to pull boot logs + margin).
 * b302: b301 boot files byte-for-byte + HDD overlay only. b301 rebooted on the HDMI
 * failsafe (no frame 45 s after graphics start): fbcon drew bpfloader's 4,174 verifier
 * lines (15.7 s) and atv-bt-power held init 5.7 s. atv-console draws only warnings and
 * errors from post-fs-data on; atv-log writes single messages to the kernel log so overlay
 * steps survive a failed boot; scripts/atv-boot-timing.sh reports the failsafe margin.
 * b301: b299 boot files byte-for-byte + HDD overlay Bluetooth on every boot, strict
 * order (proven live on b299): atv-bt-power (exec_start at post-fs-data: EMC power-cycle
 * of the 88W8897 + card reset -> Linux firmware, controller power-save off so the
 * DualSense pairs), then the Wi-Fi handoff, then the framework. atv-bt-heal removed.
 * (b300 = MSI-off loader experiment, never shipped: payload over the ceiling.)
 * b299: b298 boot files byte-for-byte + HDD overlay Bluetooth focus: atv-bt-heal
 * (rebind only SDIO fn2 when btmrvl's first start failed, ported from linux-pro),
 * atv-wifi-powersave (power-save off protects the shared BT firmware), atv-boot-report
 * (BT/SDIO boot lines), the one logger atv-log.
 * b298: DIED pre-/init once with boot files byte-identical to b296 (which booted on
 * try 2): pre-/init deaths happen with unchanged boot files, so b297's verdict on the
 * wlanbt reset is unproven (kept off).
 * b298 was: b296 boot files byte-for-byte (ATV_WLANBT_RESET back to 0) + HDD overlay
 * atv_wifi_stainfo.ko (Wi-Fi signal bars, proven live on b296) + handoff logs to logcat.
 * b297: DIED pre-/init twice (2nd from a full power-off): no HDMI, no logs, no network.
 * (b298 later died with unchanged boot files: this alone does not prove the reset.)
 * b297 was: b296 + loader kern.wlanbt(0x2) under MINIMAL (ATV_WLANBT_RESET 1) so Linux
 * loads fresh 88W8897 FW and Bluetooth can start (only payload change; never tested
 * cleanly: b234 died of another cause, b283/b284 of long stamps). HDD overlay:
 * atv_wifi_stainfo.ko (Wi-Fi signal bars) + handoff logs to logcat.
 * b296: b295 + HDD overlay Wi-Fi handoff (atv_wifi_netns.ko sets WIPHY_FLAG_NETNS_OK
 * on the live wiphy; atv-wifi-handoff.rc moves the radio into Android at post-fs-data).
 * Kernel, initramfs and payload byte-identical to b295 (live-proven on b295 2026-12-27).
 * b295: FROZEN initramfs (b281/b287 bytes) + launcher notification + boot status on
 * last slide + installer syncs ndk-translation.tar.gz in MINIMAL mode; PS4 additions
 * (detected device name, zram) ship on the HDD via hdd-overlay. b294 initramfs changes dropped.
 * b294: b293 + launcher notification "PS4 Android TV Booting" + boot status drawn
 * on the last app slide (no black text screen) + start script loads modules from
 * /lib/modules/$(uname -r) (no hard-coded 6.15 path). Build: scripts/atv-build-k1.sh.
 * b293: b292 with the handoff countdown back to 12/8 s (b292 died after the
 * jump, before /init). Same initramfs as b292 (trim + identity + zram).
 * b292: first batched build (user: 3+ to-do items per build): b291 trim +
 * launcher countdown 12/8 -> 5/2 s + detected device identity (Sony PS4 Pro Baikal,
 * fingerprint kept) + 1 GiB zram swap from the start script.
 * b291: b289 minus dead 6.15 modules (xt_quota2.ko, psx_mts_net.ko under lib/modules/6.15*)
 * to make headroom under the initramfs size ceiling. Shrink only.
 * b290: DIAGNOSTIC — b289 + ~2 KB comment lines in androidtv-ps4.rc (no function).
 * Fails => initramfs size ceiling; boots => rc content (sshd) was the trigger.
 * b289: DIAGNOSTIC — b287 but initramfs = this account's repack of b281 content (no rc change,
 * 10,204,784 B vs b281 10,204,968 B). b288 (+sshd rc, repacked) died pre-/init.
 * b288: b287 + atv_sshd boot service ONLY (one change). 15-char stamp.
 * b287: b286 with a 15-char build id (same length as b281's "1.1-b281-quota2").
 * b281 stamp rebuilt here = byte-identical eboot/payload (1,024,241 B); longer ids grew the
 * payload (+32 B) and b283-b286 all died pre-/init. Tests: id/payload length is the trigger.
 * b286: A/B — b281 kernel + b281 initramfs byte-exact (original androidtv-ps4.rc);
 * only eboot stamp differs from b281. b285 (rc +3 services) died pre-/init.
 * b285: A/B — b284 with the ORIGINAL b281 kernel (bzImage.b281-running). b283+b284
 * (my mwifiex kernel) both died pre-/init with no HDMI; b285 boots => my kernel is at fault.
 * b284: b283 minus ATV_WLANBT_RESET (b283: no HDMI/no network after jump — wlanbt
 * reset under MINIMAL suspected, as b234). Keeps mwifiex netns patch + rc services.
 * b283: b281 + loader wlanbt(0x2) reset under MINIMAL (ATV_WLANBT_RESET) so Linux
 * loads fresh 88W8897 FW and Bluetooth starts; rc: atv_sshd (root SSH :22),
 * atv_zram (1 GiB swap), atv_orient (phone apps upright, letterbox 1.01).
 * (b282 skipped: ambiguity with the quota2 build number.)
 * b281: b280 + xt_quota2 (+LOG) built into the 5.4 kernel (netd global alert;
 * b280 system_server died every ~5 s on bandwidthSetGlobalAlert), boot-complete
 * wait 900 s on first start / 420 s after, system_server crash-loop breaker. */
/* b280: b279 + loader stock-parity Baikal cleanup (ATV_MINIMAL_STOCK_BAIKAL 1):
 * IOMMU off + VRAM + GPU softreset, as the linux-1024mb loader that boots Arch
 * cleanly even after dirty ATV runs. Goal: no sdma0 -110 / no cold power needed.
 * b279: b278 kernel + crash-loop breaker in androidtv-ps4-start: a watched
 * service that really crashes (signal != 9 or exit != 0) 4x in 60 s gets its
 * crash evidence saved to crash-loop.log, then it and its onrestart chain are
 * ctl.stop-ped (b278: surfaceflinger SIGABRT cycled the framework 30x).
 * b278: b277 runtime + kernel rebuilt from the pinned b273 config + net set
 * only (b277 kconfig drifted: USB-net/MII off, MEDIA/CEC on -> no HDMI, no /init).
 * b277: K1-0 kernel rebuilt with DUMMY/MACVLAN/TUN + full netd netfilter
 * (NF_CONNTRACK/NF_NAT, xt matches/targets, raw/security tables, xfrm, tc).
 * b276 reached Android init launch; android-child.sh died on
 * `ip link add dummy0 type dummy` (no CONFIG_DUMMY). dummy0/macvlan now non-fatal.
 * b276: b275 + replace grep /dev/kmsg (never EOF — the real b274 hang after
 * the HDD .txt copy) with dmesg | grep.
 * b275: b274 + HDD log fix — DM_DISABLE_UDEV=1 (libdevmapper udev-cookie
 * wait hung cryptsetup after "Early logs"), timeouts on cryptsetup/mount,
 * no concurrent ps4-early-log loops. Same in androidtv-ps4-start.
 * b274: b273 kernel+initramfs with the exact b265 ATV cmdline (EDID back,
 * no acpi=noirq/clocksource/dpm0/noncq). b273 = self power-off, no logs.
 * b273 K1-0: neocine 5.4.247-neocine-1.1-mts-android (the kernel that reaches
 * /init + HDMI on this Pro: b237/b239/b265 + linux-pro Arch) + Android kconfig
 * (binder/binderfs, quota, cpusets, veth, iptables, SELinux, ION, squashfs).
 * Profile android-pro-54: linux-pro bootargs + runpm=0 + Android tokens, vram 1024.
 * Loader = G2 (configure_vram only) exactly as b265 (last full Yes).
 * Init: amdgpu builtin guard (no 6.15 insmod). b272 (6.15 + 0002r) = No. */
#define ATV_L1_PREJUMP_DRY_RUN 0  /* loader-cflag */
#define ATV_L2_SKIP_MTRR 0  /* loader-cflag */
#define ATV_L2_SKIP_ORBIS_IDENT 0  /* loader-cflag */
#define ATV_L2_SKIP_PAGE0_MEMSET 0  /* loader-cflag */
#define ATV_SKIP_GPU_FW 0  /* loader-cflag */
#define ATV_SKIP_GPU_FREQ 0  /* loader-cflag */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
/* b283: reset Marvell WLAN/BT before jump even in MINIMAL (see linux_boot.c). */
#define ATV_WLANBT_RESET 0  /* loader-cflag */
/* Stock linux-1024mb Baikal step missing from ours: MSI off on funcs 0-7 (see linux_boot.c).
 * b306 tried it but BOTH deaths were "no free block"/code-12 STATE failures (confounded) — MSI-off
 * was never tested on a real handoff. b320 land-without-reserve removed the code-12 refuse, so the
 * dirty handoff now JUMPS (field 2026-12-30: reached stage 9, released display, died before /init —
 * the stock-loader dirty wall). Un-quiesced SATA/xHCI DMA can corrupt the gathered kernel at
 * [0x6000000, dest_end); the stock loader disables MSI on funcs 0-7 and we did not. Enable it now
 * (finishes the stock-loader device-cleanup port). ON. */
#define ATV_STOCK_BAIKAL_MSI 1  /* loader-cflag */
/* b320 follow-up (dirty boot proven non-deterministic 2026-12-30: attempt 1 booted — dmesg /init
 * at 14.6s — attempt 2 froze pre-/init, identical bytes). MSI-off stops interrupts but NOT in-flight
 * bus-master DMA, the leading corruptor of the unreserved gather window. Clear PCI Command bit2
 * (Bus Master Enable) on Baikal funcs 0-7 before the gather — stops SATA/xHCI/SD(Wi-Fi/BT) DMA; the
 * kernel re-enables per-device via pci_set_master. Piggybacked in the MSI loop (payload at ceiling).
 * 0 => identical to the MSI-only build.
 * RESULT 2026-12-30: did NOT fix it — froze pre-/init from a fresh reboot. The
 * death is not (only) device DMA into the gather window. Reverted to 0 to free
 * payload room for the CMOS checkpoint diagnostic (boot-control.h) that localises
 * the death (QUIESCE vs THUNK/at-lretq) across a hard-power recovery. OFF. */
#define ATV_STOCK_BAIKAL_DMA_OFF 0  /* loader-cflag */
#define ATV_MINIMAL_GPU_VRAM 1  /* loader-cflag */
#define ATV_MINIMAL_GPU_SOFTRESET 0  /* loader-cflag */
#define ATV_MINIMAL_GPU_SDMA_RESET 0  /* loader-cflag */
#define ATV_MINIMAL_STOCK_BAIKAL 1  /* loader-cflag */
#define ATV_ORBIS_GPU_CLEAR 0  /* loader-cflag */
#define ATV_ORBIS_GPU_HALT 0  /* loader-cflag */
/* b320: port the stock loader's "land at a fixed window, never reserve it" dirty-boot behaviour.
 * When no Orbis reservation of the gather window is free (dirty-console code 12), gather the kernel
 * at the fixed ATV_KERNEL_DEST anyway instead of refusing (kexec.c). Safe: staged sources + control
 * structs are provably disjoint from the dest window and Orbis is dead at gather time; atv_valid_range
 * still proves it and fails EINVAL on any violation. 0 => b316 loader byte-identical.
 * SUPERSEDED by ATV_RESERVE_IMAGE_ONLY (below): land-without-reserve booted dirty ONCE then froze
 * repeatedly (non-deterministic) — the kernel ran in the FIXED 0x6000000 window, which on a dirty
 * console can collide with a live page/DMA target. OFF now. */
#define ATV_LAND_WITHOUT_RESERVE 1  /* loader-cflag */  /* b331: ON — the ONLY config that ever booted dirty */
/* b320r (ACTIVE): the FAITHFUL port of the stock ps4-linux-loader's dirty-boot model
 * (root cause 2026-12-30, docs/BAIKAL-BOOT-EXPERIMENT-LOG.md "ROOT-CAUSE DISCOVERY").
 * The stock loader boots dirty EVERY time because it reserves only the ~9 MiB COMPRESSED
 * image + initramfs and lets the RELOCATABLE kernel (relocatable_kernel=1, init_size
 * 40,333,312 B, image file 9,606,656 B) decompress its 38.46 MiB init_size workspace into
 * free e820 RAM ITSELF after the jump — when Orbis is dead and all low RAM is one free
 * region. It never asks a live, fragmented Orbis for one big contiguous block. Our fork
 * instead reserved/gathered the full 38.46 MiB init_size at a fixed window while Orbis was
 * alive+fragmented -> code 12 -> land-without-reserve -> non-deterministic freeze.
 * With this flag, kexec.c reserves ONLY the ~9 MiB compressed image and the ~14 MiB
 * initramfs as Orbis-PLACED (kmem_alloc_contig hands out currently-free memory, so NOT a
 * live DMA target) contiguous blocks — the initramfs ABOVE the decompression workspace so
 * the kernel never decompresses over it — and jumps to the Orbis-placed kernel block. 23 MiB
 * in two blocks reserves where 52 MiB does not (clears code 12), and the kernel runs in an
 * Orbis-placed block instead of the fixed 0x6000000 window (attacks the non-determinism).
 * ONE change vs the b320 land-without-reserve build. Stamp stays "stockl" (restamp only when
 * told). 0 => fall back to the b313+ reserve/relocate/decouple/land-without-reserve cascade. */
#define ATV_RESERVE_IMAGE_ONLY 0  /* loader-cflag */  /* b331: OFF — proven 0% on dirty (b330 FreeMap: no >=2 MiB hole anywhere) */
