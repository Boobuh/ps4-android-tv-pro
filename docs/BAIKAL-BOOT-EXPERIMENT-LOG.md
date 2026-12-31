# Baikal Pro boot — experiment log (black HDMI / white LED)

Living record of **PKG builds**, **kernel/loader changes**, and **console FTP evidence**.  
Symptom: `launcher.log` through kexec **stage 9 / state=2**, then **no** `bootstrap.log` / `progress.log` until power cycle.

**Do not duplicate work:** before any new PKG, read **ruled out** below + **Baikal quiesce matrix** + machine state [`BAIKAL-QUIESCE-MATRIX.json`](BAIKAL-QUIESCE-MATRIX.json).  
`bash scripts/android-tv-baikal-quiesce-cell.sh status` refuses to re-ship cells marked `no`.

**Console:** CUH-7216B-class Baikal Pro, FW **11.00**, **4G VRAM** profile 0.  
**FTP check:** `bash scripts/android-tv-console-check-all-logs.sh`  
**Boot sync verify:** `bash scripts/android-tv-console-verify-boot.sh`

Related: [KERNEL-BOOT-FAILURE-MODES.md](KERNEL-BOOT-FAILURE-MODES.md), [BAIKAL-PRO-KERNEL-BLOCKER.md](BAIKAL-PRO-KERNEL-BLOCKER.md), [BAIKAL-INITRAMFS.md](BAIKAL-INITRAMFS.md), [BAIKAL-BOOT-LOGGING.md](BAIKAL-BOOT-LOGGING.md).

---

## 2026-12-30 — b320: code 12 SOLVED (land-without-reserve); dirty wall is now pre-`/init`

Loader-only experiments on the **forked kexec** (the b316 loader that reached Android),
kernel+initramfs frozen, `kexec.bin` the only changed boot file. Abandoned the b320
*stock-loader delivery* (it kexec'd dirty but the Arch-tuned blob early-hangs the Android
kernel — dead end).

- **b320 `ATV_LAND_WITHOUT_RESERVE=1`** (dirty test 1, field): console confirmed dirty
  (`launcher.log` `Old single-block method: no free block ... (code 12)`), yet the loader did
  **NOT** refuse — staged 5+5 pieces, `layout_ok=1`, `image_pa=0x6000000`, reached **stage 9**,
  released display, jumped (`kexec-prep.log state=2 rc=0`). Result: **blue-white, died before
  `/init`** (`No bootstrap.log`). ⇒ **code 12 refuse is gone**; the boot now reaches the same
  jump a clean boot does, then hits the stock-loader dirty wall. Safe by construction: staged
  sources + control structs are disjoint from `[ATV_KERNEL_DEST, dest_end)` and `atv_valid_range`
  re-proves it (EINVAL on any violation). Loader strings `ATV land-no-reserve @%llx` confirmed in
  the shipped `kexec.bin`; `kexec-flags.json` `ATV_LAND_WITHOUT_RESERVE=1`.
- **b320 `+ ATV_STOCK_BAIKAL_MSI=1`** (dirty, field 2026-12-30): **★ Android BOOTED once on a
  dirty console — first time ever** (dmesg: `/init` at 14.6s, amdgpu/HDMI/USB/SATA healthy). BUT the
  SAME PKG then **FROZE pre-`/init` on the next two boot attempts** (identical bytes): attempt 2 after
  an Instagram hang+reboot, attempt 3 after sitting a while in the GoldHEN/Orbis menu. ⇒ **dirty boot
  is NON-DETERMINISTIC, ~1/3** — MSI-off is NOT sufficient. Both freezes reached stage 9, released
  display, jumped (`image_pa=0x6000000 layout_ok=1`), died in the unobservable `[jump → ~13s]` window.
  Clue: **"sitting a while" → fail** = the longer Orbis runs, the more it fragments RAM and leaves
  device DMA descriptors pointing into the UNreserved gather window `[0x6000000, dest_end)`. MSI-off
  kills interrupts but NOT a device already holding a DMA descriptor into that window. Payload
  1,023,601 B. Matches [`project_preinit_deaths_nondeterministic`]. See the DMA-off follow-up below.
- **b320 `+ ATV_STOCK_BAIKAL_DMA_OFF=1`** (SHIPPED 2026-12-30, **PENDING field test**): one clean
  change over the MSI build — before the gather, clear **PCI Command bit2 (Bus Master Enable)** on
  Baikal funcs 0-7 (ACPI/Ethernet/SATA/SD-Wi-Fi-BT/PCIe/DMA/DDR3/xHCI), piggybacked in the MSI loop.
  Directly targets the "sitting a while" corruptor: stops in-flight bus-master DMA from writing into
  the gathered kernel post-gather (the kernel re-enables per device via `pci_set_master`). Payload
  1,024,241 B (== ceiling, fits). Stamp unchanged `1.1-b320-stockl`. Hypothesis-driven blind fix —
  the jump→13s window is still unobservable, so if this does not make dirty boot reliable the next
  step is observability (UART serial, or a hard-power-surviving pre-`/init` checkpoint), not another
  blind quiesce guess.
- **Post-boot (not a boot blocker):** launching Instagram (heavy) → black screen + network drop
  (hard framework hang, reboot needed). Likely OOM / `system_server` watchdog. Pull dmesg+logcat
  next time to confirm.

See [BAIKAL-PRO-KERNEL-BLOCKER.md](BAIKAL-PRO-KERNEL-BLOCKER.md) "CURRENT BLOCKER (b320+)".

---

## What is ruled out (do not re-test blindly)

| Layer | Evidence |
|-------|----------|
| GoldHEN / BinLoader | Payload **991217 B**, delivery **errno=0** |
| `kexec_load` / layout | `kexec-prep.log` **stage=9 rc=0**, **state=2**, **layout_ok=1** |
| Stale HDD boot/ (when verify on) | **Boot verify 5/5** + `package-build-id` matches PKG |
| Initrd above 48 MB header cap | `initrd_addr_max=0x7fffffff` patched; **high vs low staging** both fail (b164 low @ 0x18MB) |
| Wrong Pro VRAM first | `vram_mb=4096`, `packed_vram=0x344c1000` |
| Profile/cmdline roulette as root fix | Profile **0** neocine-like `bootargs.txt`; still no Linux logs (b151+) |
| Orbis-only boot refresh | User had **b157** kernel on disk while newer PKG uploaded — fixed by **boot verify** + install once (b159+) |
| **b166 decompress-only** (TDX/SEV/unaccepted-mem + `tdx_early_init` skip on kexec) | **2026-11-29** console: handoff OK, **still no** `bootstrap.log` |
| **Cmdline `nokaslr` alone** | **b165+** on profile 0; KASLR bits in header may still matter |
| **b167 decompress KASLR header clear** | **2026-11-29** console b167: kexec **9 rc=0** low initrd — **no** `bootstrap.log` |
| **SME skip in head64 (b167 draft)** | No `sme_enable` anchor in this 6.15 tree — do not re-apply that inject path |
| High initrd only / low initrd only as sole lever | **b164** low + **b168** high @ `0x8600000` both failed with good kexec |
| **b167 KASLR header bits only** | Console tested — still no `bootstrap.log` |
| **b169 `choose_random_location` skip only** | Console b169 — still no `bootstrap.log` |
| **b170 decompress-min** (VGA/sanitize/RSDP/relocs skip) | **2026-11-29** FTP `022146`: verify 5/5, high `0x8600000`, kexec **9 rc=0**, kernel `0x7e74acb2` — **no** Linux logs |
| **b176 loader e820 preserve** | **2026-11-29** FTP `050212`: kernel `0x6c01e78d`, kexec **9 rc=0** — **no** `bootstrap.log` |
| **b177 head_64.S verify_cpu skip** | **2026-11-29** deep pull: kernel `0x6af94902`, initrd `0xb99f1948`, verify 5/5, kexec **9 rc=0** — **no** `bootstrap.log` |
| **b178 probe initramfs (~7 MB)** | **2026-11-29 ~06:32** deep pull: kernel `0xaf27d97a`, initrd `0xf7a5834d`, verify 5/5 — **no** `bootstrap.log` → **not** huge-initrd-only; death is **pre-`/init`** |
| **b179 skip decompress validate** | **2026-11-29** post-install pull: kernel `0xd9c54f60`, initrd `0x6bd71068`, verify 5/5 — **no** `bootstrap.log` |
| **b180 head64 SME/KASAN skip** | **2026-11-29 ~07:23** pull: kernel `0xf9d8ea2f`, verify 5/5 — **no** `bootstrap.log` |
| **b181 trampoline + decompress console (partial inject)** | **2026-11-29 ~08:37** deep pull: kernel `0xcc33a46d`, verify 5/5 — **no** `bootstrap.log`; shipped image still ran `clear_bss`/`clear_page` |
| **b182 skip copy_bootdata / IDT / top_pgt** | **2026-11-29 ~09:03** pull: kernel `0x94bd65ad`, initrd `0xc6c55582`, verify 5/5 — **no** `bootstrap.log` |
| **b183 skip `cr4_init_shadow` + restore bootdata path** | **2026-11-29 ~09:25** pull: kernel `0xc4a726db`, initrd `0xd7045719`, verify 5/5 — **no** `bootstrap.log` |
| **b184 restore `clear_bss` on kexec** | **2026-11-29 ~09:41** pull: kernel `0x98b58f3b`, initrd `0xf61a6988`, verify 5/5 — **no** `bootstrap.log` |
| **b186 skip decompress console + guard printk** | **2025-12-02** deep pull: kernel `0x3494635a`, initrd `0x83589b59`, verify 5/5 — **no** `bootstrap.log`; white LED / no HDMI |
| **b187 skip head64 early_printk + bootargs earlycon only** | **2026-12-02** deep pull: kernel `0x92cd036a`, initrd `0x1d38ffdb`, kexec **9 rc=0**, verify 5/5 — **no** `bootstrap.log`; white LED / no HDMI. **Incomplete:** `baikal-cmdline.fragment` still had `earlycon=…0xC890E000` |
| **b188 strip builtin earlycon** | **2026-12-03** deep pull: kernel `0x273ca34c`, initrd `0x5431b617`, verify 5/5, kexec **9 rc=0 state=2** — **no** `bootstrap.log`; white LED. earlycon-alone **ruled out** |
| **b189 uart no-op + HPET poke + GPU udelay** | **2026-12-03** deep pull: kernel `0xbdbcc5a8`, initrd `0x78dbe9ab`, verify 5/5, kexec **9 rc=0 state=2** — **no** `bootstrap.log`; white LED. **Suspect:** Baikal HPET MMIO zeroing (tihmstar leaves it disabled) |
| **b190 no Baikal HPET poke** | **2026-12-03** deep pull: stamp **b190**, kernel `0xbdbcc5a8`, initrd `0x885e6aa4`, verify 5/5, kexec **9 rc=0 state=2** — **no** `bootstrap.log`; white LED. HPET-alone **ruled out** |
| **b191 skip quirks + eeply GPU** | **2026-12-03** deep pull: stamp **b191**, kernel `0x5281bb77`, initrd `0x8c9a6a32`, verify 5/5, kexec **9 rc=0 state=2** — **no** `bootstrap.log`; white LED. quirks-skip + eeply **ruled out** as sole fix |
| **b192 acpi=off + scratch** | **2026-12-03** deep pull: stamp **b192**, kernel `0xb08ddaec`, verify 5/5, kexec **9/state=2**, **stage=11**, scratch **`0x08c330c2` (not ATV1/2/3)** — **no** `bootstrap.log`. acpi=off **ruled out**; hang likely **pre-thunk GPU/VRAM MMIO** |
| **b193 skip Baikal GPU/VRAM** | **2026-12-03** deep pull: stamp **b193**, verify 5/5, kexec-prep **9/state=2**, scratch **`0xc87425b3` (not ATV0–3)**, **no** `bootstrap.log`. GPU-skip alone **ruled out** (scratch after power-cycle is weak evidence) |
| **b194 skip Baikal MSI** | **2026-12-04 ~15:41** deep pull: stamp **b194**, verify 5/5, kexec-prep **9/state=2**, scratch **`0xd21e0a60` (not ATV*)**, **no** `bootstrap.log`. MSI+GPU skip **ruled out** |
| **Full initramfs not sole cause** | b178 probe + b179–b180 on full ~10 MB initrd — same pre-`/init` death |
| **b198 probe + HDD/tty0 (cell 4, current kernel)** | **2026-12-07 ~00:14** deep pull: stamp b198, initrd `0x058eee3f` (~7 MB), verify 5/5, kexec **9/state=2** — **no** `bootstrap.log` → still **pre-`/init`** |
| **b204 dual-mirror soft-power scratch** | **2026-12-07** installed `0xe4690ad6` / `0x762a2509`, kexec OK — NVS `0x1a85c579` + soft-RAM `0x1d4f50d9` both **not ATV*** → soft-power DRAM scratch **ruled out** as UART proxy |
| **Library v 01.14 after install** | Not a boot bug — SFO `APP_VER` was hardcoded; **b205**→01.15 still looked like 01.14 to user (Orbis tile cache / TITLE). **b206**→**01.16** + TITLE embeds APP_VER |
| **b205 VGA-zero alone on stock decompress** | **2026-12-07 ~03:50** stamp/CRC OK, kexec **9/state=2**, no bootstrap — **ruled out** |

**Milestone (b237, 2026-12-08 ~03:52):** **First proven `/init`** on this console via ATV kexec — R2 neocine rescue wrote `bootstrap.log`/`kernel.log`/`progress.log` (`phase=r2-pre-switch-root`, kernel `5.4.247-neocine-1.1`). Earlier R2 boots (b226+) likely also reached `/init` but the rescue cpio **did not log** to ATV paths (Arch.img `mnt_count=13` was a hint). **6.15 Android** probe builds (b178/b198–b201) still look **pre-`/init`**.

**Milestone (b280, 2026-12-23): FIRST ANDROID BOOT ANIMATION on the Baikal Pro.** b278 kernel (pinned b273 config + net set) + b279 runtime (crash-loop breaker) + loader stock-parity cleanup (`ATV_MINIMAL_STOCK_BAIKAL 1`: IOMMU off + VRAM + GPU softreset, actually compiled in after the kexec cache fix). Linux text on HDMI right away (GPU clean without a cold power cut, right after a dirty b279 run), then the Android boot animation. Key enablers: loader GPU reset (no more sdma0 -110), CONFIG_DUMMY/MACVLAN/conntrack, EDID cmdline, dmesg instead of grep /dev/kmsg.

**Milestone (b276, 2026-12-21, pulled 2026-12-22): Android `/system/bin/init` launch reached** — full HDD/storage/graphics setup on the 5.4 K1-0 stack; died in `android-child.sh` on `ip link add dummy0 type dummy` (kernel lacks CONFIG_DUMMY). Fix = b277 kconfig.

**Milestone (b274, 2026-12-21 ~05:30): FIRST SUCCESS — Linux reaches `/init` with HDMI on the full Android stack on PS4 Pro Baikal.** K1-0 kernel `5.4.247-neocine-1.1-mts-android` + Android 13 initramfs + exact b265 ATV cmdline (incl. `drm.edid_firmware=edid/my_edid.bin`, which the loader fills with the TV's real EDID) + G2 loader. HDMI log text seen by user (photo: amdgpu + EDID OK, /init at 14.87 s, then hang in the HDD-log step). Next: pull HDD logs (bootstrap/kernel/setup) → see how far Android userspace got.

**Milestone (b273, 2026-12-21):** **K1-0 shipped** — neocine 5.4 + Android kconfig + Android 13 runtime (first time the /init-capable kernel carries the full Android stack). Expect: HDMI fbcon + `bootstrap.log` rewrite; then Android boot or a userspace error in `setup.log`.

**Milestone (b272, 2026-12-21):** **S0 = 0002r calibrate parity on 6.15 Android → No** (white LED, no bootstrap.log). Next: **K1-0** (neocine 5.4 + Android kernel). Audit (roadmap § 10) found the one early path where 5.4 and 6.15 provably differ on this console: 5.4 never touches the Baikal EMC/WDT block (`ioremap` fails early → "Unable to measure TSC frequency, assuming default" in every working dmesg); 6.15 `early_ioremap` succeeds → WDT writes + unbounded spin in `setup_arch`. Also: K1-a/K1-b were false negatives (probe had no disk wait); b271 never reached the console (FTP failed).

**Milestone (b271, 2026-12-17):** **K1-o shipped** — port ps4-linux-pro proven bootargs + `neocine-1.1-mts` into ATV R2 (Nazky + stock-parity loader).

**Milestone (b269, 2026-12-14 ~22:44):** **R2 restore still No** — G2+runpm0; stamp OK; **orbis-pre-jump-cleared**; blue+white 15s hard (after b268 dirty). Next = stock linux-1024mb parity.

**Milestone (b268, 2026-12-14 ~22:15):** **K1-m nosdma CLEARLY BREAKS** — `ip_block_mask=0xffffffdf`; **orbis-pre-jump-cleared**; blue+white + 15s hard. Ban.

**Milestone (b267, 2026-12-14 ~21:57):** **R2 restore `/init` Yes; HDMI No** — stamp OK; neocine+Nazky+G2+runpm0; **byte-identical** to b265 (initrd `0x4d943cbe`, bootargs CRC match); `phase=r2-pre-switch-root`; **sdma0 -110** Fatal; user blue+white + **15s hard**. Class = **dirty GPU after b266**, not stack regression. Next = **AC unplug ~30s** then retry **same 01.77** (do not ship new cmdline yet).

**Milestone (b266, 2026-12-14 ~20:53):** **Android 6.15 return No** — clean O2 + G2 + runpm0; white / pre-/init / 15s hard. Ban further 6.15 O2 without new evidence. Leaves Gladius dirty for soft-reboot retries.

**Milestone (b265, 2026-12-12 ~11:26):** **HDMI Yes again** — `Initialized amdgpu 3.35.0`, fb0, no sdma -110; Nazky→**psxitarch Arch** (R2 by design). `amdgpu.runpm=0` + G2.

**Milestone (b264, 2026-12-12 ~10:59):** **`cg_mask=0`/`pg_mask=0` No** — pre-/init regression vs b263. Ban.

**Milestone (b263, 2026-12-12 ~10:42):** **`amdgpu.aspm=0` No for HDMI** — `/init` Yes again (pure G2 good); same **sdma0 -110** as b255.

**Milestone (b262, 2026-12-12 ~10:23):** **Orbis GPU halt-only No** — same pre-/init hang. **Any Orbis Gladius engine MMIO banned** (halt or softreset).

**Milestone (b261, 2026-12-12 ~10:08):** **Orbis GPU clear+softreset No** — same pre-/init hang as G1/K1-f even with Orbis IRQs live. Softreset banned everywhere.

**Milestone (b258, 2026-12-12 ~09:18):** **SDMA halt/reset No** — pre-/init hang. Ban kexec SDMA/GRBM softreset on this Pro (with G1).

**Clearly breaks:** [BAIKAL-CLEARLY-BREAKS.md](BAIKAL-CLEARLY-BREAKS.md) — quiesce/Orbis softreset, biosirq, amdgpu.msi=0, dpm0, …

**Closest working (anchor):** **b239** — G2 `configure_vram` only + neocine + Nazky rescue → **HDMI + Arch**. Later identical assets → sdma0 -110 (dirty GPU). Do not wander from this stack.

**Milestone (b257, 2026-12-12 ~09:03):** **`amdgpu.msi=0` No** — `/init` still Yes but GPU fails earlier (`cik_ih` **-22**). Anchor remains **b239** HDMI Yes (G2 VRAM-only); IRQ cmdline abandoned.

**Milestone (b256, 2026-12-12 ~08:52):** **`pci=biosirq` No** — regresses past K1-c `/init` (bootstrap stuck `orbis-pre-jump-cleared`). b239 already showed HDMI **with** the same PCI INT A warning → IRQ hint was wrong sole axis.

**Milestone (b255, 2026-12-12 ~08:14):** **R2 `/init` Yes again** via ATV kexec — `phase=r2-pre-switch-root`, kernel `5.4.247-neocine-1.1`, Arch.img present. HDMI still No: amdgpu GLADIUS **sdma0 ring test -110** (missing PCI INT A). Blue LED blink ≠ pre-/init white freeze. Android probe (K1-a/b) ruled out as `/init` path.

**Milestone (b239, 2026-12-08 ~04:26):** **HDMI + on-screen logs Yes** — G2 `configure_vram` only (no softreset). User saw live kernel/init output, then **psxitarch Arch** (R2 expected — neocine rescue `switch_root`s Arch.img, not Lineage). **Next:** **b240** Android 6.15.4 + Lineage initramfs with the same VRAM-only loader path.

### Narrowing map (what each failure eliminated)

| Hypothesis bucket | Tried (builds) | Status |
|-------------------|----------------|--------|
| Orbis / PKG / stale `boot/` | b159 verify, boot-install CRC | **Ruled out** — kexec reaches stage 9 |
| Initrd PA above header `initrd_addr_max` | b152–b157 guards, clamp in loader + bzImage | **Ruled out** as sole cause — still dies with valid CRC + `layout_ok=1` |
| Initrd **low** vs **high** staging | b164 low `0x1800000`, b168 high `0x8600000` | **Ruled out** as sole lever — both hand off cleanly |
| Cmdline / profile matrix | b151+, b165 `nokaslr`, b169 `panic=0` in assets | **Ruled out** as root fix on profile 0 |
| MTRR trim vs kexec MTRRs | b161 skip trim | **No Linux logs** — not root alone |
| pfn map / arena / cap `init_mem_mapping` | b162–b163, b165 `init_mem` no-shrink | **No Linux logs** |
| **Decompress stub** early exits (TDX/SEV/EFI/KASLR) | b166–b167 | **Ruled out** — still no `bootstrap.log` |
| **Decompress** `choose_random_location` | b169 | **Ruled out** — still no `bootstrap.log` |
| **Decompress** VGA + sanitize + RSDP + relocs on kexec | b170 | **Ruled out** — console 2026-11-29 |
| **Decompress** `console_init` / `init_default_io_ops` on kexec | b171–b173 | **Ruled out** — still no `bootstrap.log` |
| Physical **UART** on decompress markers | — | **Not run** — best next discriminator (HDMI needs `/init`) |
| Baikal quiesce GPU/VRAM MMIO | b193 | **Ruled out** as sole fix |
| Baikal quiesce MSI teardown | b194 | **Ruled out** — **2026-12-04 ~15:41** |
| Baikal quiesce IOMMU poke (`0xfc000018`) | b195 | **Ruled out** — **2026-12-06 ~23:24** FTP: stamp b195, verify 5/5, kexec **9/state=2**, **no** `bootstrap.log` |
| Baikal matrix cell 5 (IOMMU\|GPU, MSI off) | b196 | **Ruled out** — **2026-12-06 ~23:44** verify 5/5, kexec OK, no bootstrap |
| Baikal matrix cell 4 (GPU only) + HDMI bootargs | b197 | **Ruled out** — **2026-12-06 ~23:58** verify 5/5, kexec OK, no bootstrap |
| Probe initramfs on current kernel (cell 4) | b198 | **Ruled out** — **2026-12-07 ~00:14** still pre-`/init` |
| Baikal matrix cell 6 (MSI\|GPU) + probe | b199 | **Ruled out** — **2026-12-07 ~01:04** verify 5/5, kexec OK, no bootstrap |
| Baikal matrix cell 2 (MSI only) + probe | b200 | **Ruled out** — **2026-12-07 ~01:19** — **all 8 quiesce cells No** |
| feeRnt 6.15.4 DM/login amdgpu blackscreen | — | **Wrong layer** for pre-`/init` (Aeolia/Belize post-userspace) |

**Working set:** Orbis handoff OK; death is **early x86 after jump** (decompress→start_kernel) and/or last quiesce cell **2**. Loader quiesce almost closed.

### Baikal quiesce matrix (systematic — do not skip cells)

HPET poke is **always off** (b189). Three axes → **8 cells**. Driver: `baikal-quiesce.h` + `scripts/android-tv-baikal-quiesce-cell.sh`.

| Cell | Mask | IOMMU | MSI | GPU/VRAM | Build | Console `bootstrap`? |
|------|------|-------|-----|----------|-------|----------------------|
| 0 | `0x0` | — | — | — | b195 | **No** |
| 1 | `0x1` | Y | — | — | b194 | **No** |
| 2 | `0x2` | — | Y | — | b200 | **No** — 2026-12-07 ~01:19 verify 5/5, kexec 9/state=2, no bootstrap |
| 3 | `0x3` | Y | Y | — | b193 | **No** |
| 4 | `0x4` | — | — | Y | b197 | **No** — 2026-12-06 ~23:58 verify 5/5, kexec OK, no bootstrap (+ HDMI bootargs) |
| 5 | `0x5` | Y | — | Y | b196 | **No** — 2026-12-06 ~23:44 verify 5/5, kexec 9/state=2, no bootstrap |
| 6 | `0x6` | — | Y | Y | b199 | **No** — 2026-12-07 ~01:04 verify 5/5, kexec 9/state=2, no bootstrap |
| 7 | `0x7` | Y | Y | Y | b190/b191 | **No** |

**Order:** **ALL 8 cells No** (matrix CLOSED at b200). Next: early kernel minimal injects (b201), not feeRnt DM / not re-test quiesce.

**Per-cell ritual:**
1. `bash scripts/android-tv-baikal-quiesce-cell.sh next` (must be `untested`)
2. Ship / Package Install → open app → prefer **soft reboot**
3. `bash scripts/android-tv-console-check-all-logs.sh`
4. `bash scripts/android-tv-baikal-quiesce-cell.sh mark <cell> no|yes` **and** update this table + ruled-out

On-screen goal (b197+): `console=tty0` + no `modprobe.blacklist=amdgpu` so `/init` can print on HDMI once past the hang.

---

## Remaining test matrix (open cells only)

Machine state: [`BAIKAL-REMAINING-TEST-MATRIX.json`](BAIKAL-REMAINING-TEST-MATRIX.json).  
**Closed forever (unless new evidence):** quiesce 0–7, Orbis→stage9 handoff, initrd low/high as sole lever, profile ladder as root fix, soft-power DRAM scratch as UART proxy, builtin earlycon.

| ID | Axis | Experiment | Pri | Status | Why / how |
|----|------|------------|-----|--------|-----------|
| **O1** | Observe | **Physical UART** @ `0xC890E000` (9600 8N1) | **1** | **Open** | Only way to see last rung without `/init`. Do **not** re-enable builtin earlycon. |
| **O2** | Observe | Android `/init` + Lineage (not Arch) | **1** | **No (b243)** | Through b243 (=m) still `orbis-pre-jump-cleared` / 15s hard. |
| **K2** | Kernel | Force `DRM_AMDGPU=m` + rw early HDD logs | **1** | **No (b243)** | **2026-12-08 ~05:43** stage9 OK; CRC `0x0b421d6a`; still pre-/init. Builtin amdgpu **ruled out** as sole hang. |
| **K3** | Kernel | `nomodeset` on android-pro bootargs | **1** | **No (b244)** | **2026-12-08 ~05:57** stage9 OK; CRC `0x1d665d07`; still pre-/init. nomodeset **ruled out** as sole hang. |
| **K4** | Kernel | Strip `console=tty0` + `fbcon=*` (vs b243) | **1** | **No (b245)** | **2026-12-08 ~07:11** stage9 OK; still pre-/init. tty0/fbcon **ruled out** as sole hang. |
| **K5** | Kernel | `preempt=voluntary` (PREEMPT_DYNAMIC) | **1** | **No (b246)** | **2026-12-08 ~07:26** stage9 OK; still pre-/init. preempt=voluntary **ruled out** as sole hang. |
| **K6** | Kernel | `CONFIG_PSI=n` (neocine parity rebuild) | **1** | **No (b247)** | **2026-12-08** stage9 OK; CRC `0xe5163aee`; still pre-/init. PSI-off **ruled out** as sole hang. |
| **K7** | Kernel | `CONFIG_NO_HZ_IDLE=y` / `NO_HZ_FULL=n` | **1** | **No (b248)** | **2026-12-09 ~02:42** stage9 OK; CRC `0xb2da207f`; still pre-/init. NO_HZ_IDLE **ruled out** as sole hang. |
| **K8** | Kernel | `CONFIG_TICK_CPU_ACCOUNTING=y` / `VIRT_CPU_ACCOUNTING_GEN=n` | **1** | **No (b249)** | **2026-12-09 ~05:34** stamp b249; stage9/state2; CRC `0x297f19a6`; still `orbis-pre-jump-cleared`; 15s hard. Tick accounting **ruled out**. |
| **K9** | Cmdline | `maxcpus=1` on android-pro bootargs | **1** | **No (b250)** | **2026-12-09 ~05:49** stamp b250; launcher verify bootargs 421/`0x222f4996`; stage9; still pre-/init. maxcpus=1 **ruled out**. |
| **K10** | Cmdline | `tsc=reliable` | **1** | **No (b251)** | **2026-12-09 ~06:04** stamp b251; launcher 5/5; stage9; still pre-/init. tsc=reliable **ruled out**. |
| **K11** | Kernel | `CONFIG_HZ_PERIODIC=y` (drop `NO_HZ_IDLE`) | **1** | **No (b252)** | **2026-12-09 ~07:09** stamp b252; launcher 5/5; stage9; still pre-/init. HZ_PERIODIC **ruled out**. |
| **K1-a** | Stack | neocine 5.4 + Android **probe** + android-pro args | **1** | **False negative (b253)** — probe had no disk wait (roadmap FN-A) | **2026-12-09 ~08:29** launcher 5/5; stage9; still pre-/init — 5.4 also dies here. |
| **K1-b** | Stack | same + **R2 bootargs/vram=1024** | **1** | **False negative (b254)** — same probe flaw; blue blink = kernel alive | **2026-12-12** still pre-/init; user **blue blink 3–5s** (Partial vs white 15s). |
| **K1-c** | Stack | **Full R2 keep** (Nazky rescue initrd) | **1** | **Partial (b255)** | **/init Yes** (`r2-pre-switch-root`); HDMI No — **sdma0 -110**. |
| **K1-d** | GPU | `pci=biosirq` on R2 keep | **1** | **No (b256)** | **2026-12-12 ~08:52** pre-/init regression (`orbis-pre-jump-cleared`). |
| **K1-e** | GPU | `amdgpu.msi=0` on R2 keep | **1** | **No (b257)** | **/init Yes** but **cik_ih -22** (worse than sdma -110). |
| **K1-f** | GPU | G2 + **SDMA halt/reset only** | **1** | **No (b258)** | **2026-12-12 ~09:18** pre-/init hang (G1-class). |
| **K1-g** | GPU | pure G2 + `amdgpu.dpm=0` | **1** | **No (b259)** | **/init Yes**; HDMI No — **sdma0 -110** (same as b255). |
| **K1-h** | GPU | **Orbis-side** GPU clear+softreset | **1** | **No (b261)** | **2026-12-12 ~10:08** pre-/init; 15s hard — softreset banned in Orbis too. |
| **K1-i** | GPU | Orbis **halt-only** (no softreset) | **1** | **No (b262)** | **2026-12-12 ~10:23** pre-/init; 15s hard — **any Orbis engine MMIO banned**. |
| **K1-j** | GPU | pure G2 + `amdgpu.aspm=0` | **1** | **No (b263)** | **/init Yes**; HDMI No — **sdma0 -110** (same as b255). |
| **K1-k** | GPU | pure G2 + `cg_mask=0`/`pg_mask=0` | **1** | **No (b264)** | **2026-12-12 ~10:59** pre-/init regression vs b263. |
| **K1-l** | GPU | pure G2 + `amdgpu.runpm=0` | **1** | **Yes (b265)** | **2026-12-12** HDMI + `Initialized amdgpu`; Nazky→Arch (R2 expected). |
| **O2-b** | Stack | Android 6.15 + Lineage + G2 + runpm0 | **1** | **No (b266)** | **2026-12-14 ~20:53** white / pre-/init / 15s hard — same as b241. |
| **R2-r** | Stack | Restore b265 R2 (neocine+Nazky+G2+runpm0) | **1** | **Partial (b267)** | `/init` Yes; HDMI No — **sdma0 -110**; assets **CRC=b265**. Dirty GPU after b266; **cold AC unplug** next. |
| **K1-m** | GPU | G2+runpm0 + `ip_block_mask` skip cik_sdma | **1** | **No (b268)** | **2026-12-14 ~22:15** pre-/init; 15s hard — **CLEARLY BREAKS**. |
| **R2-s** | Stack | Restore b265 after K1-m | **1** | **No (b269)** | **2026-12-14 ~22:44** still pre-/init after b268 dirty. |
| **K1-n** | Loader | stock-parity IOMMU+VRAM+softreset | **1** | **Shipped (b270)** | Match linux-1024mb Baikal path. |
| **K1-o** | Stack | linux-pro bootargs + neocine-mts | **1** | **Shipped (b271)** | Exact proven Arch cmdline; no edid_firmware. |
| **O3** | Observe | R2 `/init` writes ATV HDD `bootstrap`/`kernel` logs | **1** | **Yes (b237)** | **2026-12-08 ~03:52** phase=`r2-pre-switch-root`; kernel **5.4.247-neocine-1.1**. |
| **O4** | Observe | `Arch.img` ext4 superblock (mnt_count / times) | **1** | **Yes** | Confirmed by O3 mount (+ prior mnt_count=13). |
| **G1** | GPU | Ref `configure_vram`+softreset under MINIMAL | **1** | **No (b238)** | **15s hard**; kernel logs **stale b237** (identical MD5) — softreset blocks `/init` rewrite. |
| **G2** | GPU | `configure_vram` **only** (no softreset) | **1** | **Yes (b239)** | **HDMI + on-screen logs**; Arch/psxitarch via R2. |
| **O5** | Observe | Orbis clears `bootstrap`/`kernel` before jump | **1** | **Yes (b239)** | Fresh live boot (not stale b237). |
| **D1** | Decompress | Skip **`parse_mem_encrypt` alone** | **2** | **No (b219)** | **2026-12-07 ~18:18** stamp OK, kexec 9/state=2, no bootstrap. |
| **D2** | Decompress | **True stock baseline** (no b205/b206/b208/b219 skips) | **2** | **No (b220)** | **2026-12-07 ~20:00** stamp OK, kexec 9/state=2, no bootstrap. |
| **D3** | Decompress | Skip `handle_relocations` alone | — | **Do not** | Unsafe without fixed load-addr proof. |
| **R1** | Reference | **e820 compare** vs working ps4-linux-baikal on **same** console | **2** | **No** | Matches PS4-Linux-Loader v25.2 `linux-1024mb` (19 entries / VRAM carve). |
| **R2** | Reference | Boot **known-good Baikal Linux** once (neocine via ATV kexec) | **2** | **Yes (b239)** | HDMI + Arch/psxitarch via ATV kexec; G2 VRAM-only. |
| **R3** | Reference | Skip ATV Gladius FW prepend (`gpu_fw=0`) | **3** | **Partial (b232)** | White→blue@15–25s (kernel alive) but **15s hard hold**, no HDMI; neocine cpio is liverpool-only. |
| **L3** | Loader | Skip Orbis `set_gpu_freq`/`pstate`/`vddnp` | **2** | **No (b233)** | `gpu_fw=96772` OK; same white→blue@15–25s + **15s hard** as b232. |
| **L4** | Loader | `wlanbt(0x2)` under MINIMAL | **2** | **No (b234)** | Same white→blue@15–25s + **15s hard**; soft path was without wlanbt. |
| **C1** | Cmdline | Drop ATV-only `clocksource=tsc reboot=b` | **2** | **No (b235)** | Same white→blue@15–25s + **15s hard**; not the hang. |
| **C2** | Cmdline | `drm.edid_firmware=edid/my_edid.bin` | **2** | **No (b236)** | Same white→blue@15–25s + **15s hard**; stage9 OK. |
| **L1** | Loader | **Pre-jump dry-run**: stamp ATV4, soft-reboot Orbis, **no** `lretq` | **3** | **No (b222)** | Armed OK; scratch hard-power; no soft Orbis return. |
| **L2** | Loader | Page-tables / GDT / MTRR variants in quiesce | **4** | **No (b223–b225)** | MTRR / Orbis-ident / page0 all No — **CLOSED**; do not skip GDT/CR3 with jump. |
| **H1** | head64 | Skip **platform quirks** alone on stock | **3** | **No (b221)** | 2026-12-07 ~20:27 — quirks on/off irrelevant on D2 stock. |
| **H2** | head64 | b185 CR4/TLB restore | — | **N/A on minimal** | CR4 never skipped on b201+ path. |
| **K1** | Stack | Full **5.4 neocine** Android rebuild | **5** | Deferred | R2 HDMI done; see **§ K1 investigation** — not a bzImage swap. |

**Suggested order:** Package Install **b271** (`1.1-b271-linux-pro-parity-mts`, SFO **01.81**) — exact linux-pro bootargs + neocine-mts. See [BAIKAL-CLEARLY-BREAKS.md](BAIKAL-CLEARLY-BREAKS.md).

---

## UART ladder (predicted) — track, don’t guess-fix

Full table + scratch ritual: [BAIKAL-BOOT-LOGGING.md](BAIKAL-BOOT-LOGGING.md) (§ UART prediction ladder).

**Policy:** UART (or clean soft-reboot scratch) tells **which rung**; do not ship a new PKG that “fixes” a rung without evidence for that rung. Quiesce matrix and decompress skip tower already sampled the popular guesses.

| Evidence class | Finding (2026-12-07) |
|----------------|----------------------|
| Orbis → jump | **OK** — every recent pull stage 9 / state=2 |
| Loader Baikal quiesce (8 cells) | **CLOSED — all No** (b200) |
| Probe `/init` without new kernel path | **No** bootstrap (b178, b198–b200) |
| Experimental kexec skip tower / minimal injects | **No** — **b201** 2026-12-07 ~01:36 still pre-`/init` |
| Dense scratch ATV5/ATV6 (UART proxy) | **b203** — soft power scratch **unknown_nonzero** (NVS wipe / hard power) |
| Orbis bootlog-strip (no Android refresh) | **b203** — still pre-`/init`; strip kept |
| Dual-mirror scratch NVS+soft-RAM | **b204** — **No** as UART proxy: soft power wipes NVS@7efe8000 **and** RAM@7f000000 (`0x1a85c579` / `0x1d4f50d9`, not ATV*) |
| Soft-power DRAM scratch telemetry | **Ruled out** — only **HDD** logs survive power; need `/init` or physical UART |
| Library still shows **v 01.14** | SFO `APP_VER` ≠ `ATV_BUILD_ID`. **b207** on console shows `APP_VER=01.17` in `logs/sfo-app-ver.txt` — fixed when Package Install runs |
| **b206 sanitize skip on stock** (+ VGA from b205) | Same kernel as b207 `0xd7a833c3` — **2026-12-07 ~04:15** kexec OK, no bootstrap — **ruled out** |
| **b207 boot path gate** | **2026-12-07 ~04:15** `boot-path-check.log` loaded_ok; both kernels on HDD — path issue **ruled out** |
| feeRnt DM/login amdgpu blackscreen | **Wrong layer** for pre-`/init` |
| Builtin `earlycon` @ `0xC890E000` | **Do not re-enable** (b188) |
| Soft-reboot after successful kexec | Orbis timer **cannot** run; soft power also **wipes** scratch DRAM |
| Orbis stage-9 HDMI/HDD (b215–b218) | **Partial OK** — stage 9 visible; does **not** move past jump |
| `parse_mem_encrypt` alone on minimal | **b219** — **No** (2026-12-07 ~18:18) |
| True stock decompress (no b205–b219 skips) | **b220** — **No** (2026-12-07 ~20:00) |
| Platform quirks skip alone on stock head64 | **b221** — **No** (2026-12-07 ~20:27) |
| L1 pre-jump dry-run (no lretq) | **b222** — **No** (2026-12-07 ~20:59) |
| L2 skip loader setup_mtrr alone | **b223** — **No** (2026-12-07 ~21:37) |
| L2 skip Orbis-ident PDP rewrite alone | **b224** — **No** (2026-12-07 ~22:29) |
| L2 skip page0 EBDA memset alone | **b225** — **No** (2026-12-07 ~23:27) — **L2 CLOSED** |
| R2 known-good neocine via ATV kexec | …→O3 Yes→G1 No→**b239** vram-only |
| G1 VRAM+softreset under MINIMAL | **b238** — **No** (15s hard; stale b237 logs) |
| Drop `clocksource=tsc reboot=b` | **b235** — **No** (same 15s hard) |
| `drm.edid_firmware=edid/my_edid.bin` | **b236** — **No** (same 15s hard) |
| R1 e820 vs PS4-Linux-Loader v25.2 | **No** — identical @vram=1024 |
| Treat missing bootstrap as pre-/init on R2 | **Banned** — O3 Yes @b237 |
| Keep b228/b229 ban after VRAM:0M proof | **Superseded** — G1 re-enables GPU block |
| Profile0 force-4096 over vram.txt&lt;4096 | **b226 evidence** — fixed in **b227** |
| MINIMAL + eeply GPU softreset | **b228** — **No** (15s hold) |
| MINIMAL + configure_vram only | **b229** — **No** (15s hold) |
| R2 Pro `@60D`/`pci=nocrs` bootargs | **b230** — **No** (white-only 15s hard) |
| Baikal IOMMU-only under MINIMAL | **b231** — **No** (delayed power / white-blue) |
| Skip Gladius FW prepend alone (`gpu_fw=0`) | **b232** — **Partial** (white→blue@15–25s; 15s hard; no HDMI) |
| Skip Orbis GPU freq/pstate/vddnp | **b233** — **No** (gpu_fw OK; same 15s hard as b232) |
| wlanbt under MINIMAL | **b234** — **No** (same 15s hard; soft was without wlanbt) |

**If UART or scratch ever shows a last rung:** mark it here + in the logging doc, then only change code for that class.

---

## Kexec vs kernel — where the bug lives

| Question | Answer |
|----------|--------|
| Is **`kexec_load` / staging / CRC** broken? | **No** — `stage=9 rc=0`, `layout_ok=1`, `e820_entries=19`, kernel/initrd CRC lines match PKG. |
| Is **`prepare_boot_params` / jump stub** proven wrong? | **Not yet** — death matches **pre-`bootstrap`**; UART would show whether hang is after `About to relocate and jump` vs in decompress (`docs/BAIKAL-BOOT-LOGGING.md`). |
| Does **working Baikal Linux** use the same kexec contract? | **Yes** — [fail0verflow `linux_boot.c`](https://github.com/fail0verflow/ps4-kexec/blob/master/linux_boot.c): `hardware_subarch = X86_SUBARCH_PS4`, `type_of_loader = 0xd0`, ramdisk fields in `setup_header`. [rtyker/ps4-linux-baikal](https://github.com/rtyker/ps4-linux-baikal) boots Pro with **kernel 7.0** + `vram.txt` (4096 MB tested) from `/data/linux/boot/` — **not** Android TV **6.15** + multi‑GB initramfs. |
| What did **Android TV add** on top of upstream kexec? | `ATV_KERNEL_DEST=0x06000000`, **low initrd @ `0x01800000`** (b164+), `initrd_addr_max` clamp in loader + bzImage post-process, `atv_e820_region_is_ram` layout gates, Baikal MSI teardown + GPU reset in `linux_boot.c` (`releases/release-1.0/loader-source/linux/ps4-kexec-common/`). |
| **Low vs high initrd** implicate kexec staging? | **Weak** — both layouts reach **successful ARM**; failure is **after jump** (ruled out as sole lever). Neocine/PS4 Linux typically uses **high** initrd after kernel workspace; we use **low** for huge Android cpio — kernel patches b160+ also target **high** path in `setup.c`/`initramfs.c`. |

**Practical split:** treat **Orbis kexec through stage 9** as **validated**. Next kexec-side experiments (only if b167 kernel inject fails): dump/compare **`kexec-e820.log`** vs a **working ps4-linux-baikal** boot on the same console; UART after `kexec: About to relocate`; optional **high-initrd + minimal initramfs** A/B to separate **staging** from **6.15 decompress**. Do **not** re-burn time on FW matrix or profile roulette.

**ps4-linux-pro thread:** same symptom on Pro — GoldHEN OK, **6.15 `bzImage-baikal` + Android initramfs** dies before initramfs logging; fix track is **kernel/Gladius on 6.15**, not BinLoader (`docs/cursor-chats/PS4-ANDROID-TV-CURSOR-THREAD.md`).

---

## Build / experiment table

| Build ID | Kernel CRC (`bzImage-baikal`) | Main change | Console Linux logs? | Notes |
|----------|-------------------------------|-------------|---------------------|-------|
| b151+ neocine cmdline | (6.15 v60 tree) | `panic=0` style cmdline, kexec e820 logging | **No** | Proven: not cmdline-only |
| b152–b157 initrd guard | `0x86c86fd6` (b157 on HDD once) | `initrd_addr_max` patch, kexec caps, loader abort if `initrd_pa > max` | **No** | HDD sometimes stuck on older kernel until reinstall |
| b158 pro-initrd-map | `0x10e5568b` | `ps4_kexec_initrd_direct_map` in `setup.c` | **No** | Orbis OK; FTP showed stamp b158 |
| b159 boot-verify | (same kernel as release chain) | Launcher **boot-install-verify.c**, FTP `verify-boot.sh` | **No** | Blocks handoff if HDD ≠ PKG |
| b160 kexec-initrd-reloc | `0x897f3982` | High initrd in **`reserve_initrd` + `relocate_initrd`** | **No** | Full boot asset sync on console |
| b161 ps4-mtrr-skip | `0x8b66e859` | Skip **`mtrr_trim_uncached_memory`** on PS4; ramoops cmdline | **No** | No `pstore-last-boot.txt` |
| b162 early-map-diag | `0x5ca1af7d` | head64 / extract_kernel markers; **cap `init_mem_mapping` to `max_low_pfn`**; skip `early_memtest` on PS4 | **No** | **2025-11-25** FTP: verify OK, kexec OK, still no bootstrap |
| b163 kexec-arena-map | `0x17293bb5` | **memblock_reserve** kexec kernel+initrd; **arena `init_mem_mapping` end** through initrd PA; **early_printk** + decompress subarch diag; cmdline `reset_devices` + `androidtv.hdmi_failsafe=45` | **?** | **2026-11-26 FTP:** PKG uploaded but console still **b162** (install not run) |
| b164 low-initrd-staging | `0x17293bb5` / initrd `0x1d7a3ac8` | Kexec **initrd @ 0x01800000** + b163 kernel; package stamp gate | **No** | **2026-11-28:** verify 5/5, `initrd_staging=low`, kexec OK, still no bootstrap |
| b165 kexec-subarch-relax | `0xa2721e64` / initrd `0x242ba40f` | **b165 `init_mem` no-shrink**; decompress **marker** (tree had no strict subarch gate to relax); cmdline **`nokaslr`** (dropped `reset_devices`) | **No** | **2026-11-28:** install OK, verify 5/5, kexec **9 rc=0** low initrd — **no** Linux logs |
| b166 kexec-decompress-harden | `0xedbaa6d7` | **Decompress stub:** skip **TDX/SEV** + **EFI unaccepted-memory** when `type_of_loader=0xd0`; **head64:** skip `tdx_early_init` on kexec | **No** | **2026-11-29:** verify 5/5, kexec **9 rc=0** low initrd `0x1800000`, kernel `0xedbaa6d7` — **no** Linux logs |
| b167 kexec-kaslr-off | `0x29e4094f` / initrd `0x31bd6449` | **Decompress stub:** clear loadflags + **xloadflags KASLR bit** when `type_of_loader=0xd0` (`ATV kexec kaslr off`) | **No** | **2026-11-29 FTP:** verify 5/5, kexec **9 rc=0** low `0x1800000` — **no** Linux logs (`tmp/ps4-android-tv-check-20261129-005932`) |
| b168 kexec-high-initrd | `0x29e4094f` / initrd `0x115d69d8` | **Loader:** prefer **high** initrd after kernel workspace (neocine layout); low initrd fallback only | **No** | **2026-11-29:** verify 5/5, **high** `initrd_pa=0x8600000`, kexec **9 rc=0** — **no** Linux logs (`tmp/ps4-android-tv-check-20261129-012954`) |
| b169 kexec-no-kaslr-reloc | `0x414a35d7` / initrd `0x1c1ea69d` | **Decompress:** skip **`choose_random_location`** when `type_of_loader=0xd0`; **cmdline `panic=0`**; high initrd (b168 loader) | **No** | **2026-11-29:** verify 5/5, high `0x8600000`, kexec **9 rc=0** — no Linux logs (`tmp/ps4-android-tv-check-20261129-014527`) |
| b170 kexec-decompress-min | `0x7e74acb2` / initrd `0x7e327b22` | **Decompress:** no VGA, skip **sanitize_boot_params** / **get_rsdp** / **handle_relocations** on kexec (`atv_kernel_inject_b170_*`); **loader:** b168 high-initrd preference unchanged | **No** | **2026-11-29 FTP** `tmp/ps4-android-tv-check-20261129-022146`: verify 5/5, high initrd, kexec OK — no bootstrap |
| b171 kexec-skip-decompress-console | `0x4a7cf0e9` / initrd `0x86b7ebea` | **Decompress:** skip **`console_init`** + **`init_default_io_ops`** on kexec; installer UI ETA/speed fix; kexec pin `60e9cac4…` | **No** | **2026-11-29 FTP:** kexec **9 rc=0**, high initrd — **no** Linux logs (console still on b171; b172 not installed yet) |
| b172 kernel-0002m-warnings | `0x06d68a98` / initrd *(PKG rebuild)* | **b171** skip + **`0002m`** + **3 min Orbis autoreboot** (`reboot RB_AUTOBOOT`) | **?** | **2026-11-29:** PKG **`Android-TV-for-PS4.pkg`** built+FTP (`fcd5b2d7…`) — **install via Package Installer** |
| b173 payload-fail-reboot | `0x06d68a98` | Orbis autoreboot → payload fail-reboot only | **No** | **2026-11-29 FTP:** installed; kexec **9 rc=0**, no Linux logs (`034630`) |
| b175 kexec-decompress-fixup | `0x0cb27a89` | Restore `console_init` on kexec; skip `parse_mem_encrypt`; loader **wiped e820** (bug); `ramoops`+`panic=30` | **No** | **2026-11-29 04:31 FTP** `043155`: verify 5/5, kexec **9 rc=0**, high `0x8600000` — no `bootstrap.log` |
| b176 kexec-preserve-e820 | `0x6c01e78d` / initrd `0x83357939` | Remove b175 **`memset(bp_lo,0,hdr)`** — keeps `e820_map` at jump | **No** | **2026-11-29 05:02 FTP** `050212`: verify 5/5, kexec **9 rc=0** — no `bootstrap.log` |
| b177 xmb-art-snd0 | `0x6af94902` / initrd `0xb99f1948` | **head_64.S:** skip **`verify_cpu`** on kexec (`0xd0`); **snd0.at9**; legacy pic1/pic0 metadata | **No** | **2026-11-29 ~06:05 deep pull** — verify 5/5, kexec OK — **no** `bootstrap.log` |
| b178 probe-initramfs | `0xaf27d97a` / initrd `0xf7a5834d` (~7 MB) | **head64:** skip **`load_ucode_bsp`** on kexec; **probe** `runtime-probe/init` | **No** | **2026-11-29 ~06:32 deep pull** — ruled out Android initramfs size |
| b179 decompress-validate | `0xd9c54f60` / initrd `0x6bd71068` | **misc.c:** skip **`extract_kernel` alignment/size `error()`** checks on kexec; full initramfs restored | **No** | **2026-11-29** console after install |
| b180 head64-harden | `0xf9d8ea2f` / initrd `0x6bd71068` | **head64.c:** skip **`sme_*` / `kasan_early_init` / `sanitize_boot_params`** on kexec | **No** | **2026-11-29** pull: verify 5/5, no `bootstrap.log` |
| b181 trampoline-console | `0xcc33a46d` / initrd `0x6bd71068` | **head64:** skip trampoline teardown on kexec; **misc.c:** restore decompress console | **No** | **2026-11-29** deep pull — inject only wrapped **`reset_early_page_tables`** (loop bug); **`clear_bss` / `clear_page` still ran** |
| b182 head64-entry | `0x94bd65ad` / initrd `0xc6c55582` | Skip **TLB / IDT / `copy_bootdata` / top_pgt** on kexec | **No** | **2026-11-29 ~09:03** deep pull — verify 5/5, no `bootstrap.log` |
| b183 bootdata-cr4 | `0xc4a726db` / initrd `0xd7045719` | TLB-only skip + restore bootdata/IDT/top_pgt; skip **`cr4_init_shadow`** on kexec | **No** | **2026-11-29 ~09:25** deep pull |
| b184 restore-bss | `0x98b58f3b` / initrd `0xf61a6988` | **Always `clear_bss()`** on kexec; trampoline skip = page tables only | **No** | **2026-11-29 ~09:41** deep pull |
| b185 cr4-tlb-quirks | `0xdf7bdb22` / initrd `0xc40a0d31` | Restore CR4+TLB on kexec; skip **`x86_early_init_platform_quirks`** | **?** | FTP only — console still on **b184** when last pull succeeded |
| b186 console-quirks | `0x3494635a` / initrd `0x83589b59` | Skip decompress console; restore quirks; guard head64 printk | **No** | **2025-12-02** deep pull — white LED, no HDMI |
| b187 no-earlyprintk | `0x92cd036a` / initrd `0x1d38ffdb` / bootargs `0x465f75c8` | Skip **`early_printk`** on kexec; restore **`clear_page`**; drop earlycon from **bootargs only** | **No** | **2026-12-02** deep pull — ruled out (builtin CMDLINE still had earlycon) |
| b188 no-builtin-earlycon | `0x273ca34c` / initrd `0x5431b617` / bootargs `0x465f75c8` | Strip **`earlycon`/`earlyprintk`** from **`baikal-cmdline.fragment`** + profile UART macros; build/verify guards | **No** | **2026-12-03** deep pull — ruled out |
| b189 kexec-no-baikal-uart | `0xbdbcc5a8` / initrd `0x78dbe9ab` / bootargs `0x1faaca07` | Kexec **uart no-op on Baikal**; fail0verflow GPU softreset+udelay; Baikal HPET stop; `console=null`; `video=@60D` | **No** | **2026-12-03** deep pull — ruled out (HPET poke suspect) |
| b190 no-baikal-hpet-poke | `0xbdbcc5a8` (same bzImage as b189) / bootargs `0x1faaca07` | **Revert Baikal HPET MMIO** (tihmstar leaves it off); keep uart no-op + GPU softreset | **No** | **2026-12-03** deep pull — HPET-alone ruled out |
| b191 skip-platform-quirks | `0x5281bb77` / initrd `0x8c9a6a32` / bootargs `0x1faaca07` | **Keep** kexec skip of `x86_early_init_platform_quirks`; restore **tihmstar/eeply** GPU softreset | **No** | **2026-12-03** deep pull — ruled out as sole fix |
| b192 acpi-off-scratch | `0xb08ddaec` / initrd `0x638e45f9` / bootargs `0xda3893d7` | **`acpi=off`** + early-boot scratch ATV1/2/3 + soft autoreboot | **No** | **2026-12-03** pull — scratch not ATV*; stage=11 |
| b193 skip-baikal-gpu-mmio | *(same kernel as b192)* | **Skip** Baikal `configure_vram`/GPU softreset/pin MMIO; stamp **ATV0** before that window | **No** | **2026-12-03** pull — still white LED; scratch≠ATV* |
| b194 skip-baikal-msi | *(same kernel as b192)* | **Skip** Baikal MSI+HPET+GPU; ATV0 after CPUs halt; ATV4 pre-jump | **No** | **2026-12-04 ~15:41** pull — scratch≠ATV*; no bootstrap |
| b195 skip-baikal-iommu | *(same kernel as b192)* | **Skip** Baikal **IOMMU** `0xfc000018` + MSI/GPU (b194) | **No** | **2026-12-06 ~23:24** FTP — verify 5/5, kexec OK, no bootstrap |
| b196 baikal-neocine-quiesce | *(same kernel as b192)* | Matrix **cell 5** IOMMU\|GPU | **No** | **2026-12-06 ~23:44** verify 5/5, kexec OK, scratch≠ATV* (power-cycle) |
| b197 qcell4-hdmi-logs | *(same kernel as b192)* | Matrix **cell 4** + HDMI bootargs | **No** | **2026-12-06 ~23:58** |
| b198 probe-hdd-logs | `0xb08ddaec` / initrd `0x058eee3f` (~7 MB) | **Minimal probe initramfs** (no Android); tty0 + HDD; quiesce cell 4 | **No** | **2026-12-07 ~00:14** — kexec **9/state=2**, no bootstrap → pre-`/init` |
| b199 qcell6-probe | `0xb08ddaec` / initrd `0x058eee3f` | Matrix **cell 6** MSI\|GPU + probe | **No** | **2026-12-07 ~01:04** — kexec **9/state=2**, no bootstrap |
| b200 qcell2-probe | `0xb08ddaec` / initrd `0x96a08483` | Matrix **cell 2** MSI only + probe | **No** | **2026-12-07 ~01:19** — matrix **CLOSED** |
| b201 minimal-probe | `0xc22d4e54` / initrd `0x3de5c3d8` | Minimal injects + probe | **No** | **2026-12-07 ~01:36** — kexec OK, no bootstrap |
| b202 dense-scratch | `0x51068b21` / initrd `0xfd30e377` | ATV5 after decompress_kernel, ATV6 before enter; minimal+probe | **?** | FTP only — console never Package-Installed before b203 |
| b203 bootlog-strip | `0x51068b21` / initrd `0x1d6796e3` | Orbis strip + dense scratch + probe | **No** | **2026-12-07 ~02:07** — kexec OK; scratch `0x437a8687` unknown (not ATV*) |
| b204 scratch-mirror | `0xe4690ad6` / initrd `0x762a2509` | Dual-write ATV* to NVS@7efe8000 + RAM@7f000000 + meta | **No** | **2026-12-07** soft power: both mirrors unknown_nonzero; kexec OK; no bootstrap — scratch telemetry **ruled out** |
| b205 vga0-sfo | `0x96f0cd8e` / initrd `0x800b8594` | VGA-zero only on stock decompress (keep `console_init`); SFO **01.15** | **No** | **2026-12-07 ~03:50** deep pull: stamp OK, kexec **9/state=2**, scratch `0x437a8687` unknown, **no** bootstrap — VGA-alone **ruled out** |
| b206 nosan-sfo | `0xd7a833c3` / initrd `0x47e15b36` | Keep b205 VGA-zero; **skip `sanitize_boot_params` alone** on stock; SFO **01.16** | **No** | Same kernel as b207 console pull — still pre-`/init` |
| b207 bootpath | `0xd7a833c3` / initrd `0x98d423a7` | Pre-load path gate + SFO **01.17** | **No** (boot) / **Yes** (paths) | **2026-12-07 ~04:15** path OK, kexec **9/state=2**, no bootstrap; scratch still wiped |
| b208 norsdp-hdd | `0x666415c8` / initrd `0x4f0c6c82` | Skip **`get_rsdp_addr` alone** on stock; append boot-path-check; HDD `pre-jump-summary.log`; SFO **01.18** | **?** | May be superseded by b209 before console mark |
| b209 hdd-only | `0x666415c8` / initrd `0x3cd59f08` | Enforce **HDD-only** (skip removable USB; p27 only); stronger verify; SFO **01.19** | **?** | Superseded by b210 before console mark |
| b210 ui-checks | `0x666415c8` / initrd `0x02ee2b01` | In-app preflight (HDD/SFO/linux.elf) + **boot CRC** + safe-area **word wrap**; SFO **01.20** | **?** | Preflight false-fail on console before stamp refresh |
| b211 preflight-fix | `0x666415c8` / initrd `0x968d5f86` | SFO advisory; `/app0` open without `O_NOFOLLOW`; linux.elf after asset open; SFO **01.21** | **No** (boot) | **2026-12-07 ~04:59** deep pull: stamp OK, kexec **9/state=2**, CRC OK, **no** bootstrap; `pre-jump-summary` missing (silent non-root open) |
| b212 check-logs | `0x666415c8` / initrd `0xd4e78b36` | Persist all in-app checks to `logs/in-app-preflight.log` + `boot-verify-crc.log`; SFO **01.22** | **?** | Superseded by b213 before console mark |
| b213 handoff-ui | `0x666415c8` / initrd `0x7c7996c7` | Root-write `pre-jump-summary` + `boot-screen.log`; on-TV CRC/layout 12s; SFO **01.23** | **No** (app) | **2026-12-07** `in-app-preflight.log`: HARD_FAIL on post-root `/app0/linux.elf` ENOENT + stale initrd size — aborted before refresh |
| b214 root-io | `0x666415c8` / initrd `0xdab1cd1f` | `atv_hdd_*` + post-root `/app0`/stale CRC **advisory only**; hard-fail USB policy only; SFO **01.24** | **No** (boot) | **2026-12-07 ~05:23** deep pull: stamp OK, pre-jump/boot-screen/preflight OK, kexec **9/state=2**, **no** bootstrap — Orbis logs work; still pre-`/init` |
| b215 stage9-ui | *(same kernel)* | Hold **Orbis VideoOut through stage 9** + `handoff-armed.log`; **not** amdgpu/tty0 (post-`/init` only); SFO **01.25** | **No** (race) | **2026-12-07 ~05:42** deep pull: stamp **b215**, kexec-prep **stage=9 state=2**, launcher ends at authorize — **no** `handoff-armed.log`, **no** bootstrap. Authorize-then-poll **raced** past Orbis UI. |
| b216 pro-art | *(same kernel)* | Library **icon0** + launch splash **PRO** (merged into b217 ship) | — | folded into b217 |
| b217 preauth-log | *(same kernel)* | Write **handoff-armed + HDMI** **before** `released=1`; payload **~2.5s pause after stage 9**; PRO art; SFO **01.27** | **Partial** | **2026-12-07 ~06:15** deep pull: **`handoff-armed` pre-authorize OK**, kexec **9/state=2**, **no** bootstrap. Launcher closed after “10s without stage 9” then saw stage 9 — **unsigned `now` wrap** after long countdown |
| b218 stage9-clock | *(same kernel)* | Refresh `now` after authorize; require `now>=auth_at` before timeout; 3.5s payload pause; late `stage9-seen` HDD; SFO **01.28** | **Partial** | **2026-12-07 ~17:52** pull: `handoff-armed` **stage9-seen-late** OK; kexec **9/state=2**; **no** bootstrap; scratch garbage (hard power) |
| b219 nomemenc | `0xf20638a8` / initrd `0x3eb2a260` | Skip **`parse_mem_encrypt` alone** on kexec (stock minimal + b205/b206/b208); SFO **01.29** | **No** | **2026-12-07 ~18:18** deep pull: stamp OK, verify 5/5, kexec **9/state=2**, `handoff-armed` stage9-seen-late — **no** bootstrap |
| b220 stock-decomp | `0x3166fa17` / initrd `0x08ddca66` | **D2:** true stock decompress — strip b205/b206/b208/b219; keep minimal (no tower); SFO **01.30** | **No** | **2026-12-07 ~20:00** deep pull: stamp OK, verify 5/5, kexec **9/state=2**, stage9-seen-late — **no** bootstrap |
| b221 noquirks | `0x5bef5ea8` / initrd `0x3b49e601` | **H1:** skip `x86_early_init_platform_quirks` alone on D2 stock; SFO **01.31** | **No** | **2026-12-07 ~20:27** deep pull: stamp OK, verify 5/5, kexec **9/state=2**, stage9-seen-late — **no** bootstrap |
| b222 prejump-dryrun | `0x5bef5ea8` / initrd `0xff97a0d7` | **L1:** after ATV4 skip `lretq`, `kern_reboot`; SFO **01.32** | **No** | **2026-12-07 ~20:59** L1 armed, stage9/state=2, scratch unknown_nonzero — no soft return |
| b223 l2-skip-mtrr | `0x5bef5ea8` / initrd `0x05c99946` | **L2:** skip loader `setup_mtrr()` alone; SFO **01.33** | **No** | **2026-12-07 ~21:37** stamp OK, kexec 9/state=2, scratch unknown_nonzero — no bootstrap |
| b224 l2-skip-orbis-ident | `0x5bef5ea8` / initrd `0xc8e5498e` | **L2:** skip Orbis-ident PDP rewrite alone; SFO **01.34** | **No** | **2026-12-07 ~22:59** deep pull: stamp OK, `handoff-armed` **stage9-seen**, kexec **9/state=2**, scratch unknown_nonzero — **no** bootstrap |
| b225 l2-skip-page0-memset | `0x5bef5ea8` / initrd `0x4d222652` | **L2:** skip page0 EBDA `memset` alone; SFO **01.35** | **No** | **2026-12-07 ~23:27** deep pull: stamp OK, stage9-seen-late, kexec **9/state=2**, scratch unknown_nonzero — **no** bootstrap → **L2 CLOSED** |
| b226 r2-neocine-ref | `0xffffffff` / initrd `0x180e16c1` | **R2:** neocine via ATV kexec; `vram.txt=1024` but **kexec used 4096** (profile0 force); SFO **01.36** | **Contaminated** | **2026-12-08 ~00:06** stage9-seen + **stage=11**, white LED, no bootstrap; HDD vram=1024 vs logs vram_mb=4096 |
| b227 r2-vram1024-honor | `0xffffffff` / initrd `0x180e16c1` | **R2:** honor `vram.txt` → **vram_mb=1024**; SFO **01.37** | **Partial** | **2026-12-08 ~00:23** stamp OK, vram=1024, stage9; blue/white LED; **one-push reboot** (not 15s) — ICC alive, no HDMI/bootstrap |
| b228 r2-baikal-gpu-vram | `0xffffffff` / initrd `0x180e16c1` | MINIMAL + configure_vram + **eeply softreset**; SFO **01.38** | **No** | **2026-12-08 ~00:37** stamp OK, vram=1024; blue/white LED; **15s hard hold** (vs b227 one-push) — softreset combo ruled out |
| b229 r2-configure-vram-only | `0xffffffff` / initrd `0x180e16c1` | MINIMAL + **configure_vram only**; SFO **01.39** | **No** | **2026-12-08 ~00:49** stamp OK; **15s hard hold** — configure_vram alone ruled out |
| b230 r2-no-gpu-mmio-60d | `0xffffffff` / initrd `0x180e16c1` | no GPU MMIO + Pro `@60D` bootargs; SFO **01.40** | **No** | **2026-12-08 ~01:06** stamp OK; **white-only 15s hard** — `@60D` cmdline ruled out on R2 |
| b231 r2-iommu-only | `0xffffffff` / initrd `0x180e16c1` | Soft cmdline + IOMMU-only; SFO **01.41** | **No** | **2026-12-08 ~01:19** pure white → delayed power → white/blue; ~5s hold — IOMMU-only ruled out |
| b232 r2-skip-gpu-fw | *(same neocine)* | no Baikal MMIO + **skip Gladius FW prepend**; SFO **01.42** | **Partial** | **2026-12-08 ~01:36** stamp OK, `gpu_fw=0`, stage9; pure white → blue/white@15–25s; **15s hard hold**; no bootstrap — FW skip ≠ sole fix; neocine cpio liverpool-only |
| b233 r2-skip-gpu-freq | *(same neocine)* | restore Gladius FW + **skip Orbis GPU freq/pstate/vddnp**; no Baikal MMIO; SFO **01.43** | **No** | **2026-12-08 ~01:54** stamp OK, `gpu_fw=96772`, stage9; pure white → blue/white@15–25s; **15s hard hold**; no bootstrap — L3 ruled out |
| b234 r2-wlanbt | *(same neocine)* | b227 soft baseline (FW+GPU freq) + **wlanbt(0x2) under MINIMAL**; SFO **01.44** | **No** | **2026-12-08 ~02:07** stamp OK, `gpu_fw=96772`, stage9; pure white → blue/white@15–25s; **15s hard**; no bootstrap — L4 ruled out |
| b235 r2-bootargs-ref | *(same neocine)* | restore skip-wlanbt (b227) + drop **`clocksource=tsc reboot=b`** (REF minus earlyprintk); SFO **01.45** | **No** | **2026-12-08 ~02:23** stamp OK, `gpu_fw=96772`, bootargs crc `0x1ba6c551`, stage9; white→blue@15–25s; **15s hard**; no bootstrap — C1 ruled out |
| b236 r2-my-edid | *(same neocine)* | **`drm.edid_firmware=edid/my_edid.bin`** (matches neocine + FW prepend); SFO **01.46** | **No** | **2026-12-08 ~03:12** stamp OK, bootargs crc `0xf1870fff`, stage9; white→blue@15–25s; **15s hard**; no bootstrap — C2 ruled out; Arch.img **mnt_count=13** |
| b237 r2-init-hdd-log | initrd `0xa9e00250` | **O3:** patch R2 `./init` → HDD logs; SFO **01.47** | **Yes** | **2026-12-08 ~03:52** bootstrap+kernel; phase=`r2-pre-switch-root`; **5.4.247-neocine-1.1**; amdgpu **VRAM:0M** / **-12**; soft power-off in a couple seconds |
| b238 r2-gpu-vram-ref | initrd `0x4d943cbe` | **G1:** MINIMAL + `configure_vram`+softreset; SFO **01.48** | **No** | **2026-12-08 ~04:09** Orbis b238 OK; **15s hard**; kernel.log **identical to b237** (`boot_id` still b237) — softreset; no `/init` rewrite |
| b239 r2-vram-only | *(same initrd)* | **G2:** `configure_vram` only; softreset off; Orbis clear linux logs; SFO **01.49** | **Yes** | **2026-12-08 ~04:26** user: **HDMI + on-screen logs**; booted **psxitarch Arch** (R2 expected) |
| b240 android-vram-only | `0x5bef5ea8` / initrd `0x4d222652` | **O2:** 6.15.4 + Lineage initramfs + G2; SFO **01.50** | **No (contaminated)** | **2026-12-08 ~04:41** stage9 OK; logs stayed `orbis-pre-jump-cleared`; **15s hard**; HDD still R2 bootargs (179B) + vram=1024 |
| b241 android-clean-args | `0x5bef5ea8` / initrd `0x4d222652` | Android bootargs + vram=4096 + G2; SFO **01.51** | **No** | **2026-12-08 ~04:53** stage9 OK; `orbis-pre-jump-cleared`; **15s hard** — clean args ≠ /init on 6.15 |
| b242 boot-profile-gate | `0x5bef5ea8` / initrd `0x4d222652` | Hygiene gate only | **No** | **2026-12-08 ~05:00** same pre-/init / 15s hard |
| b243 amdgpu-module | `0x0b421d6a` / initrd `0xfc8507ef` | **K2:** DRM_AMDGPU=m; init rw + `phase=android-init`; ko not in initramfs; SFO **01.53** | **No** | **2026-12-08 ~05:43** stage9 OK; still `orbis-pre-jump-cleared`; white LED **15s hard** — builtin amdgpu **ruled out** |
| b244 nomodeset | `0x1d665d07` / initrd `0xfc8507ef` | **K3:** +`nomodeset` (sole new axis); 0002o warn-clean; keep =m + G2; SFO **01.54** | **No** | **2026-12-08 ~05:57** launcher 5/5; stage9/state2; still `orbis-pre-jump-cleared`; white LED **15s hard** — nomodeset **ruled out** |
| b245 nofbcon | `0x1d665d07` / initrd `0xfc8507ef` | **K4:** strip `console=tty0`+`fbcon=*` (vs b243; no nomodeset); splash Pro pad/inset; SFO **01.55** | **No** | **2026-12-08 ~07:11** launcher 5/5; stage9/state2; still `orbis-pre-jump-cleared`; white LED **15s hard** — tty0/fbcon **ruled out** |
| b246 preempt-vol | `0x1d665d07` / initrd `0xfc8507ef` | **K5:** +`preempt=voluntary`; splash AA expand + rim thicken; SFO **01.56** | **No** | **2026-12-08 ~07:26** launcher 5/5; stage9/state2; still `orbis-pre-jump-cleared`; white LED **15s hard** — preempt **ruled out** |
| b247 psi-off | `0xe5163aee` / initrd `0xfc8507ef` | **K6:** `CONFIG_PSI=n` kernel rebuild; keep =m + preempt=voluntary + G2; SFO **01.57** | **No** | **2026-12-08 ~07:58/+22:02** launcher 5/5; stage9/state2; still `orbis-pre-jump-cleared`; white LED **15s hard** — PSI **ruled out** |
| b248 nohz-idle | `0xb2da207f` / initrd `0xfc8507ef` | **K7:** `CONFIG_NO_HZ_IDLE=y` / `NO_HZ_FULL=n`; keep PSI off + =m + preempt=voluntary + G2; SFO **01.58** | **No** | **2026-12-09 ~02:42** stamp b248; launcher stage9/state2; CRC `0xb2da207f`; still `orbis-pre-jump-cleared`; white LED **15s hard** — NO_HZ_IDLE **ruled out** |
| b249 tick-accounting | `0x297f19a6` / initrd `0xfc8507ef` | **K8:** `CONFIG_TICK_CPU_ACCOUNTING=y` / `VIRT_CPU_ACCOUNTING_GEN=n`; keep NO_HZ_IDLE + PSI off + =m + G2; SFO **01.59** | **No** | **2026-12-09 ~05:34** deep-pull (nexHEN FTP): stamp b249; stage9/state2; CRC `0x297f19a6`; still `orbis-pre-jump-cleared`; white LED **15s hard** — tick accounting **ruled out** |
| b250 maxcpus1 | `0x297f19a6` / initrd `0xfc8507ef` | **K9:** +`maxcpus=1` (sole new axis; same kernel); SFO **01.60** | **No** | **2026-12-09 ~05:49** stamp b250; stage9; launcher bootargs OK 421/`0x222f4996`; still `orbis-pre-jump-cleared`; **15s hard** — maxcpus **ruled out** |
| b251 tsc-reliable | `0x297f19a6` / initrd `0xfc8507ef` | **K10:** +`tsc=reliable` (keep maxcpus=1); SFO **01.61** | **No** | **2026-12-09 ~06:04** stamp b251; launcher 5/5 bootargs 434/`0x45a333bb`; stage9/state2; still `orbis-pre-jump-cleared`; white LED **15s hard** — tsc=reliable **ruled out** |
| b252 hz-periodic | `0x47ff08c0` / initrd `0xfc8507ef` | **K11:** `CONFIG_HZ_PERIODIC=y` / `NO_HZ_IDLE=n`; keep tsc+maxcpus=1 + tick + PSI off + =m + G2; SFO **01.62** | **No** | **2026-12-09 ~07:09** stamp b252; launcher 5/5 CRC `0x47ff08c0`; stage9/state2; still `orbis-pre-jump-cleared`; white LED **15s hard** — HZ_PERIODIC **ruled out** |
| b253 k1a-neocine-probe | `0xffffffff` / initrd `0x0d4de28a` | **K1-a:** neocine + Android probe + android-pro args/vram4096; SFO **01.63** | **No** | **2026-12-09 ~08:29** stamp b253; launcher 5/5; stage9/state2; still `orbis-pre-jump-cleared` — 5.4+probe under android-pro path **ruled out** as sole fix |
| b254 k1b-r2-cmdline-probe | `0xffffffff` / initrd `0xebdc548b` | **K1-b:** neocine+Android probe + R2 bootargs/vram1024; SFO **01.64** | **No** | **2026-12-12 ~07:23** host `10.0.1.11`; launcher 5/5; stage9; still `orbis-pre-jump-cleared`; user **mostly blue LED blink every 3–5s** (b227-class Partial) — Android probe under R2 env **ruled out** for /init |
| b255 k1c-r2-full-keep | `0xffffffff` / initrd `0x4d943cbe` | **K1-c:** full R2 keep; SFO **01.65** | **Partial** | **2026-12-12 ~08:14** `/init` Yes `phase=r2-pre-switch-root` neocine 5.4; VRAM 1024M; **sdma0 -110** Fatal GPU; user **blue blink 3–5s** — Nazky rescue OK; Gladius IRQ/SDMA next |
| b256 k1d-pci-biosirq | `0xffffffff` / initrd `0x4d943cbe` | **K1-d:** +`pci=biosirq`; SFO **01.66** | **No** | **2026-12-12 ~08:52** stage9 OK; bootargs+biosirq on console; **orbis-pre-jump-cleared**; user blue+white 3–5s — biosirq **regressed** vs K1-c `/init` |
| b257 k1e-amdgpu-msi0 | `0xffffffff` / initrd `0x4d943cbe` | **K1-e:** +`amdgpu.msi=0`; SFO **01.67** | **No** | **2026-12-12 ~09:03** `/init` Yes; **cik_ih sw_init -22**; blue+white 3–5s — MSI off breaks IH |
| b258 k1f-sdma-halt | `0xffffffff` / initrd `0x4d943cbe` | **K1-f:** G2 + SDMA halt/reset; SFO **01.68** | **No** | **2026-12-12 ~09:18** stage9 OK; **orbis-pre-jump-cleared** — SDMA MMIO hang like G1 |
| b258 k1f-sdma-halt | *(repull)* | **K1-f confirmed** | **No** | **2026-12-12 ~09:42** still on console; `orbis-pre-jump-cleared` — **CLEARLY BREAKS** |
| b259 k1g-amdgpu-dpm0 | `0xffffffff` / initrd `0x4d943cbe` | **K1-g:** +`amdgpu.dpm=0`; SFO **01.69** | **No** | **2026-12-12 ~09:51** `/init` Yes; **sdma0 -110**; blue+white 3–5s — dpm0 ≠ HDMI |
| b260 k1h-orbis-gpu-clear | — | **K1-h:** Orbis GPU clear; SFO **01.70** | **superseded** | FTP’d; console took b259 instead |
| b261 k1h-orbis-gpu-clear | `0xffffffff` / initrd `0x4d943cbe` | **K1-h:** Orbis GPU clear+softreset + G2; SFO **01.71** | **No** | **2026-12-12 ~10:08** stamp OK; stage9; **orbis-pre-jump-cleared**; user long white → blue/white **1–2s** + **15s hard** — **CLEARLY BREAKS** (softreset class) |
| b262 k1i-orbis-gpu-halt | `0xffffffff` / initrd `0x4d943cbe` | **K1-i:** Orbis halt-only + G2; SFO **01.72** | **No** | **2026-12-12 ~10:23** stamp OK; stage9; **orbis-pre-jump-cleared**; blue/white **1–2s** + **15s hard** — **CLEARLY BREAKS** (any Orbis engine MMIO) |
| b263 k1j-amdgpu-aspm0 | `0xffffffff` / initrd `0x4d943cbe` | **K1-j:** pure G2 + `amdgpu.aspm=0`; SFO **01.73** | **No** | **2026-12-12 ~10:42** `/init` Yes `r2-pre-switch-root`; **sdma0 -110**; blue/white 1–2s — aspm0 ≠ HDMI |
| b264 k1k-amdgpu-cgpg0 | `0xffffffff` / initrd `0x4d943cbe` | **K1-k:** pure G2 + `cg_mask=0`/`pg_mask=0`; SFO **01.74** | **No** | **2026-12-12 ~10:59** stamp OK; stage9; bootargs had cg/pg; **orbis-pre-jump-cleared** — **CLEARLY BREAKS** (regressed `/init`) |
| b265 k1l-amdgpu-runpm0 | `0xffffffff` / initrd `0x4d943cbe` | **K1-l:** pure G2 + `amdgpu.runpm=0`; SFO **01.75** | **Yes** | **2026-12-12 ~11:26** `Initialized amdgpu` / fb0; **no sdma -110**; user HDMI + **psxitarch Arch** (R2 Nazky expected) |
| b266 o2-android-g2-runpm0 | `0x0b421d6a` / initrd `0x6bd71068` | **O2-b:** clean android-pro + G2 + runpm0; SFO **01.76** | **No** | **2026-12-14 ~20:53/~20:55** host `10.0.1.7`; stamp OK; 6.15+Lineage; stage9; **orbis-pre-jump-cleared**; user **white + 15s hard** — **CLEARLY BREAKS** |
| b267 r2-restore-runpm0 | `0xffffffff` / initrd `0x4d943cbe` | **R2-r:** restore b265 stack; SFO **01.77** | **Partial** | **2026-12-14 ~21:57** `/init` Yes `r2-pre-switch-root`; **sdma0 -110**; blue+white + 15s hard — **CRC-identical to b265** → dirty GPU after b266; cold AC next |
| b268 k1m-nosdma-mask | `0xffffffff` / initrd `0x4d943cbe` | **K1-m:** +`amdgpu.ip_block_mask=0xffffffdf`; SFO **01.78** | **No** | **2026-12-14 ~22:15** stage9 OK; **orbis-pre-jump-cleared**; blue+white + 15s hard — **CLEARLY BREAKS** |
| b269 r2-restore-b265 | `0xffffffff` / initrd `0x4d943cbe` | **R2-s:** drop nosdma; G2+runpm0; SFO **01.79** | **No** | **2026-12-14 ~22:44** orbis-pre-jump-cleared; blue+white 15s — still dirty after b268 |
| b270 stock-baikal-parity | `0xffffffff` / initrd `0x4d943cbe` | **K1-n:** IOMMU+VRAM+softreset (linux-1024mb); SFO **01.80** | **?** | **2026-12-14** shipped (untested / user paused) |
| b271 linux-pro-parity-mts | (neocine-mts) / Nazky | **K1-o:** exact linux-pro bootargs + mts bzImage; SFO **01.81** | **Not on console** | **2026-12-21 audit:** FTP upload failed (`tmp/android-tv-ftp-b271.log`: curl (7) connect refused) — never installed |
| b272 s0-calibrate-parity | `0xf4fe2715` / initrd repack `60fa24d7` | **S0:** 6.15 + **0002r** (skip Baikal EMC/WDT TSC calibration MMIO — neocine 5.4 never touches it) + android-pro cmdline aligned to linux-pro (acpi=noirq, dpm=0, runpm=0, noncq, no edid_firmware; dropped maxcpus/tsc=reliable/preempt) + **G2** loader + init logs-before-amdgpu; SFO **01.82** | **No** | **2026-12-21 ~04:28 pull:** stamp b272 / SFO 01.82, post-refresh verify 5/5, kexec CRC `0xf4fe2715`/`0x7b1f30ae` state=2 layout_ok, stage 9 → jump; **white LED, no HDMI, no `bootstrap.log`** → died pre-/init like b151–b266. Calibrate (FN-H) **not sufficient**. Built (PKG sha256 `54bb6422…260e`, 3,121,479,680 B, validation passed); delivered over SSH from Arch to `/ps4hdd/data/pkg/Android-TV-baikal-kernel.pkg` (= Orbis `/data/pkg`); compare vs b266. See `docs/BAIKAL-PRO-ANDROID-ROADMAP.md` § 10 |
| b273 k1-0-neocine-android | `0xffffffff` (5.4 bzImage self-CRC) / initrd repack | **K1-0:** `5.4.247-neocine-1.1-mts-android` = linux-pro neocine-mts + Android kconfig (binderfs, quota, cpusets, veth, iptables, SELinux, ION, squashfs; amdgpu builtin) + **android-pro-54** (linux-pro bootargs + runpm=0 + Android tokens, vram 1024) + **G2** loader as b265; init: amdgpu-builtin guard; start/autoboot: xt_quota2 insmod non-fatal (6.15 .ko aborted `set -eu` on 5.4); SFO **01.83** | **No** | **2026-12-21 ~05:15 pull:** verify 5/5, kexec OK vram 1024, no bootstrap.log; user: **self power-off after ~2 min, no light, no HDMI** (≠ b272 white hang) — matches init HDMI-failsafe 90 s `reboot -f` → /init likely ran, GPU/HDMI + HDD log failed. Cmdline dropped `drm.edid_firmware` (loader injects real EDID) + added untested linux-pro args. | **2026-12-21** built (PKG sha256 `4fe82850…60c4`, 3,121,020,928 B, validation passed); FTP to `/data/pkg/Android-TV-b273-k1-0.pkg` (old SSH-copied b272 file is uid 1000 / 644 → GoldHEN FTP 550 on overwrite); first Android userspace on the kernel family that reaches /init on this Pro |
| b274 k1-0-b265-cmdline | (b273 kernel/initrd) | b273 + **exact b265 ATV cmdline** (R2 b239 args + runpm=0, EDID back, no acpi=noirq/clocksource/dpm0/noncq) + Android tokens; SFO **01.84** | **Yes — FIRST SUCCESS** | **2026-12-21 ~05:30** user: **HDMI shows Linux log text** on the Android stack; HDMI photo 05:33: amdgpu Initialized with real EDID (fb0), sda incl. sda27 found, `/init` at 14.87 s, last line `Early logs: internal HDD…` then silence → **hung in early_hdd_logs** (cryptsetup/mount). (Correction: the ping seen at 10.0.1.7 was a stale ARP-cache entry, not proof of Linux networking (this /init does not configure eth0 before Android start) — retracted.) **Root cause of b273:** cmdline dropped `drm.edid_firmware=edid/my_edid.bin`. |
| b275 hdd-log-no-udev | (b273 kernel) / initrd repack | b274 + **`DM_DISABLE_UDEV=1`** (libdevmapper udev-cookie wait suspected for the b274 hang) + `timeout` on cryptsetup/mount/umount + no concurrent `ps4-early-log` loops; same env in androidtv-ps4-start; SFO **01.85** | **No (still hung)** | **2026-12-21** SSH → `/data/pkg/Android-TV-baikal-kernel.pkg` (sha `2aa1550d…`), only Android PKG left on console — **2026-12-22 pull (SSH from Arch):** b275 run left `bootstrap.log` at `orbis-pre-jump-cleared`; the `.txt` files in that pull were from the **b274** run (boot_id b274, Linux clock), proving b274 already mounted the HDD and copied them → real hang = `grep … /dev/kmsg` (never EOF), still present in b275 |
| b281 quota2 (other session) | `141d73b9` kernel (xt_quota2 builtin) | b280 + xt_quota2 + crash-loop breaker + 900/420 s boot wait; SFO 01.91 | **YES — ANDROID TV RUNS** | **2026-12-26** Spotify plays, Ethernet (macvlan eth0 10.0.1.6), root adb + dropbear SSH (manual), TV shims, Facebook/Instagram/Hill Climb. Wi-Fi: no (mwifiex netns EOPNOTSUPP, verified live). BT: no (`module_cfg_cmd(f1) failed`, rebind does not help, verified live). |
| b283 bt-wifi | `a89bbcec` (my build: b281 config + mwifiex NETNS_OK/PS-off) | + loader `ATV_WLANBT_RESET` + rc atv_sshd/zram/orient; SFO 01.93 | **No** | **2026-12-27** launcher 5/5, kexec OK, stage 9; `bootstrap.log` placeholder, no HDMI, no network → died in kernel before amdgpu fbcon (~13 s). |
| b284 no-wlanbt | `a89bbcec` (same as b283) | b283 minus WLANBT reset (loader flags == b281); SFO 01.94 | **No** | **2026-12-27** identical failure → WLANBT reset is **not** the (sole) cause; common factor of b283/b284 = my kernel build (+ my initramfs repack). |
| b285 b281-kernel-ab | `141d73b9` (b281 original) | A/B: b284 initramfs/rc + original b281 kernel; SFO 01.95 | **No** | **2026-12-27 02:02** dead before /init (placeholder bootstrap.log, no HDMI). Byte-diff vs b281 package: kernel, bootargs, vram, `linux.elf`, kexec loader (11.00), `init`, start scripts **all identical**; differs only in `opt/androidtv-ps4/androidtv-ps4.rc` (+atv_sshd/zram/orient, 703→2272 B) and the rebuilt `eboot.bin` (stamp/SFO, built on this account). |
| b281 re-test | (b281 PKG reinstalled) | known-good, unchanged | **YES** | **2026-12-27** boot logs on HDMI right after b285 failed → console state was NOT the cause; **the rc file and/or eboot.bin difference breaks boot**. **Lesson: every file and every change matters — one change per build, A/B against b281.** |
| b286 b281-initramfs-ab | `141d73b9` + b281 initramfs | byte-identical to b281 except eboot stamp `1.1-b286-b281-initramfs-ab` (26 chars); SFO 01.96 | **No** | **2026-12-27 03:10** pre-/init. → stamp is the trigger (b281-stamp rebuild = byte-identical eboot). |
| b287 quota2 | b286 with 15-char stamp `1.1-b287-quota2`; SFO 01.97 | payload 1,024,241 B (== b281) | **YES** | **2026-12-27** boot logs on HDMI → **stamp-length rule confirmed on console**. New known-good build from this account. |
| b288 sshdon | b281 kernel; initramfs **repacked here** = b281 cpio + atv_sshd rc (+176 B xz: 10,205,144) | 15-char stamp, payload 1,024,241 B; SFO 01.98 | **No** | **2026-12-27** pre-/init, no HDMI. Launcher diff vs b287: only stamp, initramfs size/CRC, `dest_end` +0xB0. **Repack is not reproducible here**: repacking b281's unchanged content gives 10,204,784 B (`24a10217`) vs b281's 10,204,968 B (`b6c6cf64`) — same cpio, different xz bytes/size. |
| b289 repack (diagnostic) | b281 kernel; initramfs = this account's repack of b281 content (no rc change, 10,204,784 B, −184 B vs b281) | 15-char stamp; SFO 01.99 | **YES** | **2026-12-27** boot logs → this account's repack/xz bytes are fine. b288 (+176 B) failed → either rc content or an initramfs **size ceiling** near b281's size. |
| b290 rcpads (diagnostic) | b289 + ~8 KB random comment lines in androidtv-ps4.rc (no functional change) → initramfs 10,209,584 B | 15-char stamp; SFO 02.00 | **No** | **2026-12-27** no HDMI → **initramfs size ceiling confirmed**: boots ≤ 10,204,968 B (b281/b287, b289), dies ≥ 10,205,144 B (b288, b290). KASLR is off (not the cause). Guard added: build refuses initramfs > 10,204,968 B / payload > 1,024,241 B. |
| b291 trim15 | b289 minus dead 6.15 modules (xt_quota2.ko, psx_mts_net.ko) → initramfs 10,191,408 B | not shipped (folded into b292) | — | Headroom only. |
| b292 batch4 | first batched build: b291 trim + launcher handoff countdown 12/8 → 5/2 s + detected identity (Sony PS4 Pro Baikal) + 1 GiB zram; initramfs 10,192,032 B, payload 1,024,241 B | 15-char stamp; SFO 02.02 | **No** | **2026-12-27** died after the jump, before /init (bootstrap `orbis-pre-jump-cleared`, no HDMI logs). dest_end 0x91d8510 < proven 0x91db798 → not the size ceiling. Only pre-/init change = 5/2 s countdown → prime suspect; b293 restores 12/8 with the same initramfs. NB: stale b289 Linux logs stay in logs/ when /init never runs — check bootstrap.log + sfo build first. |
| b293 cdwait | b292 with the handoff countdown back to 12/8 s; same initramfs (10,192,032 B), payload 1,024,241 B | 15-char stamp; SFO 02.03 | **No** | **2026-12-27** died after the jump, before /init, same as b292 (`handoff in 12 s`, dest_end 0x91d8510, bootstrap `orbis-pre-jump-cleared`). **Countdown ruled out.** A *smaller* initramfs died → the "≤ 10,204,968 B boots" ceiling is disproven as a sufficient rule. |
| b294 uiboot | b293 + launcher notification "PS4 Android TV Booting" + boot status on the last slide + start script loads modules from `/lib/modules/$(uname -r)`; initramfs 10,191,400 B (sha 4d51e2c4…), payload 1,024,241 B | 15-char stamp; SFO 02.04 | **YES** | **2026-12-27** boot logs on HDMI, Android boot complete in ~2 min. `ro.product.model=PS4 Pro Baikal`, manufacturer Sony, Pixel fingerprint kept; 1 GiB zram swap on; custom device name kept. A *changed* initramfs booted, close to b292/b293 (which died) but with a different eboot and the module-path fix. Byte-level luck again. |
| b295 frozen | frozen b294 initramfs (sha 4d51e2c4…, 10,191,400 B) + launcher notification + splash fix + installer MINIMAL translation sync | 15-char stamp; SFO 02.05 | **Yes** | **2026-12-27** booted twice (identity PS4 Pro Baikal, zram); released as **v1.0.0**. Live tests on it: Wi-Fi handoff works; CEC RX via CQ page 0x80 seen; ps4-cec deadlock; mwifiex card reset keeps Orbis FW |
| b296 wifins (try 1) | b295 + HDD overlay Wi-Fi handoff; kernel/initramfs/kexec/payload byte-identical to b295 (launcher verify CRCs equal, dest_end 0x91d8298) | 15-char stamp; SFO 02.06 | **No** | **2026-12-27** died after the jump, before /init (bootstrap `orbis-pre-jump-cleared`, no picture, hard power). Launched right after a slow, messy soft reboot from b295 Android that still had a deadlocked `ps4-cec` and a reset Marvell card → **same Linux inputs as a booting build died: console state, not bytes, is a boot factor**. Retest after a clean power cycle pending |
| b296 wifins (try 2) | same installed b296, no reinstall | after a full power-off | **Yes** | **2026-12-27** boot logs on HDMI, Android boot_completed, model PS4 Pro Baikal; **Wi-Fi automatic**: `atv-wifi-handoff` (post-fs-data, 0.5 s) set NETNS_OK on phy2 and moved the radio, `wlan0` in Android, Wi-Fi enabled. Proves try 1 was console state. Guardrails added (`scripts/ps4-android-reboot.sh`, `/dev/atv-dirty`, BAIKAL-WHAT-WORKS "Guardrails") |
| b297 btrset (try 1) | b296 + loader `kern.wlanbt(0x2)` under MINIMAL (`ATV_WLANBT_RESET 1`, kexec.bin changed, same size 35016 B); payload 1,024,241 B; kernel/initramfs/bootargs/vram/linux.elf identical to b296; overlay + `atv_wifi_stainfo.ko` | 15-char stamp; SFO 02.07. Preceded by an Android session that dropped to Orbis on its own during an SSH upload | **No** | **2026-12-27** no HDMI, no boot logs, no network (10.0.1.6/.29 and Orbis all silent) → hung before Linux networking. |
| b297 btrset (try 2) | same installed b297 | after a full power-off (power button, needed to leave the hang) | **No** | **2026-12-27** identical: no HDMI, no logs. Verdict at the time: the wlanbt reset kills boot. **Downgraded to unproven by b298** (same death with boot files byte-identical to b296). `ATV_WLANBT_RESET` back to 0 (test pins it); new guard: `atv-build-k1.sh` refuses any boot-file change unless `ATV_BOOT_EXPERIMENT=1`. |
| b298 wifisg | b296 boot files byte-identical (guard: kernel, initramfs 4d51e2c4, bootargs, vram, linux.elf, kexec.bin SAME; payload 1,024,241 B) + overlay `atv_wifi_stainfo.ko` | 15-char stamp; SFO 02.08. Preceded by b297 try 2 hang → hard power-off → Orbis → FTP log pulls + 3 GB FTP upload → PKG install → launch | **No** | **2026-12-27 ~09:05** launcher: verify 5/5, payload delivered, kexec layout_ok, stage 9, display released; `bootstrap.log` still `orbis-pre-jump-cleared` → died between the jump and `/init`. Only pre-jump difference vs b297: `params_pa` 0x478e4000 (b297 0x1a650000; staged pieces 5+5, smallest 1172 KB). Early-boot scratch wiped by the hard power-off. **Pre-/init deaths happen with unchanged boot files** (b296 try 1, b298): a single death no longer proves a boot change bad; repeat from a fresh power-on before any verdict. Kernel workspace 0x6000000–0x8677000 vs initramfs at 0x8800000: no overlap (1.5 MiB gap); staged pieces validated outside it. |
| b299 btheal | b298 boot files byte-identical (guard SAME on all five, payload 1,024,241 B) + overlay atv-bt-heal / atv-wifi-powersave / atv-boot-report / atv-log | 15-char stamp; SFO 02.09. **Dirty launch** (no full power-off after the b298 hang and the FTP upload; user report) | **No** | **2026-12-27** no picture, no network (Orbis FTP and adb silent); console left hung, logs not read. Same bytes as b296 (booted from a full power-off) → **no verdict on b299**; the dirty state is the likely factor. **2nd launch: BOOTS** (Android up, adb, Wi-Fi). Bluetooth then proven live on this session: EMC power-cycle + card reset → fresh FW, BT on, DualSense paired after controller power-save off. |
| b301 btboot | b299 boot files byte-identical + overlay: `atv-bt-power` (exec_start at post-fs-data: EMC power-cycle, card reset, controller power-save off), then `exec_start atv-wifi-handoff`, then the framework (strict order); `atv-bt-heal` removed; `atv-wlanbt-power` + `atv-hci` binaries shipped; read-only per-boot checks `atv-bt-status` (Bluetooth on, controller ready, power-save off, paired/connected counts) and `atv-net-status` (LAN first, Wi-Fi fallback, Private DNS, Wi-Fi power-save); `snd-aloop.ko` (T24 DualSense audio, step 1) | 15-char stamp; SFO 02.10. Whole step run live on b299 first: 5 s, fresh controller, power-save off survives the Bluetooth stack taking it, Wi-Fi back | **Yes on try 3** (tries 1–2 No) | **2026-12-27** try 1: launched right after a dirty soft reboot (reboot guard had refused it), no boot logs. Try 2: Linux and Android ran; **the frozen start script's HDMI failsafe rebooted at 86.68 s** ("No Android display frame within 45s after graphics startup"; graphics start 41.47 s, deadline 86.47 s). The Bluetooth step itself worked: power-cycle, fresh firmware download, Wi-Fi handed over. Where the time went (`scripts/atv-boot-timing.sh`): **bpfloader 15.7 s** because fbcon draws all 4,174 of its verifier lines on HDMI at ~3.6 ms each (same 15.7 s on b280; 0.25 s on b278, which had no fbcon) + **atv-bt-power 5.7 s** exec_start. b280 had only 8.4 s of margin (first frame 36.6 s after graphics start), so b301's +7 s ate it. Overlay log lines were missing because `stdio_to_kmsg` writes to /dev/null on this user build and running.log keeps only Wi-Fi/network logcat. Fixed in b302 (overlay only). **Try 3 (same install, 18:53): BOOTS**, boot_completed: zygote 73.25 s (try 2: 73.83 s), bootanim 82.97 s (84.15 s), bpfloader 15.6 s again. About 1 s faster, so it beat the 45 s limit. A boot this close to the limit passes or fails by chance. Network check OK (LAN first). Controller side OK: hci0 ready, power-save 0, firmware 15.68.19.p54. **But Android Bluetooth ended OFF.** At 18:55:30 the system killed the Bluetooth process for a package change ("change com.android.bluetooth"). Its restarts aborted with `Can't stop stack, last instance: stopping Storage Module` (startup failed, then the shutdown timed out) while the load average was 15–20 (first minutes after boot, Play services updating). After 6 restarts Android gave up ("Reach maximum retry"). `atv-bt-status` logged `boot check PROBLEM: state=OFF`. One `cmd bluetooth_manager enable` at 18:59:37 (load still ~20) came up ON and the DualSense stayed bonded. The detailed startup logs had rotated out of the 256 KiB logcat buffer. |
| b302 silent | b301 boot files byte-identical + overlay: `atv-console` (exec_start at post-fs-data, before bpfloader: kernel console draws only warnings and errors, `ignore_loglevel` off, printk 4; ring buffer and kernel.log unchanged); `atv-log` also writes single messages to `/dev/kmsg` (overlay steps visible in kernel.log after a failed boot); `stdio_to_kmsg` removed (no-op here); guardrail `scripts/atv-boot-timing.sh` | 15-char stamp; SFO 02.11 | **YES** (first try) | **2026-12-27 19:34** booted first try after a guarded clean soft reboot. `atv-boot-timing.sh`: bpfloader **0.25 s** (was 15.7 s), zygote 58.2 s (b301: 73.3 s), bootanim 67.9 s (83.0 s), first frame 70.84 s = 29.2 s after graphics start, **margin 15.8 s** (b280: 8.4 s). Network check OK (LAN first). **Bluetooth ended OFF again, same as b301 try 3**: the stack was up and talking to the controller, then ActivityManager killed it ~120 ms after user 0 finished unlocking (`am_kill ... change com.android.bluetooth`). Every restart then aborted with `Can't stop stack, last instance: stopping Storage Module`, and Android stopped retrying. The persistent logcat on disk (/data/misc/logd, logcatd) kept the whole sequence. No log names the caller of the component change. |
| b303 logbuf | b302 boot files byte-identical + overlay: `atv-logbuf` (4 MiB main/system/crash/events from post-fs-data; `persist.logd.size` is read before persistent properties load), `atv-bt-status` second line on a problem (crash count, Android's last stop reason, abort count and message, addresses masked), `atv-boot-times` (per-boot service start times at boot completion), `scripts/atv-pull-boot-logs.sh` (FTP or Android SSH, then the margin) | 15-char stamp; SFO 02.12. All four run live on b302 first | **No ×3** (tries 1–3) | **2026-12-27: three launches, all DIED BEFORE /init** (try 1 after a soft reboot from Android, tries 2–3 after holding the power button). Same picture every time: Launcher clean through stage 9 (payload 1,024,241 B delivered, kexec armed, display released), then no signal and Linux wrote nothing (progress.log holds only `orbis-pre-jump-cleared`). Boot files byte-identical to b302 (booted first try), and the overlay is unpacked only after /init, so this is the known random pre-/init death (b296, b298), not b303. `atv-boot-timing.sh` read b302's leftover files as a good boot; it now compares the launched build with the Linux logs and says DIED BEFORE /init. Checked after try 3: the installed `bzImage-baikal` and `initramfs.cpio.xz` downloaded over FTP are byte-identical to the known-good files (sha256 141d73b98531 / 4d51e2c4195b), so the Android-SSH upload corrupted nothing. The only boot-relevant source change from b302 is the 15-char stamp (payload 1,024,241 B both; its sha256 differs because the stamp is compiled in). Gaps found: the launcher checks only the size of `bzImage-baikal` (expected CRC is the skip value), and the build guard compares only the payload size. A/B 21:01: **b302 itself (booted first try at 19:3x) also DIED BEFORE /init**, so the console state decides, not the build. Its launch log differs from b302's good one only in timings, addresses and one line: `Old single-block method: block free` (good) vs `no free block` (dead) — whether Orbis had one free 9.6 MB physical block above the kernel destination at launch. Across every saved launch log: no free block → 7 of 8 died before /init (b292, b293, b297, b303 ×3, b302 retry; b301 lived); block free → 1 of 1 booted (b302). The staged pieces were the same 5 × 2 MiB every time, so staging itself does not change; the line measures how much of Orbis's low memory is in use. Open question: the gather writes the kernel to 96–146 MiB physical without reserving it from Orbis, so a device still using memory there could corrupt it. Pass = boots first try, margin ≥ 10 s, the `why:` line names the Bluetooth stop if it recurs, boot times line present. Diagnostics build: the Bluetooth fix comes once the cause is known. |
| b304 emitr1 | b302 boot files byte-identical + overlay: the one emitter (`atv-log`: `[date time]` or `[T+Ns]` stamp, info/warn/error levels, no empty lines, kernel log + logcat + per-boot `/data/misc/atv/boot.log` with the previous boot kept, Nazky marks on HDMI only before SurfaceFlinger runs), every overlay step through `atv-run` (stray output becomes warnings; ok / failed (exit N) / stopped by signal N + seconds), `atv-bt-status` logs the Bluetooth app's component changes since boot (raw copy at post-fs-data, decoded after boot: abx2xml starts a Java VM, too heavy before the first frame) | 15-char stamp; SFO 02.13. Emitter and atv-run proven live on b302 | **No** (try 1) | 2026-12-27 ~21:2x: DIED BEFORE /init, launch log `no free block` (the 8th of 9 such launches). Boot files = b302. Pass = boots first try, margin ≥ 10 s, every overlay step logs one result line, the components line names what changed if Android kills Bluetooth again. |
| b305 logbox | **Announced launcher experiment** (eboot UI only) on b304: the Orbis boot panel's log box gets fixed slots from stage 1 on (status 1 line, detail 2 lines, log 9 lines at 26 px; panel starts at y 240 instead of 300), so it stops moving and stops cutting the stage 7-9 text to 5 lines. Kernel, initramfs, bootargs, payload and kexec byte-identical to b302 | 15-char stamp; SFO 02.14. User request 2026-12-27 | **YES (try 1)** | **2026-12-27 21:40, booted first try** from a `no free block` launch (so that line is a correlate, not the cause: 8 of 10 such launches died). Margin 15.35 s, bpfloader 0.25 s. Overlay: network OK (LAN first); Bluetooth ended OFF again: components unchanged since boot, timeline ON → user unlocked +4.9 s → the Bluetooth app's own MAP/OPP/PBAP unlock handlers +14.3 s → killed `change com.android.bluetooth` 75 ms later, then 5 crashes. Pass = boots like b304, stage 7-9 text shown whole in a box that never changes size. |
| b306 msioff | **ANNOUNCED BOOT EXPERIMENT** on b305: the stock linux-1024mb MSI-off step (`ATV_STOCK_BAIKAL_MSI 1`: Baikal funcs 0–7 ACPI, Ethernet, SATA, SD/MMC, PCIe glue, DMA, DDR3/SPM, xHCI, between IOMMU off and the VRAM/GPU reset) + HDD overlay only (after /init, so the pre-/init verdict stays clean): `atv-kmsg` (error-level kernel lines through the one emitter from atv-console until the boot animation, raw console quiet, console level restored), loaded-module checks through `/sys/module`, Bluetooth timeline line. Why: deaths track the Orbis memory state at launch (`no free block` → 8 of 9 died, including b302 itself), and the stock loader that boots from dirty states quiesces these devices. Payload size guard overridden (`ATV_ALLOW_SIZE_GROWTH=1`): the 1,024,241 B limit came from b283–b286, which the state explains as well | 15-char stamp; SFO 02.15 | **No** (×2) | **2026-12-27 22:2x try 1: DIED BEFORE /init**, launch log `no free block`, scratch wiped by the hard power-off (no stage markers). Uploaded over Android SSH (sha256 verified). **Try 2 (22:3x): DIED BEFORE /init** the same way (`no free block`, launch reached stage 10, Linux wrote nothing, scratch wiped). MSI-off is 0 for 2 from `no free block` launches, so it does not fix the dirty-state deaths; reverted in b307 (`ATV_STOCK_BAIKAL_MSI 0`, b305 boot files). |
| b307 vendor | **b305 boot files byte-for-byte** (`ATV_STOCK_BAIKAL_MSI 0` again) + launcher UI + HDD overlay only. Launcher: boot panel back in the bottom band (the TV picture stays visible), one title + one normalized row per stage ("Stage 7: Linux ready" / "handoff in 12 s | layout ok, VRAM 1024 MB, initrd CRC … | logs saved to HDD first"); HDD logs unchanged. Overlay, from a root-cause find in the base image: `/system/etc/init.sh bootcomplete` (an init exec, 106–121 s on b301/b302/b305) sources `/vendor/brtdtv/tweaks.sh`, `tweaks2.sh`, `mount.sh`, `block.sh` as root. PS4 copies replace the first three: tweaks.sh without `pm disable` + `pm enable com.android.bluetooth` (the "change com.android.bluetooth" kill on every boot, T5); tweaks2.sh without dirty ratios 80/50, `sync` + `drop_caches`, MTU 1000/9000, IGMP limits, thermal trips 99999, `persist.mac` (T13, T7); mount.sh does nothing (it lazily unmounted block mounts and mounted USB partitions). `atv-storage` bounds writeback at post-fs-data (16/64 MiB, kill switch `persist.atv.writeback`) and logs iowait after boot; `atv-boot-times` logs how long init.sh held init; the boot report lists modules through `/sys/module`. b306's overlay (kernel log relay, BT timeline) gets its first boot here | 15-char stamp; SFO 02.16 | **YES** (try 1) | **2026-12-27 23:18 BOOTED first try**: first frame 31.44 s after graphics start (margin 13.56 s). **Bluetooth fixed:** state ON, "Bluetooth crashed 0 times", no `change com.android.bluetooth` kill, components unchanged, controller ready, 1 paired. `init.sh bootcomplete` held init **43.5 s** (was 106–121 s); boot completed 158.3 s; the PS4 vendor tweaks took 27.3 s at boot load (the same commands take ~1 s idle: they are victims of the boot I/O storm). Writeback bounded as planned (2 MiB unwritten), yet iowait 78.2 % with load 39.5 in the first minute after boot: **reads** dominate (2.8 GB from disk in 7 min). Live A/B on b307: cold start of TV Settings after `drop_caches` read 87–258 MiB in 4.2–6.0 s with the image's 512 KB read-ahead on every layer (sda, dm-0, loop0–3), 33–48 MiB in 2.1–3.5 s at 128 KB (restored to 512 afterwards; b308 sets 128). **Kernel log relay never ran:** `atv-log -k FROM` ends with a `shift` on an empty argument list, and mksh exits on that error (the Mac's sh only returns 1, so tests passed); fixed in b308 with tests under dash. |
| b308 atvlog | **b307 boot files byte-for-byte** (bzImage 141d73b98531, frozen initramfs 4d51e2c4, bootargs, vram, linux.elf, kexec.bin 9fd4954c; payload 1,024,241 B; eboot same size as b307, 1,584,528 B) + launcher text + HDD overlay only. Launcher: every screen and log line says Android TV / Android TV 13 instead of Linux (`ATV_OS_NAME`/`ATV_OS_FULL` in build-id.h). Overlay: `atv-log -k` no longer shifts past its last argument (under mksh that ended the relay at once in b306/b307), so the kernel log relay runs for the first time; warning/error kernel lines from before the relay (still in the buffer) and later warnings go to boot.log, only new errors are drawn on HDMI; read-ahead 128 KB on every block layer by `atv-storage` at post-fs-data, the image's 512 KB loop removed from tweaks2.sh. Overlay shell tests now run under dash. | 15-char stamp; SFO 02.17 | **YES** (try 1) | **2026-12-28 ~01:32 BOOTED first try**, launched from Orbis after a power-off. Boot completed 152.6 s (b307 158.3 s); `init.sh bootcomplete` held init 27.7 s (b307 43.5 s). **Kernel log relay ran for the first time:** on at 63 s, done 6 s later, console level back to 4. Read-ahead 128 KB on loop0–3, sda and dm-0; writeback bounded at 59 s. Bluetooth: `atv-bt-power` cycled the chip at 53 s, hci0 ready at 56 s, boot check state ON, 1 paired. boot.log had 2836 lines, 2762 of them kernel-buffer records, mostly bpfloader verifier output (userspace warnings, priority 12): b309 relays only kernel-facility warnings. **After boot:** turning Bluetooth off in TV Settings aborted the stack (`Can't stop stack, last instance: stopping Storage Module`, the same abort as 6 tombstones on 2026-12-27): its 5 s stop budget ran out in two fsyncs of bt_config.conf, because every fsync on /data flushed the whole data.img on UFS2 (74–195 ms idle, 4–16 s while apps write). The stack restarted in a loop and the DualSense bond failed after it. Live fix: `write through` on the /data loop device (fsync 28 ms; Bluetooth off 0.94 s, on 0.64 s, Storage Module stop 1 ms); b309 sets it in `atv-storage`. Display power-off (KEYCODE_SLEEP) hung system_server and restarted the framework: never use it on this console. |
| b310 dstrsv | **ANNOUNCED BOOT EXPERIMENT** on b309: loader `kexec.bin` only (`9fd4954c` → `6036cb43`, 34,824 B, smaller), overlay and the other 4 boot files byte-identical. Before arming, the loader reserves the gather destination `[0x6000000, dest_end)` with `kernel_alloc_contig_in` (whole-window request, so it can only land at `0x6000000`; M_WAITOK, so Orbis reclaims the window if it can). **Never-freeze guard:** if the destination cannot be held **and** the old single-block method finds no free block, the loader refuses with `ENOMEM` (code 12) **before** it arms or jumps, so Orbis stays alive. UART-only diagnostic strings trimmed to keep the payload ≤ 1,024,241 B (shipped 1,020,401 B). | 15-char stamp; SFO 02.17 | **No (refused, by design)** | **2026-12-29:** several dirty-open attempts, all identical — stage 4 → `no free block` → destination could not be reserved (`0x6000000` is low memory Orbis holds **wired**, so the M_WAITOK reclaim fails fast, not after a stall) → **refused with code 12 and warm-rebooted to Orbis; none froze.** This is the win: the old `no free block` path froze the screen (hard power-off needed) 7 of 8 times (b303 row). b310 does **not** yet boot from a dirty state — that needs a cold, block-free start (clean-state rule) or relocating the load address off wired low memory. Notice shown: "could not reserve Linux startup memory; your installation is preserved". Because the refuse keeps Orbis's HDMI output alive, the "why" can be painted on the TV from the launcher panel (b311 feature). |
| b311 hdmiwy | **b310 loader byte-for-byte** (kexec.bin `6036cb43`, the never-freeze reservation + guard unchanged — no "harder reclaim/flush" added: b310 proved `0x6000000` is wired, so reclaim fails fast and flush can't move it) + eboot (launcher/payload) + HDD overlay. **CORE — the boot outcome is now shown on HDMI whenever Orbis survives a failed start:** the payload reboots only after the ARM commit (`out.stage >= 8`); before ARM, Orbis and its HDMI output are alive, so the launcher paints the reason (plain-English code, what to do, `[attempt #N]`), holds it ~15 s (panel refreshed), then warm-reboots itself (`boot-stage.c` fail_hold / fail_hold_detail on every pre-ARM stop; payload `payload_warm_reboot_orbis` now gated on `stage >= 8`). One failure path feeds both `launcher.log` and the panel so they agree; `/logs/attempts` holds the persisted count. This fixes b310's "rebooted to Orbis without showing why" (the payload rebooted out from under the launcher). Overlay, post-/init so it cannot touch the pre-/init path: `atv-game-perf` (CPU governor → performance for MLBB), `atv-stay-awake` (never drive the display off → never the KEYCODE_SLEEP system_server hang), `atv-usb-storage` (mount USB mass storage present at boot), `atv-mem-tune` (raise `vm.swappiness` so cold pages compress into the 1 GiB zram), `atv-ui-tune` (snappier UI). All `late_start`/`oneshot`, kill-switched, universal, no watcher. | 15-char stamp `1.1-b311-hdmiwy`; SFO 02.18 | **HDMI-why: YES; reboot: LOOPED** | **2026-12-29 field-tested (dirty open).** CORE WIN: the launcher painted the reason on HDMI — the user saw "reboot PS4, no memory" — so HDMI-shows-why **works on console**. BUT the ~15 s hold then warm-rebooted, and a warm reboot does **not** clear a fragmented Orbis, so it rebooted into the same no-free-block refuse and **looped with a black screen** until a hard power-off (the display did not re-init after the first warm reboot). Also seen: the stage-4 reserve sometimes **stalled ~30 s at ~1 fps** (the M_WAITOK reclaim, ~15 s × 2 tries) before refusing. Log deep-dive confirmed **Linux never booted on b311** — both launches refused at stage 4 (`attempts` #1/#2, code 12); the large HDD `dmesg.txt`/`android-stages.log`/`display-ready.log` are STALE from b308's Dec-28 cold boot (`boot_id=1.1-b308-atvlog`), not b311. Fixed in **b312** (loader M_NOWAIT → no stall; eboot paint-and-stay → no loop). Lint clean, 203 tests pass. |
| b312 noloop | **b310 loader + b311 overlay as the base; TWO failure-path fixes (a clean boot stays byte-identical in behaviour — zero regression to the working path).** (1) **LOADER** (`kexec.bin`): the destination reserve now uses **M_NOWAIT**, not M_WAITOK — `kexec.c` calls `kernel_alloc_contig_in` with the new `nowait=1` flag (one function, no duplicate — single source of truth). That header's own comment: an M_WAITOK contig miss **stalls ~15 s**; with `tries=2` the wired `0x6000000` gave ~30 s of ~1-fps thrash and then failed anyway. M_NOWAIT succeeds instantly when the window is free (clean boot) and fails instantly when not (dirty) → no stall. (2) **EBOOT** (`boot-stage.c`): a pre-ARM failure paints the reason and **STAYS** (panel refreshed ~2 Hz ~1 h, then exits to the Orbis home screen) — **no warm reboot**, so no loop. Keeps b311's reason + `[attempt #N]`, payload reboot only post-ARM, the one emitter, `/logs/attempts`. (b312 is one build: the eboot no-loop fix plus the loader M_NOWAIT no-stall fix together.) | 15-char stamp `1.1-b312-noloop`; SFO 02.19 | **Refuse-and-stay works; still no boot (by design)** | **2026-12-29 field-tested.** Instant-refuse + paint-and-stay confirmed on console: result file showed **stage=5 rc=12 elapsed 0.10–0.12 s** (M_NOWAIT refuse, no 30 s stall), reason painted, no loop. One attempt also died **before stage 1** (0-byte result = non-deterministic pre-/init death; launcher then spun the full 300 s at ~1 fps). **Key finding:** even a **clean cold boot** (attempt #5, straight after a power-cycle) still refused with **rc 12** — the fixed `0x6000000` window is held (GoldHEN + its BinLoader host + the app pin low memory, and it is WIRED), so the fixed address is unavailable even clean. This proved the fixed window must be relocated → **b313**. |
| b313 reloc1 | **ANNOUNCED BOOT EXPERIMENT** (`ATV_BOOT_EXPERIMENT=1`). Loader `kexec.bin` only (34,952 B, 64 B **smaller** than known-good after trimming UART strings for headroom); eboot, kernel, frozen initramfs, bootargs, linux.elf, HDD overlay all b312 byte-for-byte. **The fix b310–b312 named but deferred: RELOCATE the kernel gather destination off the wired `0x6000000`.** The stub always gathered the kernel to the FIXED `[0x6000000, dest_end)` window; when occupied (GoldHEN + BinLoader host + app, WIRED → reclaim can't free) prepare refused **rc 12 even on a clean boot** (b312 finding). b313 still **prefers `0x6000000`** — when it is free the boot is byte-identical to b312, zero regression — but when it is not, it reserves a `kernel_alignment`-aligned block of the SAME span **anywhere** in usable low RAM via `kernel_alloc_contig_in([0x6000000, allocation_high), M_WAITOK` (reclaim/compaction can produce a contiguous block — productive here, unlike the wired window), **shifts the whole layout** there (initrd_dst, dest_end, boot_params ramdisk addr, every gather dst move by one fixed shift; staged pieces are reserved-disjoint so the copy never overlaps), and jumps the kernel at **image_pa+0x200**. Wiring: runtime base threads `kexec.c` → `set_nix_info`/`nix_info` → a 5th `jmp_to_linux` arg (**r8**) → `linux_thunk.S` `lea r14,[r8+0x200]` (was `mov r14,0x6000200`); `boot-validation.h` `atv_valid_range` takes the runtime base; `kernel_alloc_contig_in` gained an alignment arg. Only the high-initrd layout (bzImage-baikal's) relocates; low-initrd fallback unchanged. If neither `0x6000000` nor any relocated block fits, the b312 refuse+paint+stay path still applies. A relocatable bzImage computes its own base from where `startup_64` loads, so any 2 MiB-aligned dest is valid. | 15-char stamp `1.1-b313-reloc1`; SFO 02.20; payload **1,022,961 B** ≤ 1,024,241 | **HANGS at stage 4 (M_WAITOK) → fixed in b314** | **2026-12-29 field-tested.** Ran on console (stamp confirmed `1.1-b313-reloc1`, payload delivered). Result file **stage=4 rc=0 elapsed=0** — the PREP `kexec_load` (boot-payload.c stage 4) **never returned**; launcher stayed on screen, HDMI flicked to 1080p a couple of times, picture present throughout (Orbis alive). Cause: the `0x6000000` prefer-reserve (nowait) failed as expected, then the **relocation reserve was `M_WAITOK`** — when no ~dest_span contiguous block can be formed it **sleeps instead of failing**, hanging `sys_kexec`. User quit the launcher (clean, no reboot). **b314 makes that reserve `M_NOWAIT`** (fail-fast, no hang). The relocation design itself is sound; only the blocking flag was wrong. |
| b314 nowait | **ANNOUNCED BOOT EXPERIMENT** (`ATV_BOOT_EXPERIMENT=1`). **Loader fix + 5 HDD-overlay features.** LOADER (`kexec.bin`, 34,984 B): the b313 relocation reserve changes from **M_WAITOK to M_NOWAIT** — the one-flag fix for the b313 stage-4 hang (M_WAITOK slept when no ~dest_span contiguous block could be formed). It now takes a free aligned block immediately when one exists in `[0x6000000, allocation_high)` and fails fast otherwise (→ b312 refuse+paint+stay, no freeze). Prefer-`0x6000000` and all other b313 relocation mechanics unchanged. OVERLAY (post-/init, cannot touch the boot path; all late_start+oneshot at `sys.boot_completed`, kill-switched, universal, read-only unless the knob is writable, via the one `atv-log`, no watcher/heal): **atv-gpu-perf** (force amdgpu DPM `high` for MLBB frame pacing; `persist.atv.gpuperf`), **atv-cpu-online** (online all 8 Jaguar cores; `persist.atv.cpuonline`), **atv-net-tune** (TCP BBR if offered + tcp_low_latency + 8 MiB socket-buffer max for MLBB online / Discord-Telegram calls; `persist.atv.nettune`), **atv-thermal-log** (read-only one-shot CPU/GPU temp + throttle snapshot, no polling; `persist.atv.thermallog`), **atv-block-ota** (reversible `ota_disable_automatic_update=1` so a system OTA can't overwrite the ported /system; not a pm-disable; `persist.atv.blockota`). Build confirms only `kexec.bin` changed; the 5 features are in the HDD overlay (`ndk-translation.tar.gz`), not the payload. | 15-char stamp `1.1-b314-nowait`; SFO 02.21; payload **1,023,473 B** ≤ 1,024,241 | **No hang (fixed); code 12 — M_NOWAIT can't compact → b315** | **2026-12-29 field-tested.** Hang GONE: result **stage=5 rc=12 elapsed=84 ms** (fast refuse, launcher returned, no freeze). But code 12 = relocation found no free block, `old_method=2` (not even a 9.6 MiB single block free). **Root cause quantified:** bzImage-baikal needs **~50 MiB contiguous, 16 MiB-aligned** (`init_size` 38.5 MiB + 10 MiB initrd; `kernel_alignment`=0x1000000). A dirty console never has that lying free, and **M_NOWAIT cannot compact** to assemble it, so it always refuses on a dirty open. The 5 overlay features were not reached (pre-/init refuse). → **b315: M_WAITOK compaction fallback** (assemble the run by reclaim, like the stock loader; bounded ~30 s). |
| b315 reclam | **ANNOUNCED BOOT EXPERIMENT** (`ATV_BOOT_EXPERIMENT=1`). **Loader `kexec.bin` only (35,016 B); eboot/kernel/frozen initramfs/bootargs/linux.elf/HDD overlay all b314 byte-for-byte** (build confirms only `kexec.bin` changed). **The real fix for b314's code 12.** The b313 relocation reserve now runs in two stages instead of one flag: **(1) M_NOWAIT instant** — `kernel_alloc_contig_in(dest_span, 0x6000000, allocation_high, tries=1, nowait=1, align)` takes a free aligned block immediately if one is lying around (clean boot → byte-identical to b314, zero regression); **(2) M_WAITOK compaction fallback** — if none is free, `kernel_alloc_contig_in(..., tries=2, nowait=0, align)` asks the Orbis allocator to **reclaim and relocate movable pages to *assemble*** the ~50 MiB/16 MiB-aligned run (how the stock ps4-linux loader boots a dirty console — the full `[0x6000000, allocation_high)` range is mostly movable page cache, unlike the WIRED fixed `0x6000000` window that defeated b311). **Bounded, cannot hang like b313:** this Orbis M_WAITOK contig stalls ~15 s per try then *returns NULL* (b311 evidence), so tries=2 ≈ 30 s worst case, then it either has the block or refuses fast (→ b312 paint-and-stay). Prefer-`0x6000000` reserve stays M_NOWAIT; all other b313 relocation mechanics (whole-layout shift, `image_pa+0x200` jump, r8 thunk) unchanged. | 15-char stamp `1.1-b315-reclam`; SFO 02.22; payload **1,024,241 B** ≤ 1,024,241 (at ceiling) | **Stage-4 stall → code 60 (ETIMEDOUT) → fixed in b316** | **2026-12-29 field-tested.** Dirty open: **stuck at stage 4** exactly like b313 (result `stage=4 rc=0`, report all-zero, Orbis still alive on FTP — one blocked thread), then surfaced **"code 60"**. On Orbis (FreeBSD-based) **errno 60 = ETIMEDOUT**: the 50 MiB M_WAITOK contig alloc blocked on reclaim that never completed until a kernel watchdog killed it. **This disproves the "M_WAITOK is bounded ~15 s" assumption** (that was a tiny wired-window alloc; it does NOT hold at 50 MiB — WAITOK blocks indefinitely). Also confirmed from the bzImage header that the destination was being aligned to **16 MiB** (`kernel_alignment`) when the kernel's real `min_alignment` is **2 MiB** (relocatable=1) — 8× stricter than needed, which is why b314's M_NOWAIT found nothing. → **b316: align to 2 MiB + drop M_WAITOK entirely** (M_NOWAIT only, fast-refuse, never blocks). |
| b316 align2 | **ANNOUNCED BOOT EXPERIMENT** (`ATV_BOOT_EXPERIMENT=1`). **Loader `kexec.bin` only (34,984 B, 32 B smaller than b315); eboot/kernel/frozen initramfs/bootargs/linux.elf/HDD overlay all b315 byte-for-byte.** THE fix for the b313/b315 stage-4 stall + its field **code 60 (ETIMEDOUT)**, and for b314's refuse-too-often rc 12. **Two root causes, both removed.** (1) **OVER-ALIGNMENT:** the relocated gather destination was aligned to **16 MiB** (`header.kernel_alignment`); but the bzImage is `relocatable_kernel=1` with **`min_alignment=2^21` (2 MiB)** (read from the actual header: proto 2.13, pref `0x1000000`, kernel_alignment `0x1000000`, init_size 38.5 MiB = 40,333,312 B), so it legally runs at **any 2 MiB boundary**. 16 MiB was merely the *preferred* value and made a free ~50 MiB run **8× rarer** to land (same contiguity, 1/8 the legal start positions) — the real reason b314's M_NOWAIT found nothing. b316 aligns to `min_alignment` = 2 MiB; the layout shift stays a 2 MiB multiple so the shifted initrd stays 2 MiB-aligned. (2) **BLOCKING:** b315's M_WAITOK compaction fallback was removed **entirely**. On this Orbis a 50 MiB M_WAITOK contig does **not** give up quickly (the "bounded ~15 s" note came from a tiny wired alloc and is false at 50 MiB) — it blocks on reclaim until a kernel watchdog returns **ETIMEDOUT (code 60)** or sits at stage 4 (b313). b316 is **M_NOWAIT only** (`kernel_alloc_contig_in(..., tries=3, nowait=1, align=2 MiB)`); if no 2 MiB-aligned 50 MiB block is **instantly** free it takes the b312 refuse+paint+stay path — **control always returns at once, the screen never stalls, no timeout can fire.** A console so fragmented that no 50 MiB run exists anywhere still needs a cold power-off; the loader never blocks trying to force it. Prefer-`0x6000000` (M_NOWAIT) and all other relocation mechanics unchanged. | 15-char stamp `1.1-b316-align2`; SFO 02.23; payload **1,023,601 B** ≤ 1,024,241 (640 B under) | **✅ BOOTED Android — first try (2026-12-29)** | **2026-12-29 field-tested — THE dirty/relocation boot is solved.** User confirmed on the TV: **b316 booted Android on the first attempt.** The boot was from a cold power-off (user force-off after my warm-reboot payload froze the console; see note below) + a fresh exploit/host start, then open Android TV — exactly the clean-cold state the relocation loader needs, and b316's 2 MiB-aligned M_NOWAIT found the ~50 MiB run and gathered the kernel. No stage-4 stall, no code 60, no code 12. **This is the first confirmed Android boot through the relocation loader** (b313 hung, b314 rc 12, b315 hung/code 60 — all now explained and fixed). The two fixes that did it: destination aligned to the kernel's real `min_alignment` (2 MiB, not the over-strict 16 MiB `kernel_alignment`) and M_WAITOK removed so the loader never blocks. (adb-over-network not reachable at the moment of the post-boot check — Android still bringing up eth / adb-tcpip; on-screen boot is the evidence.) **Warm-reboot caveat:** the `warm-reboot-payload.c` (sceKernelReboot) injection I used after upload **froze the console** — see [[reboot-payload-powercycle-safe-mode]]; use a manual hard power-off (hold power ~15 s) for the clean cold state, not that payload. |
| b317 harden | **HARDENING build — NO boot-file change.** Boot files (kexec.bin, bzImage-baikal, frozen initramfs, bootargs, linux.elf, HDD overlay) **byte-identical to b316** (the first build to boot Android through the relocation loader). Postmortem audit of the b313–b316 gather-destination relocation found it **sound** (no bug — consistent with b316 booting): `shift = kernel_dest − ATV_KERNEL_DEST` is always ≥ 0 (alloc low bound IS `ATV_KERNEL_DEST`), `dest_end`/`initrd_dst` shift together, `1ULL << min_alignment` is UB-guarded (`&& < 64`) with a 2 MiB floor, M_WAITOK is gone (no hang), and `linux_thunk.S` jumps at the runtime `image_pa` (r8)+0x200 (no hardcoded `0x6000200`). Added **`tests/unit/test_kexec_relocation.py` (9 tests)** locking in the invariants: M_NOWAIT-only gather-dest reserve (no M_WAITOK return → no b313/b315 stall/code 60), `min_alignment` not `kernel_alignment` (no b314 over-align rc 12), whole-layout non-negative shift, refuse-fast on no block, runtime `image_pa` jump, and a no-raw-BT/MAC-address guard on `graph-discoveries.json`. Suite 203 → **212 green**. | 15-char stamp `1.1-b317-harden`; SFO 02.24; boot payload identical to b316 | **Boots identically to b316 (safe by construction)** | **2026-12-29 built.** Only `eboot.bin` differs from b316 (by the stamp); every boot file byte-identical, so boot behaviour is exactly b316 (which booted first try). No new boot risk. Shipped so the console carries the audited + test-covered build. |
| b318 decouple | **ANNOUNCED BOOT EXPERIMENT** (`ATV_BOOT_EXPERIMENT=1`). **Loader `kexec.bin` only (35,016 B); overlay/kernel/frozen initramfs/bootargs/linux.elf all b317 byte-for-byte.** The buildable code-12 fix: when b316's single-block relocation finds no free ~50 MiB run, **DECOUPLE** — reserve the kernel (relocatable, 38.5 MiB) and the initrd (<2 GB, ~10 MiB) as **two separate 2 MiB-aligned M_NOWAIT blocks**; two smaller runs are far likelier both free than one 50 MiB run (the real code-12 driver on a fragmented Orbis, and how the stock linux loader boots with its tiny initrd). Staging already builds per-piece dst (kernel→`kernel_dest`, initrd→`initrd_dst`); `image_pa`=kernel block, `boot_params` ramdisk=initrd block; validation checks BOTH. **Pure fallback** — a clean boot where the single block is found runs the exact b316/b317 path (zero regression). M_NOWAIT only (never the banned code-60 M_WAITOK stall). Dormant `vm_page_reclaim_contig` reclaim stays compiled out (`ATV_ENABLE_RECLAIM 0`). **Size:** the payload embeds **all 20 firmware blobs**, so +544 B/fw = +10,240 B > ceiling; reclaimed by shortening ~18 UART-only `kern.printf` debug strings (b310 technique, no boot-behaviour change) → payload lands at **exactly 1,024,241 B** (== ceiling = b281 proven size). `test_kexec_relocation.py` updated for the shortened refuse string. | 15-char stamp `1.1-b318-decoup`; SFO 02.24; payload **1,024,241 B** ≤ 1,024,241; 212 unit tests green; pkg_validate passed | **UNTESTED (awaiting live fire)** | **2026-12-29 built + uploaded** (`Android-TV-b318-decoup.pkg`, 3,122,659,328 B, sha256 `70470f3c…`, FTP `/data/pkg/`). Install → hard power-off → cold boot → open Android. b317/known-good stays as fallback. Commit `c061fbc`. |
| b276 no-kmsg-grep | (b273 kernel) / initrd repack | b275 + `dmesg \| grep` instead of `grep /dev/kmsg`; SFO **01.86** | **Yes — Android init launched** | **2026-12-21 10:36 + 10:59 runs, pulled 2026-12-22 over SSH** (`tmp/ps4-b276-logs/`): `phase=android-init`, HDD unlocked (IV offset 111669149696), fresh 32 GiB data.img, system+userdata mounted, Mesa Pro raster patch OK, GPU 0x9924, "Launching Android init" at 42.5 s → `android.log`: **`Error: Unknown device type.`** = `ip link add dummy0 type dummy` in `android-child.sh` (`set -eu`) → no `android-init.pid` → SETUP FAILED status 1 at 48 s. K1-0 config: `# CONFIG_DUMMY/MACVLAN is not set`; also **NF_CONNTRACK/NF_NAT absent** (IP_NF_NAT/MASQUERADE silently dropped by olddefconfig). `psx_mts_net.ko` (6.15) invalid on 5.4 — harmless, `ps4_gbe` builtin already bound eth0 |
| b277 k1-net-kconfig | `0xffffffff` (5.4 self-CRC) / initrd `0x15caf178` | K1-0 kernel + DUMMY/MACVLAN/TUN/VLAN + full netd netfilter (conntrack, NAT, xt, raw/security, xfrm, tc, cgroup pids, seccomp) + hid-sony; `dummy0`/macvlan non-fatal; SFO **01.87** | **No — dies pre-display** | **2026-12-23 pull** (`tmp/ps4-b277-logs/`): **no HDMI signal from launch** (b276 showed Linux text on the same TV). First boot verify 2/5 stale b276 files → refresh → **post-refresh verify 5/5 b277** (HDD bzImage-baikal == local build); kexec stage 9, state=2, `layout_ok=1`, initrd `0x8800000`; `bootstrap.log` stays `orbis-pre-jump-cleared`; setup/android/kernel logs are the **b276** files (unchanged) → b277 never reached `/init` logging. **Ruled out:** decompress overlap (init_size 38.4 MiB → ends `0x8670000` < initrd `0x8800000`); cmdline (byte-identical to b276). **Open:** (a) b277 kernel itself — kconfig also drifted beyond the intended net set (`MEDIA_SUPPORT`/`MEDIA_CEC_SUPPORT=y`, `CEC_CORE`/`PS4_CEC=m`, **`MII` dropped**); (b) GPU state after the b276 run that ended with the screen flashing. No kernel log exists to tell them apart. **Split 2026-12-23:** right after b277 the user booted Arch (`5.4.247-neocine-1.1-mts-cec`) → boot animation, all normal → **GPU fine → b277 kernel is the cause** (kconfig drift: USB-net group + `MII` lost, `MEDIA_SUPPORT`/CEC gained). Built PKG sha256 `8506537f…600c`, FTP `/data/pkg/Android-TV-b277-k1-net.pkg` |
| b278 k1-net-pinned | (pinned rebuild) / b277 initrd | Kernel from the exact b273 config + net set only (gate: 0 base changes); runtime = b277; SFO **01.88** | **Android ran; no display (dirty GPU)** | **2026-12-23 SSH pull** (`tmp/ps4-b278-logs/`): **first run where Android userspace runs on the Baikal Pro.** `android.log`: "Starting Android init in its own PID, mount, IPC, UTS and network namespaces"; init ran `class_start hal/main`, netd, zygote, bpfloader; `setup.log` loops to 206 s. **No HDMI because `dmesg` 13.248 s: `ring sdma0 test failed (-110)` → `hw_init of IP block <cik_sdma> failed -110` → amdgpu Fatal error** (dirty-GPU signature; the run came after Arch). Without amdgpu: no fb, no Linux text, and **surfaceflinger aborts (SIGABRT) 30×**, dragging zygote/audio/camera restarts. Also: `ps4_gbe eth0` link up (carrier=1); binder `ioctl 40046210 -22` = oneway-spam ioctl absent on 5.4 (harmless). Earlier "pre-display, kconfig not the cause" reading of this run was wrong: the kernel works |
| b279 b273-kernel-ab | exact b273 bzImage / b277 initrd | A/B kernel vs packaging | **Cancelled** | b278 logs answered it (b278 kernel boots Linux + Android; the black screen was sdma0 -110). Upload stopped, partial file removed |
| b279 crash-loop-guard | b278 kernel / initrd repack | b278 + **crash-loop breaker** in `androidtv-ps4-start`: a watched service (surfaceflinger, hwcomposer, service managers, zygote, audioserver, cameraserver, netd) that really crashes (signal ≠ 9 or exit ≠ 0) **4× in 60 s** → crash evidence (init kmsg, `logcat -b crash`, filtered main/system, newest tombstone) to `crash-loop.log`, then `ctl.stop` it + its onrestart chain (surfaceflinger → bootanim, zygote, zygote_secondary). Replayed on the b278 log: trips at 78 s, stops only surfaceflinger + chain (b278 cycled 30×). SFO **01.89** | **No picture (dirty GPU, presumed)** | **2026-12-23** built; SSH → `/data/pkg/Android-TV-b279-crash-loop-guard.pkg`, hash verified — **2026-12-23 FTP pull** (`tmp/ps4-b279-logs/`): run after a menu **full power-off** (no Arch). Never any picture; boot refresh + verify 5/5 b279, kexec stage 9; `bootstrap.log` stays `orbis-pre-jump-cleared`, all Linux-written files are still b278's → died before `/init` logging, like b277. Same kernel/stack ran Android on b278, so the GPU state is the suspect: menu full power-off did **not** clear it |
| b280 stock-gpu-reset | b278 kernel / b279 initrd | b279 + loader **`ATV_MINIMAL_STOCK_BAIKAL 1`** = linux-1024mb cleanup (IOMMU off + VRAM + GPU softreset), which boots Arch cleanly even right after dirty ATV runs. Quiesce-matrix "IOMMU+GPU = No" was only ever tested on 6.15 (never reaches /init on any loader) → new evidence. b238 hang was softreset **without** IOMMU. SFO **01.90** | **Yes — Android boot animation on HDMI (first ever)** | **2026-12-23** building. First build hit `kexec: cache hit` → old G2 loader; cache bug fixed (switches in key), rebuilt. ⚠ b270 likely never shipped its stock-parity loader for the same reason |

**Yes — track everything here** (`docs/BAIKAL-BOOT-EXPERIMENT-LOG.md`). Also [KERNEL-BOOT-FAILURE-MODES.md](KERNEL-BOOT-FAILURE-MODES.md) for failure classes.

Update this row when a new `ATV_BUILD_ID` ships (`releases/release-1.0/source/build-id.h`).

### b318 investigation — DECOUPLE shipped (the buildable fix); active reclaim DORMANT

**SHIPPED 2026-12-29 (b318-decoup):** of the two levers below, lever 1's **decouple** was built and uploaded (see the b318 row above). The kernel and initrd now get **two separate 2 MiB-aligned M_NOWAIT blocks** when the single coupled ~50 MiB run is not free — far likelier both free on a fragmented Orbis, and it needs no new kernel symbol. The active `vm_page_reclaim_contig` reclaim (below) stays DORMANT/compiled out. **Two hard-won build facts:** (a) the payload embeds **ALL 20 firmware loader blobs**, so loader *code* growth counts **×20** (the decouple's +544 B/fw breached the ceiling by 10,240 B; reclaimed via UART-string trims, b310-style, landing at exactly 1,024,241 B). (b) A **loader-only** change on macOS builds via `ATV_BOOT_PROFILE=android-pro-54 … bash scripts/android-tv-build-live.sh release` (release stage only) — NOT `atv-build-k1.sh` (rebuilds the kernel) and NOT bare `docker-release.sh` (fails the android-pro profile gate; the shipping kernel is neocine 5.4).

**Field 2026-12-29:** code 12 (`no free block`) now fires **even after a hard power-off + cold boot**, not only after heavy Orbis activity — GoldHEN + its BinLoader host + the Android TV app pin enough low RAM that no ~50 MiB 2 MiB-aligned run is free at launch, so b316's refuse-fast-or-relocate alone will never reach 100% on its own. The user's requirement stands: boot first-try every time, absorbing a fragmented Orbis.

**What was written (loader source only, no stamp bump, not built — the loader cross-toolchain is not installed in this environment; Apple `gcc` emits mach-o, and the shipped `kexec.bin` is a prebuilt blob):** a **bounded** active reclaim in the relocation-failed branch. `vm_page_reclaim_contig` migrates/frees pages to *form* a 2 MiB-aligned ~50 MiB run and **returns** (up to 4 tries), then retries the **M_NOWAIT** reservation. M_NOWAIT only, never M_WAITOK — the worst case stays the instant code-12 refuse and **can never regress to the code-60 M_WAITOK stall**. Files: `kernel.h` (fn ptr), `kernel.c` (`RESOLVE_NOERR`), `contiguous-allocation.h` (`kernel_reclaim_contig`), `kexec.c` (reclaim-then-retry loop).

**Why it is DORMANT (the blocker):** this loader resolves kernel symbols by **static per-firmware offset** (`-DNO_SYMTAB`), so `vm_page_reclaim_contig` needs `kern_off_vm_page_reclaim_contig` in `magic.h` — **not known for any Orbis firmware**, and the symbol is a **FreeBSD 10+** addition while Orbis is **FreeBSD 9**-based, so it **may not exist at all** (needs an Orbis 11.00 kernel dump to confirm/derive; none in-repo). It is defaulted to offset `0` → `RESOLVE_NOERR` leaves the pointer NULL → the loader logs `ATV reclaim N/4: unavailable` and behaves **exactly as b317** (zero regression). A single real per-firmware offset (or confirming the symbol and flipping on the `kernel_resolve` by-name path) activates it.

**Two levers that need NO new symbol and look more promising:**
1. **Widen the relocation search range — but mind the initrd ceiling.** The destination search is capped at `allocation_high`, which is bounded by `initrd_addr_max = 0x7effffff` (~2 GB): the kernel is `relocatable_kernel=1` (its image can go to any 2 MiB boundary, even high), **but the initrd must stay under 2 GB** (the gather couples kernel+initrd into one region relocated together). So a naïve raise of `allocation_high` would place the initrd above the kernel's stated max → boot fails. To use high RAM, the kernel destination must be **decoupled** from the initrd (initrd stays < 2 GB; kernel image relocates high), or the initrd placed via the 64-bit `ext_ramdisk_image` path (`linux_boot.c` already writes those fields) only if the kernel honours it. More work than one line, but needs no new kernel symbol.
2. **Complete the stock-parity cleanup.** `ATV_MINIMAL_STOCK_BAIKAL=1` + `ATV_MINIMAL_GPU_VRAM=1` are **already shipped and booting** (b316/b317 `.source_stamp`), and that path (IOMMU off + VRAM) produced **Android boot animation on HDMI** on the **5.4** kernel at b280; the quiesce-matrix "No" verdicts were **6.15**-only. The only stock-loader elements still **off** are `ATV_STOCK_BAIKAL_MSI` (MSI-off on Baikal funcs 0–7) and `ATV_WLANBT_RESET` — one-flag experiments in `source/build-id.h` that complete the match to how ps4-linux-pro reaches 100% ([[linux-pro-boots-with-stock-loader]]). Caveat: these are device-state, not memory, so they are unlikely to fix code 12 on their own (see note above on the ~50 MiB contiguity being the real driver).

**VERIFIED REPRODUCIBLE LOADER BUILD (2026-12-29) — unblocks all loader work.** The loader is built by `releases/release-1.0/build-kexec.py` in **Docker `ubuntu:24.04` + gcc-13.3 (amd64)**. The exact `EXTRA_CFLAGS` are the key (a plain `make FW_DEFINE=PS4_11_00` does NOT reproduce — it comes out 192–672 B larger across gcc 9–14): `-fcf-protection=none -mno-sse -mno-sse2 -mno-mmx -msoft-float -Wa,--noexecstack -Wl,--no-warn-rwx-segments` **plus** the `-DATV_*` toggles read from `source/build-id.h`. With those, a build of the b317 source reproduces the shipped `kexec.bin` **`af1e7941c0d3` / 34984 B byte-for-byte** (confirmed in a container). So: edit `source/build-id.h` flags and/or the loader source, run `build-kexec.py` (it byte-checks the CONFIRMED firmware), drop the blob into `build/android-tv-package/kexec/PS4_11_00/`, then `atv-build-k1.sh ATV_BOOT_EXPERIMENT=1`. **`-mno-sse` matters** — the PS4 kexec path runs with no SSE/MMX/float, and omitting these flags changes codegen and size.

**Stock Baikal cleanup is ALREADY on in the booting loader.** The b316/b317 `.source_stamp` records `ATV_MINIMAL_STOCK_BAIKAL=1` and `ATV_MINIMAL_GPU_VRAM=1` (with `ATV_MINIMAL_GPU_SOFTRESET=0`, `ATV_STOCK_BAIKAL_MSI=0`, `ATV_WLANBT_RESET=0`). So the IOMMU-off + VRAM part of "do what linux does" is already shipped and booted. The only stock-parity elements still **off** are `ATV_STOCK_BAIKAL_MSI` (MSI-off on Baikal funcs 0–7) and `ATV_WLANBT_RESET` (Marvell WLAN/BT reset) — both toggles in `source/build-id.h`, both one-flag boot experiments. NOTE this does **not** by itself fix code 12: MSI/wlanbt are device state, not memory; the stock linux loader also boots a far smaller payload (~3 MB Arch initrd) so it needs a much smaller contiguous run than Android's ~50 MiB — the ~50 MiB requirement on a fragmented Orbis is the real code-12 driver.

**Build-system reality (how to actually ship a loader change):** `kexec.bin` is a **prebuilt blob** committed under `build/android-tv-package/kexec/PS4_11_00/` (and the known-good copy). `scripts/atv-build-k1.sh` does **not** compile it — it only tripwire-checks the file (the "boot files unchanged" guard, needs `ATV_BOOT_EXPERIMENT=1` to proceed when it changes). The loader is compiled **separately** by the `ps4-kexec-common` Makefile (`make FW_DEFINE=PS4_11_00`), which needs a **Linux `gcc` + binutils** (plain x86_64 freestanding ELF target, `-march=btver2 -mcmodel=small -nostdlib`, GNU `ld` script `kexec.ld`, `objcopy`) — **not** a special cross-gcc. On macOS the system `gcc` is Apple clang (mach-o) and cannot build it, so the loader must be built in **Docker** (e.g. `gcc:13`). Procedure: build the loader in a Linux container, drop the new `kexec.bin` into `build/android-tv-package/kexec/PS4_11_00/`, then run `atv-build-k1.sh` with `ATV_BOOT_EXPERIMENT=1`. **Validate the toolchain first** by reproducing the shipped `kexec.bin` byte-for-byte from the same source — a different gcc version can emit a functionally-equivalent but byte-different (and on this delicate boot path, UNTESTED) binary, so a non-matching build must be treated as risky until console-tested.

---

## Launcher / Orbis features tried (not kernel)

| Feature | Purpose | Result |
|---------|---------|--------|
| Kexec layout + CRC in `launcher.log` | Prove handoff bytes | **Works** — use for every boot |
| `kexec-prep.log` / `kexec-e820.log` | Pre-jump diag without UART | **Works** |
| `package-build-id` + force boot refresh | Stop stale `bzImage-baikal` on HDD | **Works** (b159+) |
| Boot profile ladder 0…5 | VRAM/cmdline variants | **On hold** — same early-kernel death on profile 0 |
| Display held through stage 7 | UX / countdown | **Works**; black HDMI after release is expected |
| Profile 1 without UART in embed | Neocine experiment | Poor for serial; use profile **0** for UART |

---

## Kernel inject / patch track (6.15 crashniels)

| Inject / patch | Intent |
|----------------|--------|
| Early boot `ATV early boot:` markers | `start_kernel`, `setup_arch`, `reserve_initrd`, `ps4 platform`, `bpcie_probe` |
| Southbridge v60 MSI + ICC poll (0002l) | Baikal ICC path (neocine parity on 6.15) |
| ps4_bridge v60 (0002e) | Display path after Linux runs |
| `ps4_android_*` initrd @ ~0x86 MB | Avoid initrd drop / **Copy RAMDISK failed** |
| PS4 mtrr_trim skip (b161) | Don't fight kexec-programmed MTRRs |
| Safe `init_mem_mapping` cap (b162) | Avoid mapping above low RAM on first pass |
| ramoops `0x7efe8000` + `CONFIG_PSTORE` | Prior boot printk → `pstore-last-boot.txt` (needs kernel to run ramoops once) |
| Compressed stub `ATV extract_kernel` strings | Pin pre-`start_kernel` (visible on **UART** only) |
| b166 decompress harden (`misc.c` + head64 TDX skip) | Kexec path skips hypervisor/EFI mem paths — **ruled out as sole fix** |
| b167 kaslr off in decompress (`misc.c`) | Clear KASLR bits in header on `type_of_loader==0xd0` — **ruled out** (console b167) |
| b168 high-initrd loader (`kexec.c`) | Neocine-style initrd PA after kernel workspace — **ruled out as sole fix** (console b168) |
| b169 skip `choose_random_location` + assets `panic=0` | **ruled out** (console b169); cmdline fragment still carries **`panic=30`** via `CONFIG_CMDLINE` |
| b170 decompress min (`misc.c`) | Skip VGA / sanitize / RSDP / relocs on kexec — **shipped, console pending** |

---

## Decompress-stub chain (ordered — console-tested unless noted)

Single-axis experiments on **`arch/x86/boot/compressed/misc.c`** / handoff (`type_of_loader == 0xd0`). Staging: **low** through b167, **high** from b168+.

| Step | Build | Inject / loader | Initrd staging | Console |
|------|-------|-----------------|----------------|---------|
| A | b166 | Skip TDX/SEV/unaccepted mem; head64 skip `tdx_early_init` | low | **No** Linux logs |
| B | b167 | Clear KASLR loadflags / xloadflags in stub | low | **No** |
| C | b168 | *(kernel same as B)*; loader prefers **high** initrd | high `0x8600000` | **No** |
| D | b169 | Skip `choose_random_location()` on kexec | high | **No** |
| E | b170 | Skip VGA, `sanitize_boot_params`, `get_rsdp_addr`, `handle_relocations` | high | **No** |
| F | b171–b173 | Skip `console_init` on kexec (MMIO hypothesis) | high | **No** — same death on **b173** |
| G | b175 | Restore `console_init`; skip `parse_mem_encrypt`; loader **full pre-hdr memset** (e820 bug) | high | **No** — console 043155 |
| H | b176 | Loader **keep e820** (drop pre-hdr memset) | high | **No** — console 050212 |
| I | b177 | compressed **`head_64.S`** skip **`verify_cpu`** when `type_of_loader==0xd0` | high | **No** — deep pull 2026-11-29 |
| J | b178 | **head64** skip **`load_ucode_bsp`** + **probe initramfs** (~7 MB) | high | **No** — pre-`/init` |
| K | b179 | **misc.c** skip decompress **validate** on kexec (`0xd0`) | high | **No** |
| L | b180 | **head64.c** skip **SME/KASAN/sanitize** on kexec entry | high | **No** |
| M | b181 | Trampoline teardown + restore decompress console | high | **No** — partial inject |
| N | b182 | Trampoline skip + skip IDT/copy_bootdata/TLB on kexec entry | high | **No** |
| O | b183 | Restore required head64 init + skip `cr4_init_shadow` on kexec | high | **No** |
| P | b184 | **Restore `clear_bss`** on kexec (BSS must be zeroed) | high | **No** |
| Q | b185 | **Restore CR4+TLB**; skip **platform quirks** on kexec | high | **Untested** on console |
| R | b186 | Decompress **no console** on kexec; restore quirks; guard head64 printk | high | **No** |
| S | b187 | Skip **early_printk** + restore **clear_page**; drop earlycon from bootargs | high | **No** — incomplete (builtin CMDLINE) |
| T | b188 | Strip **earlycon/earlyprintk** from **`CONFIG_CMDLINE`** fragment (x86 append) | high | **Shipped** |

Do **not** re-run A–D without a **new** anchor (e.g. UART shows a later failure class).

---

## Build / repo hygiene (no console boot hypothesis)

Tracked so we do not confuse **compile/release noise** with **Baikal boot** experiments.

| Order | Date | Change | Boot impact |
|-------|------|--------|-------------|
| 1 | 2026-11-29 | Kexec CONFIRMED pin → `60e9cac4…` (gcc 13 Docker); remove release **WARNING** spam | **None** — same loader logic as built tree |
| 2 | 2026-11-29 | `boot-payload.c` `-Wextra` cleanup (hex helpers, unused `t`) | **None** |
| 3 | 2026-11-29 | `kernel/config`: `CMDLINE_BOOL`, `DRM_AMDGPU=m`, `PSTORE=y` vs fragments | **None** — quieter `olddefconfig` |
| 4 | 2026-11-29 | Kernel patch **`0002i`** (irqdomain `msi_msg`, `bpcie_init_usb` MMIO type) + **`0002f`/`0002h`** in build script | **None** — compiler warnings only |

---

## Attempt order (recent — do not repeat without new evidence)

| Order | Build | Hypothesis | Outcome |
|-------|-------|------------|---------|
| 1 | b164 | Low initrd staging @ 0x18MB | Kexec OK, no Linux logs |
| 2 | b165 | `init_mem` no-shrink + subarch relax markers + `nokaslr` | Kexec OK, no Linux logs |
| 3 | b166 | Decompress: skip TDX/SEV/unaccepted mem; head64 skip `tdx_early_init` | **Console tested** — kexec OK, no Linux logs |
| 4 | b167 (draft) | Skip SME in head64 | **Abandoned** — symbols not in tree |
| 5 | b167 | Decompress: force KASLR off in boot_params header on kexec | **Console tested** — no Linux logs |
| 6 | b168 | Kexec: high initrd first (was low-first b164–b167) | **Console tested** — high staging OK, no Linux logs |
| 7 | b169 | Decompress: skip `choose_random_location` on kexec (`panic=0`) | **Console tested** — no Linux logs |
| 8 | b170 | Decompress: skip VGA/sanitize/rsdp/relocs on kexec | **Console No** — ruled out |
| 9 | b171 | Skip decompress `console_init` on kexec (MMIO hang hypothesis) | **Ruled out** — b173 still no `bootstrap.log` |
| 9b | b172–b173 | `0002m` + payload fail-reboot | **Shipped** — handoff OK, early kernel hang |
| 10 | b175 | b171 partial undo + loader pre-hdr memset | **No** — wiped e820 at jump |
| 11 | b176 | Preserve e820 in `bp_lo`; screen_info scrub only | **No** — deep pull |
| 12 | b177 | `head_64.S` skip `verify_cpu` on kexec | **No** — ruled out |
| 13 | b178 | Probe initramfs + skip `load_ucode_bsp` | **No** — tiny cpio still no `bootstrap.log` |
| 14 | b179 | Skip `extract_kernel` validate on kexec | **No** |
| 15 | b180 | head64 SME/KASAN/sanitize skip on kexec | **No** |
| 16 | b181 | Skip trampoline teardown + restore decompress console on kexec | **No** — only `reset_early_page_tables` guarded |
| 17 | b182 | Fix b181 + skip TLB/IDT/copy_bootdata/top_pgt stitch on kexec | **No** — deep pull ~09:03 |
| 18 | b183 | Restore copy_bootdata/IDT/top_pgt; skip `cr4_init_shadow` on kexec | **No** |
| 19 | b184 | Restore `clear_bss()` on kexec trampoline skip path | **No** |
| 20 | b185 | Restore cr4/TLB; skip `x86_early_init_platform_quirks` on kexec | **Untested** |
| 21 | b186 | No decompress console on kexec; restore quirks; guard head64 printk | **No** — white LED |
| 22 | b187 | Skip early_printk; restore clear_page; drop earlycon bootargs | **No** — ruled out 2026-12-02 |
| 23 | b188 | Strip earlycon from **builtin** `CONFIG_CMDLINE` (postmortem of b187) | **No** — ruled out 2026-12-03 |
| 24 | b189 | Kexec Baikal UART no-op + GPU reset udelay + HPET + HDMI@60D | **No** — ruled out 2026-12-03 |
| 25 | b190 | Revert Baikal HPET poke only (uart no-op kept) | **No** — ruled out 2026-12-03 |
| 26 | b191 | Skip platform quirks on kexec + eeply GPU softreset | **No** — ruled out 2026-12-03 |
| 27 | b192 | `acpi=off` + early-boot scratch markers + soft autoreboot | **No** — ruled out 2026-12-03 (scratch≠ATV*) |
| 28 | b193 | Skip Baikal GPU/VRAM MMIO in quiesce; ATV0 scratch | **No** — ruled out 2026-12-03 |
| 29 | b194 | Skip Baikal MSI+GPU; earlier ATV0 + ATV4 prejump stamps | **No** — ruled out 2026-12-04 |
| 30 | b195 | Skip Baikal IOMMU MMIO (`0xfc000018`) + MSI/GPU | **No** — ruled out 2026-12-06 |
| 31 | b196 | Matrix cell 5 IOMMU\|GPU | **No** — 2026-12-06 ~23:44 |
| 32 | b197 | Matrix cell 4 + HDMI bootargs | **No** — 2026-12-06 ~23:58 |
| 33 | b198 | Probe initramfs (no Android) + soft-reboot for scratch/HDD logs | **No** — 2026-12-07 ~00:14 pre-`/init` |
| 34 | b199 | Matrix cell 6 MSI\|GPU + keep probe | **No** — 2026-12-07 ~01:04 pre-`/init` |
| 35 | b200 | Matrix cell 2 MSI only + probe | **No** — 2026-12-07 ~01:19 — **matrix CLOSED** |
| 36 | b201 | Minimal kexec injects (drop b166–b191 skip tower) + probe | **No** — 2026-12-07 ~01:36 pre-`/init` |
| 37 | b202 | Dense ATV5/ATV6 decompress scratch + minimal + probe | FTP only — superseded by b203 before console install |
| 38 | b203 | Bootlog-strip Orbis + dense scratch + probe | **No** — 2026-12-07 ~02:07 pre-`/init`; scratch garbage |
| 39 | b204 | Dual-mirror scratch (NVS + soft-RAM) — UART ladder proxy | **No** — soft power wiped both mirrors |
| 40 | b219 | Skip `parse_mem_encrypt` alone on stock minimal decompress | **No** — 2026-12-07 ~18:18 |
| 41 | b220 | True stock decompress (no b205/b206/b208/b219 skips) | **No** — 2026-12-07 ~20:00 |
| 42 | b221 | Skip platform quirks alone on stock head64 (H1) | **No** — 2026-12-07 ~20:27 |
| 43 | b222 | L1 pre-jump dry-run (skip lretq after ATV4) | **No** — 2026-12-07 ~20:59 |
| 44 | b223 | L2 skip loader setup_mtrr alone (jump restored) | **No** — 2026-12-07 ~21:37 |
| 45 | b224 | L2 skip Orbis-ident PDP rewrite alone | **No** — 2026-12-07 ~22:29 |
| 46 | b225 | L2 skip page0 EBDA memset alone | **No** — 2026-12-07 ~23:27 — **L2 CLOSED** |
| 47 | b226 | R2 neocine via ATV kexec | **Contaminated** — profile0 forced 4096 (2026-12-08 ~00:06) |
| 48 | b227 | Honor vram.txt first; R2 @ true 1024 | **Partial** — soft one-push; no HDMI (2026-12-08 ~00:23) |
| 49 | b228 | configure_vram + eeply softreset under MINIMAL | **No** — 15s hard hold (2026-12-08 ~00:37) |
| 50 | b229 | configure_vram only (no softreset) | **No** — 15s hard hold (2026-12-08 ~00:49) |
| 51 | b230 | no-GPU-MMIO + Pro @60D bootargs | **No** — white-only 15s hard (2026-12-08 ~01:06) |
| 52 | b231 | Soft cmdline + Baikal IOMMU-only | **No** — delayed power / white-blue (2026-12-08 ~01:19) |
| 53 | b232 | Skip ATV GPU FW prepend; no Baikal MMIO | **Partial** — white→blue@15–25s; 15s hard; no HDMI (2026-12-08 ~01:36) |
| 54 | b233 | Restore Gladius FW; skip Orbis set_gpu_freq/pstate/vddnp | **No** — 15s hard; same LED as b232 (2026-12-08 ~01:54) |
| 55 | b234 | Restore GPU freq; enable wlanbt under MINIMAL | **No** — 15s hard; same LED as b232/b233 (2026-12-08 ~02:07) |
| 56 | b235 | Restore skip-wlanbt; drop clocksource=tsc reboot=b | **No** — 15s hard; same LED (2026-12-08 ~02:23) |
| 57 | b236 | drm.edid_firmware=edid/my_edid.bin | **No** — 15s hard; same LED (2026-12-08 ~03:12) |
| 58 | b237 | R2 /init HDD bootstrap+kernel log hook | **Yes** — /init+Arch; VRAM:0M (2026-12-08 ~03:52) |
| 59 | b238 | MINIMAL + configure_vram + GPU softreset | **No** — 15s hard; stale b237 logs (2026-12-08 ~04:09) |
| 60 | b239 | configure_vram only + Orbis log clear | **Yes** — HDMI + Arch on-screen (2026-12-08 ~04:26) |
| 61 | b240 | Android 6.15 + G2 (R2 bootargs/vram leftover) | **No** — pre-/init; 15s hard; contaminated (2026-12-08 ~04:41) |
| 62 | b241 | Android 6.15 + G2 + clean bootargs/vram4096 | **Shipped** |
| 63 | b242 | android-pro boot-profile contamination gate | **Shipped** |

**Ops mistakes (not kernel):** FTP upload without Package Installer + open app once → stale `boot/`; comparing builds without `package-build-id` / boot verify CRC lines; **same `ATV_BUILD_ID` after kernel CRC change** (warn-fix rebuild kept b187 stamp).

**Agent rule:** after each new `ATV_BUILD_ID` or console FTP pull → update **ruled out**, **build table**, **attempt order**, and **latest pull** in this file (do not repeat ruled-out rows).

---

## FTP log checklist (each console test)

After install + one app open + one boot attempt + **reboot to Orbis**:

1. `launcher.log` — **build id**, **Kexec CRC** matches table above, **layout_ok=1**
2. `kexec-prep.log` — **stage=9 rc=0**, **state=2**
3. Presence: `bootstrap.log`, `progress.log`, `pstore-last-boot.txt`, `kernel-tail.log`
4. `bash scripts/android-tv-console-verify-boot.sh` — exit 0

**Latest ship:** **b280** `1.1-b280-stock-gpu-reset` — **Android boot animation on HDMI (first ever)**. **b276** reached Android init launch; **b274** = first HDMI on the Android stack. Never drop `drm.edid_firmware=edid/my_edid.bin` on the ATV loader.

**Latest pull (2026-12-09 ~05:49):** **b250** — stamp OK; stage9; bootargs `maxcpus=1` applied; still `orbis-pre-jump-cleared`; 15s hard. **K9 No**. **Next: b251 tsc=reliable.**

**Ops note (nexHEN):** FTP `:2121`, klog `:3232`, BIN loader `:9090`, PKG install API `:12800`, ELF `:9021`. Toolbox can **Restart Daemon** / **Reload ShellUI** without full reboot (helps FTP recovery).

**nexHEN PKG install = No for ATV (2026-12-09):** Toolbox install from `/data/nexHEN/pkgs/…` → BGFT `invalid content_url` → **`0x80990004`**, plus “Conflicts with installed title” / stuck queue `0x80990086`. **Use GoldHEN Package Installer** (or Debug Settings → Package Installer) on **`/data/pkg/Android-TV-baikal-kernel.pkg`** instead. Keep nexHEN for FTP/klog if wanted; do not use its pkgs UI for this title.

**Prior pull (2026-12-09 ~02:42):** **b248** — NO_HZ_IDLE; stage9 OK; CRC `0xb2da207f`; still `orbis-pre-jump-cleared`; 15s hard. **K7 No** — tick mode ruled out as sole hang.

**Prior pull (2026-12-08 ~07:58/+22:02):** **b247** — PSI-off; stage9 OK; CRC `0xe5163aee`; still `orbis-pre-jump-cleared`; 15s hard. **K6 No** — PSI ruled out as sole hang.

**Prior pull (2026-12-08 ~07:26):** **b246** — preempt=voluntary; stage9 OK; CRC `0x1d665d07`; still `orbis-pre-jump-cleared`; 15s hard. **K5 No** — preempt ruled out as sole hang.

**Prior pull (2026-12-08 ~07:11):** **b245** — nofbcon; stage9 OK; CRC `0x1d665d07`; still `orbis-pre-jump-cleared`; 15s hard. **K4 No** — tty0/fbcon ruled out as sole hang.

**Prior pull (2026-12-08 ~05:57):** **b244** — nomodeset; stage9 OK; CRC `0x1d665d07`; still `orbis-pre-jump-cleared`; 15s hard. **K3 No** — nomodeset ruled out as sole hang.

**Prior pull (2026-12-08 ~05:43):** **b243** — DRM_AMDGPU=m; stage9 OK; CRC `0x0b421d6a`; still `orbis-pre-jump-cleared`; 15s hard. **K2 No** — builtin amdgpu ruled out as sole hang.

**Prior pull (2026-12-08 ~04:53):** **b241** — clean args+vram4096; stage9 OK; still `orbis-pre-jump-cleared` (pre-/init); 15s hard. Args contamination ruled out as sole hang.

**Prior pull (2026-12-08 ~04:41):** **b240** — contaminated R2 bootargs; same pre-/init class.

**Prior pull (2026-12-08 ~04:35):** **b239** — G2/R2 **Yes**; VRAM:1024M; Arch by design.

**Prior pull (2026-12-08 ~04:09):** **b238** — G1 **No** (15s hard; stale b237 kernel logs).

**Prior pull (2026-12-08 ~03:52):** **b237** — O3 **Yes**; VRAM:0M.

**Prior pull (2026-12-08 ~03:12):** **b236** — C2 **No**.

**Prior pull (2026-12-07 ~02:07):** **b203** — no bootstrap; scratch garbage.

**Note:** feeRnt 6.15.4 blackscreen patches are **DM/login-time amdgpu** (Aeolia/Belize) — **wrong layer** for this pre-`/init` hang.

**Prior pull (2026-12-04 ~15:41):** **b194** — stamp match, verify 5/5, kexec-prep **9/state=2**, scratch **`0xd21e0a60` ≠ ATV***, **no** `bootstrap.log`. **b194 ruled out.**

**b196 hypothesis:** b189–b192 had **IOMMU+MSI+GPU**; b193–b195 peeled MMIO off one axis at a time. Never tested **neocine quiesce without Baikal `disableMSI`**. Working rtyker UART capture does IOMMU→VRAM→GPU; MSI teardown is ATV-only and may interact badly with that path.

**If b196 fails:** loader Baikal quiesce matrix is closed → early kernel after jump or UART.

**Latest pull (2026-11-29 ~09:41):** **b184** — verify 5/5, kernel **`0x98b58f3b`**, initrd **`0xf61a6988`**, no `bootstrap.log`. **b184 ruled out.**

**b185 hypothesis:** undo b182/b183 **CR4 shadow + global TLB flush** skips (needed for sane bring-up after kasan skip); skip **`x86_early_init_platform_quirks()`** on kexec (Orbis may leave MSRs that Linux quirks mishandle).

**Prior pull (2026-11-29 05:02):** **b176** — no `bootstrap.log`; e820 preserve ruled out.

**Prior pull (04:31):** b175 — e820 memset bug identified; **b176** loader fix.

**Prior pull (2026-11-29 03:19):** `tmp/ps4-android-tv-check-20261129-031907` (identical verdict).

**Prior pull (2026-11-29 02:21):** **b170** — **VERDICT: no initramfs logging** (`tmp/ps4-android-tv-check-20261129-022146`).

**Root-cause read (b170):** Orbis/kexec path **validated**; death remains in **decompressed stub** (`extract_kernel`) before initramfs — next narrow target is **VGA/console MMIO** in stub (`console_init` after garbage `screen_info`), not loader staging.

**Next console check:** **b172** → **`1.1-b172-kernel-0002m-warnings`** (b171 kexec skip + kernel **`0x06d68a98`**). Success: **`bootstrap.log`** / **`pstore-last-boot.txt`**.

---

## Not tried / deferred

| Idea | Why deferred |
|------|----------------|
| Physical UART @ `0xC890E000` 9600 8N1 | Best signal for **pre-`bootstrap`**; needs hardware — see **UART ladder** above (predict lines; need last rung) |
| Denser decompress scratch stamps (no wires) | **b203** carries b202 ATV5/ATV6 — soft power required |
| Bluetooth as serial | **Not possible** — separate Marvell SDIO; dead before Android |
| Swap to 5.4 neocine kernel | **K1** full Android stack rebuild — see § K1 (not a drop-in) |
| K1-a/b/c without documenting | Forbidden — staged only after K11 or UART evidence |
| More boot profile sweeps | Policy: no matrix until `bootstrap.log` once |
| Re-open quiesce cells / feeRnt DM patches | **Forbidden** without new evidence |

---


---

## K1 investigation (2026-12-09) — 5.4 neocine Android stack

**Verdict:** K1 is a **full Android host rebuild on feeRnt `5.4.247-neocine`**, not swapping `bzImage-baikal` into android-pro assets. R2 already proved this console boots that kernel family to **Arch/psxitarch** (b239 / G2). Lineage still needs binder, 5.4-built modules, Mesa≤25.1, and a new boot profile.

### What R2 proved (≠ Android)

| Asset | Path / fact |
|-------|-------------|
| Keep kit | `tmp/android-tv-r2-neocine-b239-keep/` — `5.4.247-neocine-1.1` |
| Initrd | ~3 MB Nazky rescue → `Arch.img` (`switch_root`); **no** `lib/modules` |
| FW in cpio | liverpool-only (Gladius register fixes are in neocine kernel; ATV often still prepends FW) |
| Quarantine | `experiments/r2-neocine/`; opt-in `ATV_ALLOW_R2_REFERENCE=1` |

### Why android-pro gates forbid a naïve swap

`boot-profile.android-pro.json` requires `kernel_must_contain` `6.15`/`androidtv-ps4`, forbids `neocine`, `initramfs_min_bytes` 8 MB, vram **4096**, bans `my_edid`. Runtime hard-paths `6.15.4-androidtv-ps4-aeolia` `.ko`s (`xt_quota2`, `amdgpu`, `psx_mts_net`, mt76). Stock neocine has **no** binder strings; feeRnt lists Android binder on **6.15 Aeolia**, not Baikal neocine. Mesa on 5.4 needs **≤25.1** / older libdrm vs current Android `libgallium` hashes. Payload CRC + PKG rebuild required for any kernel swap.

### Staged order (if/when pulled)

1. **K1-0** — Diff feeRnt/neocine config vs `releases/release-1.0/kernel/config` Android deltas (binder/quota/…).
2. **K1-a** — neocine bzImage + **minimal** Android probe init (HDD log only) under G2 + vram 4096.
3. **K1-b** — Rebuild 5.4 with binderfs; module paths; load amdgpu after bootstrap.
4. **K1-c** — `system.sfs` + Mesa≤25.1 Lineage path.

**Do not repeat:** “neocine 5.4 kernel swap without full Android rebuild” (`BAIKAL-QUIESCE-MATRIX.json` / remaining matrix).

**Upstream source:** [feeRnt/ps4-linux-12xx](https://github.com/feeRnt/ps4-linux-12xx) `v5.4.247__neocine-1.1` (CUH-7216B tested). This repo has **no** in-tree feeRnt build pipeline yet.


## ROOT-CAUSE DISCOVERY (2026-12-30) — why linux-pro boots dirty and we don't: the *reservation size*, not the quiesce

**Status: strong hypothesis, source- + header-grounded, NOT yet hardware-confirmed.** It is derived by reading the proven upstream handoff and the shipping bzImage header; the confirming test is the port in "The fix" below. Treat as the leading theory, not a settled fact, until a dirty-boot A/B passes.

### The discovery

The stock ps4-linux-loader (which boots dirty **every** time) reserves from Orbis only the **~9 MB compressed kernel image**, jumps to it, and lets the **relocatable** kernel allocate its big `init_size` decompression workspace **itself**, from e820-usable RAM, **after the kexec jump** — when Orbis is dead and all low RAM is one contiguous free region. It never asks a live, fragmented Orbis for a big contiguous block.

Our fork instead **pins** the kernel at a fixed base (`ATV_KERNEL_DEST = 0x06000000`) and reserves the full **38.46 MB `init_size`** there for **in-place** decompression — *while Orbis is still alive and fragmented*. That 38.46 MB reservation is what fails on a dirty console (code 12), which forced `ATV_LAND_WITHOUT_RESERVE` (gather into an **unreserved** fixed window), which lands on possibly-live/DMA'd pages → the **non-deterministic pre-/init freeze**.

**Fragmentation is an Orbis-live-time concept only.** After the jump, the kernel owns raw RAM per the e820 map; there is no allocator, no fragmentation — a 38.46 MB run inside the hard-coded `0x700000..~2 GB` usable region is trivially found. Upstream exploits this; our fork does the big placement at the one moment it is hardest (Orbis alive + fragmented).

### Evidence

**Upstream handoff** (`fail0verflow/ps4-kexec`, common ancestor of the v25.1 Baikal loader; ps4-linux-pro ships the prebuilt v25.1 blob, `kexec-build.json` → `ps4-linux/ps4-linux-loader@f70f43a6`, 32,292 B/fw; our fork 34,984 B):
- `sys_kexec`: `image = kernel_alloc_contig(uap->image_size)` — reserves only the **compressed** image; `initramfs = kernel_alloc_contig(initramfs_size + FW)`. No `init_size` reservation anywhere.
- `linux_boot.c` jump: `((jmp_to_linux_t)thunk_copy)(DM_TO_ID(nix_info.linux_image), …)` — runs the kernel **in place** at its reserved buffer's physical address; `shdr->ramdisk_image = DM_TO_ID(nix_info.initramfs)` leaves the initrd in its reserved buffer. **No fixed window, no scatter-gather, no `init_size` reservation.**
- CPU rendezvous (`smp_rendezvous(barrier, cpu_quiesce_gate, barrier)`) parks every AP before the jump — present in BOTH upstream and our fork, so *not* the differentiator.

**Shipping `bzImage-baikal` setup_header** (`build/android-tv-assets-repacked/bzImage-baikal`, 9,606,656 B):

| field | value | meaning |
|---|---|---|
| file / `image_size` | 9,606,656 B (**9.16 MB**) | compressed — this is all upstream reserves |
| `init_size` @0x260 | 40,333,312 B (**38.46 MB**) | decompression workspace — kernel self-allocates post-jump |
| `relocatable_kernel` @0x234 | **1** | may run at any ≥2 MB-aligned base |
| `pref_address` @0x258 | 0x1000000 (16 MB) | decompressor's preferred output |
| `min_alignment` @0x235 | 21 → **2 MB** | legal start granularity |
| `kernel_alignment` @0x230 | 16 MB | *preferred* (not required) |
| `initrd_addr_max` @0x22c | 0x7fffffff (2 GB) | initrd must stay < 2 GB |

**Our fork's divergence** (`boot-validation.h` `atv_boot_layout`): `initrd_dst = ATV_KERNEL_DEST + init_size (align 2 MB)`, `dest_end = initrd_dst + initrd_bytes` → the gather/reserve window spans the full 38.46 MB `init_size` + initrd at a fixed 0x06000000 base, for in-place decompression. `kexec.c` reserves `dest_span` (= that 38.46 MB+), which is the code-12 driver.

### Why earlier directions missed this
The investigation had been framed as "we need a 38.46 MB contiguous hole on a dirty console" and chased ways to *get* one (high-RAM load, vm_page_reclaim_contig, init_size shrink, GPU/VRAM reclaim, land-without-reserve). The real answer is that **we should not be asking Orbis for that hole at all** — the relocatable kernel makes it for itself after the jump, exactly as the stock loader relies on. Our quiesce already matches stock (rendezvous + IOMMU off + MSI off funcs 0-7 + GPU/VRAM reset); the gap is purely the **placement/reservation model**, not the device cleanup. (`wlanbt(2)` is still gated off under `ATV_MINIMAL_BOOT`; stock calls it — a separate, smaller divergence.)

### The fix (to be built + A/B tested)
Port the upstream model: reserve **only** the compressed image (~9.16 MB) + the initramfs (~13.5 MB) as their own blocks (both reservable on a dirty console, where 38.46 MB is not), hand the kernel a correct e820 (low RAM usable) and `ramdisk_image`/`ramdisk_size`, and jump letting the **relocatable** kernel decompress its `init_size` workspace into the now-free e820 RAM — **no fixed 0x06000000 window, no `init_size` reservation, no `ATV_LAND_WITHOUT_RESERVE`.** Expected to clear code-12 *and* the non-determinism together, because the only block reserved while Orbis is alive is small, and it is Orbis-reserved (DMA-free) rather than an unreserved fixed window.

**Ruled out this session (all froze, pure/blue-white light, pre-/init — symptom-level patches on the unreserved landing, now explained by the above):**
- **DMA-off** (clear PCI Bus-Master-Enable on Baikal funcs 0-7) — the GPU/APU is not a Baikal func, so its DMA was never stopped; froze.
- **CMOS checkpoint** (RTC ports 0x70/0x71) — PS4 Baikal APU has no battery-backed cell there (magic never read back, twice); froze/garbage.
- **e820-reserve** of the gathered kernel/initrd ranges (SMAP_TYPE_RESERVED) — marking them reserved to the kernel does not stop pre-jump live/DMA occupancy; froze.

---

## b321 (2026-12-30) — CUT RESIDENT FOOTPRINT via a RESERVE-FIRST split

**Why.** b320r5 ported the reserve-image-only model (reserve only the ~9.6 MB compressed image `ro_k` + ~10.3 MB initramfs `ro_i`, M_NOWAIT, 2 MB-aligned, two-window initrd). It fixed the ~200 s / code-60 stall (now an instant, honest code 12) but **still did not boot**: klog on a *fresh cold boot* showed `ATV ro nofit k=0 i=0` — not even a 9.6 MB 2 MB-aligned hole exists cold. The loader-allocation line of attack is exhausted; the wall is **fragmentation** of the usable <2 GB RAM, and one named contributor is **ours**: the launcher mmaps the full `bzImage-baikal` (~9.6 MB) + `initramfs.cpio.xz` (~10.2 MB) into Orbis userland *before* calling `kexec_load`, so ~20 MB of resident source pins low pages right where `ro_k` needs its contiguous block.

**The mechanism (how it works).** Reorder so the contiguous reservation runs when the launcher holds the *least*:

1. `source/boot-payload.c` reads **only the kernel's first 4 KB** (the setup header) into a static `hdrbuf` — not the 9.6 MB image.
2. It installs the loader (the `kexec` trampoline), then calls a **new reserve-only op**: `kexec_load(hdrbuf, kernel_bytes, hdrbuf, ATV_INITRD_BYTES, cmd_line = (void*)ATV_BOOT_RESERVE, packed)`.
3. In `kexec.c`, `reserve_only = (uap->cmd_line == ATV_BOOT_RESERVE)`. That path reads the header, runs `atv_boot_layout`, reserves `ro_k` + `ro_i` via the **unchanged** `kernel_alloc_contig_in` (M_NOWAIT nowait=1, 2 MB align, two-window initrd), stores them in file-statics (`atv_ro_held`, `atv_ro_k`, `atv_ro_i`, `atv_ro_i_low`) and **returns 0 before any staging** — all while **no 20 MB source is mapped**, so the hole is sought when low RAM is least fragmented.
4. **Only now** does the app `image()`-map the full kernel + initrd from disk.
5. The normal staging `kexec_load` sees `atv_ro_held` and **reuses** the held blocks instead of re-reserving; staging (small ≤2 MB pieces, already fragmentation-proof) copies into them. `cancel_preparation()` and the `cleanup:` label both reset `atv_ro_held = 0` so a failed vram-retry re-reserves inline (pre-b321 behaviour).

New opcode `ATV_BOOT_RESERVE = 0x41545606` in `boot-control.h`. The whole change is under `#if ATV_RESERVE_IMAGE_ONLY`; non-Baikal / no-RESERVE callers reserve inline as before. Loader code grows ×20 firmware blobs → watch the 1,024,241 B payload ceiling.

**Diagnostic.** The loader prints `ATV resv` when the reserve op succeeds and `ATV ro nofit k=.. i=..` when it fails — so the klog directly answers *did removing our 20 MB open the 9.6 MB hole?*

**Field result (2026-12-30): STILL `k=0` — cut-footprint did nothing, and it told us *why*.** Delivered payload 1,023,537 B (= the b321 size, so install took). klog on the boot attempt:

```
ATV old1.1 9606656 B nofit12
ATV ro nofit k=0 i=0
```

The reserve-first op ran correctly (before the 20 MiB source was mapped) and the 9.6 MiB `ro_k` still had no hole.

### The clue — two memory pools (strong hypothesis)

The loader reserves via `kernel_alloc_contig_in` → `kmem_alloc_contig(*kern.kernel_map, …)` = the FreeBSD **kernel physical page pool**. But our kernel/initrd *source* is `sceKernelMmap` (Orbis **flexible** memory) and the 8 MiB boot framebuffer (`installer-ui.c:259`) is `sceKernelAllocateDirectMemory` (Orbis **direct memory / DMEM**) — **separate pools, carved apart from the kernel pool.** So shrinking our userland/DMEM footprint can *never* help the kernel-pool reservation — which is exactly why reserve-first left `k=0` unchanged. The kernel pool is fragmented by GoldHEN + BinLoader + Orbis kernel-side allocations (incl. whatever our heavier app wires, e.g. VideoOut scanout) — not by our buffers. This also plausibly reconciles "stock loader boots dirty, we don't": ps4-linux-pro's launcher is lighter, so its kernel pool is less fragmented when the stock loader (also `kernel_alloc_contig`) reserves ~9 MB — *not* a quiesce difference.

### Candidate fix the clue points to: DMEM destination

The framebuffer **proves DMEM has ≥8 MiB contiguous, 2 MiB-aligned, free**. So: have the app `sceKernelAllocateDirectMemory` the kernel (9.6 MiB) + initrd (10.3 MiB) *destinations* and pass their physical offsets to the loader, which gathers there — bypassing the fragmented kernel pool. **Open question before building:** is DMEM physical RAM inside the kernel's e820-usable window? `kexec-e820.log` shows usable only `0x700000..0x80000000` (~2 GB); ≥`0x80000000` is VRAM-reserved. If the app's DMEM lands >2 GB it is e820-RESERVED and the kernel can't run from it. Confirm the DMEM physical range + the offset→physical mapping (vs `DM_TO_ID = x & ~dmap_base`) first.

**b321b** ships a descending hole-probe (`ATV hole N MiB`) to measure the largest 2 MiB-aligned kernel-pool hole — confirms the pool hypothesis and sizes any kernel shrink. If the kernel-pool hole is <4 MiB, a kernel shrink can't reach it and only the DMEM-destination route (or land-without-reserve) remains. `ATV_BUILD_ID` stays `1.1-b320-stockl` (not restamped).

### b321b FIELD RESULT (2026-12-30): the kernel-pool hole is **0 MiB** — path decided

Live klog on the boot attempt:

```
ATV hole 0 MiB img 9606656
ATV ro nofit k=0 i=0
```

The probe swept 12→2 MiB (M_NOWAIT, 2 MiB align, floor `0x1000000`, high `allocation_high≈0x80000000`) and found **nothing** — the kernel pool cannot hand out even one 2 MiB-aligned 2 MiB block. `0` is below the `<4 MiB` decision threshold, so:

- **Kernel init_size shrink — RULED OUT.** `k=0` is the ~9.6 MiB *compressed image*; no hole exists even for a much smaller image (not even 2 MiB).
- **All kernel-pool reservation variants — EXHAUSTED** (reserve-image-only, reserve-first cut-footprint, two-window — all `k=0`).
- **land-without-reserve — DEAD END** (non-deterministic: gathers into *unowned* pages Orbis may still DMA/reissue → freeze).
- **DMEM-destination — the only live path**, and it *fixes* land-without-reserve's flaw: DMEM pages the app allocates are **owned**, so Orbis cannot reissue them → no overlap/DMA corruption.

### b322 — DMEM-destination: probe findings, then the implemented fix

**DMEM probe v1–v4 (2026-12-30), what each measured:**

- **v1/v2** — DMEM allocates the full kernel (~9.6 MiB) *and* initrd (~10.3 MiB), 2 MiB-aligned, memtype 0 (WB_ONION, CPU-coherent) and memtype 3. The returned DMEM offset is **~`0x201ae00000` (~8.42 GiB)** — a high physical. `searchEnd` of 4 GiB / 2 GiB did **not** lower it (the Pro's app-visible direct memory sits at a high base; no low block can be forced).
- **v2** — `pmap_extract(PA_TO_DM(off)) = 0x1ae00000`: `PA_TO_DM`'s OR drops the 8 GiB bit because `dmap_base` already has bit 33 set, so the loader cannot even *address* ≥8 GiB via the dmap OR form.
- **v3** — `pmap_extract(dmap_base + off) = 0` (unmapped): **Orbis's kernel direct map does not cover ~8.4 GiB RAM at all.** The loader structurally **cannot read or write** the DMEM.
- **v4** — walking the app page tables (CR3→PML4…→leaf) from the loader **HUNG the payload thread** (launcher relaunch loop; console UI alive = faulted payload thread, not a kernel panic). **Never reintroduce an unguarded loader-side page-walk** — the test now forbids `mov %%cr3` in the loader.

**Decision:** stop trying to verify offset==physical from the loader — it is structurally impossible (the loader can't observe 8.4 GiB RAM). Trust the PS4 `sceKernelAllocateDirectMemory` API contract (the out-param **is** the physical offset). Verification = **does Android boot**.

**Implemented fix (runtime-gated, Baikal only; known-good path byte-preserved for A/B):**

1. App `sceKernelAllocateDirectMemory`s a kernel block (`round_up(image−setup, 2 MiB)`) + an initrd block (`round_up(initrd, 2 MiB)`), memtype 0, maps them, and copies the **protected-mode kernel** and the **initramfs** in from userland (`dmem_place`, `boot-payload.c`). The blocks stay **owned + mapped through the jump** — never released — so Orbis can't reissue them (this also fixes land-without-reserve's non-determinism).
2. App registers the two physical offsets + initrd span with the loader via **`ATV_BOOT_DMEM_SET`** (`boot-control.h` `0x41545608`), re-armed before each vram retry (`ATV_BOOT_CANCEL` clears the loader statics). FW_CPIO prepend is **skipped** for this first build (a firmware-load miss is non-fatal to reaching `/init`; proves the core mechanism first).
3. Loader (`kexec.c`), when `atv_dmem_set`: `kernel_dest=atv_dmem_k`, `initrd_dst=atv_dmem_i`, `dest_end=kernel_dest+ro_wsfoot`, `decoupled=1`; **skips the kernel-pool reserve, the gather (`stage`) and the CRC** — it never touches the DMEM. It still reads the setup header via `copyin` (low, readable) to build `boot_params`.
4. Loader (`linux_boot.c`): `ext_ramdisk_image` already carries the 64-bit initrd physical; `initrd_addr_max` raised to full u32 for a high initrd via the single helper `atv_initrd_addr_max()`; the jump trampoline's identity map, formerly 4 GiB (`i<4`), extended to `max(dest_end, initrd end)+2 GiB` clamped to `[4,512]` GiB (`atv_topgb`, shared by both map loops) — so CR3 covers the ~8.4 GiB entry. The existing e820 RESERVED carve-outs fence the DMEM blocks inside the high `SMAP_TYPE_MEMORY` window (`vram_base+vram .. +0x17f000000`, which spans ~5–10 GiB for 1 GiB vram, so 8.42 GiB is inside it).

bzImage-baikal `xloadflags=0x0023` → `XLF_CAN_BE_LOADED_ABOVE_4G` set, so the kernel accepts loading above 4 GiB. Payload ceiling `1,024,241 B` (loader code counts ×20 blobs); `ATV_BUILD_ID` stays `1.1-b320-stockl` unless the user restamps.

### b322 FIELD RESULT #1 (2026-12-31): loader path CONFIRMED, 3 app/loader gaps closed

First install stopped at app **code -106** (`ATV_RC_CRC_WARN_BAIKAL`) *before the jump* — console returned to the launcher, no freeze. The klog proved the **loader side works end to end**: `image_pa=0x201ae00000` (~8.42 GiB — the DMEM physical), `initrd_pa=0x201b800000`, `initrd_addr_max=0xffffffff` (raised), `layout_ok=1`, `gladius=1`, 21 e820 entries. So the DMEM-destination mechanism assembles correctly; the stop was a set of app/loader *gates* that assumed the old gather model. Three gaps found and closed:

1. **CRC gate** (`boot-payload.c` ~356): the loader never gathers the kernel body or initrd on the DMEM path, so it can't report their CRCs (`image_crc32` = setup-only, `initrd_crc32` = 0). The app's CRC verification rejected that → -106. Now skipped **for the DMEM path only** (`!g_dmem_ok`); the app loaded the frozen pinned files itself (size-checked) and copied them straight into DMEM. Known-good path keeps the full CRC check.
2. **initrd-above-max gate** (`boot-payload.c` ~372): the DMEM initrd is at ~8.4 GiB *by design* (64-bit source in `ext_ramdisk_image`; the kernel relocates it down). The app's "initrd must be ≤ initrd_addr_max" guard would have rejected it next → skipped for DMEM only.
3. **initrd inside the decompression workspace** (the serious one): the report showed `initrd_pa=0x201b800000` sitting **10 MiB inside** `[image_pa=0x201ae00000, dest_end=0x201d600000)` — the kernel decompresses in-place across that whole 40 MiB span and would clobber the initrd; `layout_ok=1` passed only because it never checked disjointness. Fix: the app now sizes the kernel DMEM block to the **full `init_size` workspace** (read from the kernel header @0x260), so the separately-allocated initrd is a disjoint Orbis block; and the loader's `layout_ok` now **validates** `initrd ∩ [kernel_dest,dest_end) = ∅` (not "by construction") so a bad layout refuses instead of corrupting (`atv_valid_range` is low-RAM-only and can't judge the high initrd, so the disjointness test is explicit).

Guardrail test `test_b322_dmem_closes_all_known_gaps` locks all three in. FW_CPIO prepend is still skipped this build (the loader can't write high DMEM; a GPU-firmware miss is non-fatal to reaching /init — the milestone under test). `ATV_BUILD_ID` stays `1.1-b320-stockl`.

**PENDING: field boot test #2.** `ATV_BOOT_QUERY` report carries `image_pa`/`initrd_pa` (the DMEM physicals, ~8.4 GiB). The open risk is whether Linux boots from a high-DMEM compressed image + relocated initrd on this console — only a hardware test answers it.

### b322 FIELD RESULT #2 (Boot B, log mtime Dec 30 22:44): through the handoff, then pre-decompressor death — ROOT CAUSE: DMEM kernel/initrd typed E820_RESERVED

The DMEM boot ran the **entire Orbis side to completion and jumped**: `early-boot-scratch`→`bootstrap`(placeholder)→`kexec-prep`(stage 9, rc 0)→`handoff-armed`(`initrd_pa=0x201d600000`, `layout_ok=1`, rc 0)→`result.bin`, all at 22:43:56–22:44:19. Then **Linux died before `/init`**: `bootstrap.log`/`kernel-tail.log` stayed the pre-jump placeholder (`/init` never remounted the HDD), `dmesg.txt` was never rewritten (still 00:58 from the earlier low-RAM Boot A that reached Android scanout 1080p@60 at 69 s). On the TV: black / no HDMI signal, then the console powered off. The user confirmed: through handoff, couple of minutes of no-signal, then no power LED.

**Root cause — the `kexec-prep` diag said it outright: `e820_kernel_ram=0 e820_initrd_ram=0`.** The e820 dump (`kexec-e820.log`) ends:
```
000000201ae00000 + 0000000002800000  t=2   kernel (image_pa, 40 MiB)  -> RESERVED
000000201d600000 + 00000000009b8228  t=2   initrd (initrd_pa, ~10 MiB) -> RESERVED
```
`linux_boot.c` (b320 gather hack) fenced `[image_pa,dest_end)` + initrd as `SMAP_TYPE_RESERVED`. That is correct for the **low gather path** (dest `0x06000000`): the decompressor only *reads* the compressed image and decompresses elsewhere, so fencing the still-needed pages is right — Boot A booted that way. But the **DMEM kernel executes and decompresses IN PLACE at 8.4 GiB** (what `CAN_BE_LOADED_ABOVE_4G`, `xloadflags=0x0023`, is for), and memblock cannot reserve a region it is told is not RAM. Linux jumped to a kernel sitting in `RESERVED` memory → died in the decompressor before one dmesg line. The DMEM block is real OWNED DRAM and already sits inside the static `t=1` RAM span (`0x140000000+0x13f000000`), so it *should* be RAM.

**Fix (b322, this build):** `linux_boot.c` types the kernel+initrd e820 regions by load height — `atv_load_is_high() ? SMAP_TYPE_MEMORY : SMAP_TYPE_RESERVED`. DMEM(high)→RAM, gather(low)→RESERVED (byte-unchanged, A/B-safe). One source of truth for the 2 GiB line: `#define ATV_HIGH_MEM_LINE 0x80000000ULL`, shared by `atv_initrd_addr_max()` and `atv_load_is_high()`. The `reserved_diag[0]/[1]` counters flip `0→1` next boot = built-in confirmation the kernel+initrd are now in RAM. Guardrail: `test_b322_dmem_kernel_initrd_are_e820_ram_not_reserved`.

Also this build (`boot-payload.c`): `dmem_release()` frees the DMEM blocks on any path that **returns to Orbis** (reaching `done` = no jump). A failed attempt previously leaked ~40 MiB of owned+mapped DMEM into GoldHEN's long-lived host process and crashed the *next* launch at entry (field "test 2" entry SIGSEGV); now a failed attempt self-cleans and can be relaunched from the menu **without a power cycle**. Success path is unaffected (the jump never returns to `done`). Guardrail: `test_b322_dmem_released_on_return_to_orbis`. `ATV_BUILD_ID` stays `1.1-b320-stockl`.

**PENDING: field boot test #3.** Open risk narrows to whether the 5.4 decompressor fully handles in-place decompression at 8.4 GiB once the region is RAM. Confirmation signal next boot: `e820_kernel_ram=1 e820_initrd_ram=1` in `kexec-prep.log`, and a rewritten `bootstrap.log`/`dmesg.txt` (= `/init` reached).

### b322 FIELD RESULT #3 (two clean-handoff boots): e820 fix CONFIRMED, but the kernel can't start at 8.4 GiB — pivot to COPY-TO-LOW

Two boots of the e820-RAM build, both from a clean cold state. Both reached the **same clean stage 9** (`kernel_in_ram=1 initrd_in_ram=1` confirmed in `kexec-prep.log` — the e820 bug is dead), jumped, then **died before `/init`**: `dmesg.txt` never rewritten, `bootstrap.log` stayed the pre-jump placeholder, no HDMI (black/no signal), white LED hang (needed a 15 s power-button hold to recover). There is no serial, so the kernel can emit nothing pre-`/init` to say why.

Conclusion: with e820 correct, the only remaining difference from the one low-RAM boot that reached Android (Boot A) is the **8.4 GiB load address**. The 5.4 decompressor does not start in place at 8.4 GiB (even with `CAN_BE_LOADED_ABOVE_4G`), and we can't rebuild the kernel here. Three placement strategies have now failed, all sharing "kernel not low": land-without-reserve (froze), DMEM+RESERVED (died), DMEM+RAM (died ×2). **Architecture questioned → pivot.**

**The fix — DMEM COPY-TO-LOW (reuse the proven path, don't invent a fourth).** The loader already has a copy-list the trampoline executes at jump time, and the stock/gather path uses it to land the kernel at the historical low window `0x6000000` *after Orbis is dead* — which is why the stock loader boots dirty. Our gather path only failed because it stages into **kernel-pool** buffers (the dirty-console 0 MiB hole). So: keep the owned DMEM blocks as the **source**, but feed them into the same copy-list with **low destinations**, so the trampoline copies owned-DMEM → low RAM at jump and the kernel runs low where the decompressor works. This bypasses the kernel-pool reservation failure *and* the high-load death at once, and the big transfers never touch the kernel pool.

Changes (loader only; app unchanged — it still stages into owned DMEM):
- `kexec.c` DMEM branch: `kernel_dest`/`initrd_dst`/`dest_end` stay **low** (decoupled: initrd just above the kernel workspace), not the 8.4 GiB offsets. The staging section adds two copy-list entries `{src=atv_dmem_k→dst=kernel_dest}`, `{src=atv_dmem_i→dst=initrd_dst}` via a new shared `add_copy()` helper (the GPU-firmware copy now reuses it too — one source).
- `boot-validation.h`: `atv_src_outside()` — a copy source ≥4 GiB is physically disjoint from the low workspace; used by the per-copy layout check so the high DMEM sources validate (low sources fall through to `atv_valid_range`, gather path unchanged).
- `linux_boot.c`: the jump identity map (`atv_top`) now also covers the highest copy **source**, so the trampoline can read the high DMEM while writing low. Destinations are low again → `atv_load_is_high()` is false → e820 types them RESERVED (the proven Boot-A behavior); the height-based typing stays as defensive single-source.

Net: the DMEM path now produces the **same low layout, boot_params and e820 as the proven gather path**, differing only in that the copy-list source is owned DMEM instead of kernel-pool pieces. Guardrail: `test_b322_dmem_copies_to_low_not_runs_high`. `ATV_BUILD_ID` stays `1.1-b320-stockl`.

**PENDING: field boot test #4.** Confirmation signal: `kexec-prep.log` now shows `image_pa` back at `0x6000000` (low), and `bootstrap.log`/`dmesg.txt` get rewritten (= `/init` reached) → Android comes up. Open risk inherited from land-without-reserve: the low dest is unreserved (written at jump, Orbis dead) — if it is non-deterministic, DMA-off (`ATV_STOCK_BAIKAL_DMA_OFF`, currently 0) is the next lever.

---

## b327–b330 (2026-12-31) — the app is NOT the fragmenter; the wall is IMAGE SIZE

Four builds chased the dirty-console **code 12** (prepare-phase reserve refuse, *before* any
quiesce) from the app side, then pivoted the diagnosis to image size. All four field-tested on a
dirty console; all four returned code 12. What each one *proved* matters more than the failure.

**Framing (why loader-porting can't help the reserve).** The Baikal quiesce (disableMSI funcs
0-7, GPU reset, IOMMU, VRAM) lives in `linux_boot.c` and runs at **jump time, AFTER**
`kmem_alloc_contig`. code 12 is a **prepare-phase** failure that happens **before** any quiesce
runs — so replicating the stock loader's quiesce/code sequence cannot change whether the reserve
finds a hole. The reserve is a pure "is there a contiguous 2 MiB-aligned block this big" question.

- **b327 — enable the b321 cut-footprint pre-reserve for Baikal** (`boot-payload.c`): reserve the
  image-only `ro_k` block *before* mapping the 20 MiB source, gated on `!is_baikal || !ATV_BOOT_DMEM`.
  **Field: code 12** (#38). Same failure mode as b321 — no regression, but no win: the hole isn't
  there even with the reserve pulled earlier.
- **b328 — launcher teardown before reserve + pre-map probe** (`boot-stage.c` + `boot-payload.c`):
  the launcher releases its display + 8 MiB framebuffer at stage 2 (lightest possible resident
  footprint) and acks via `atv_launch_control.reserved`; the payload waits for the ack, then runs
  a pre-map `kexec_load` probe *before* mapping the 20 MiB source. **Field: code 12** (#39,
  `premap_reserve_fail rc=2`). **DECISIVE: the app is exonerated.** With the display gone, the
  framebuffer freed, AND the 20 MiB source not yet mapped, there is still **no 9.6 MiB low hole**.
  The 8 MiB framebuffer is Orbis **DMEM** (high GPU pool), not the low FreeBSD kernel pool
  `kmem_alloc_contig` draws from. Low-pool fragmentation is owned by GoldHEN + the BinLoader host
  + Orbis — **not our app**. Making the launcher behave like ps4-linux-pro's loader cannot free a
  block the app never held.
- **b329 — largest-free-block sweep** (`kexec.c`): measure the biggest 2 MiB-aligned block the
  reserve window actually offers. **Field: code 12** (#40), but the probe read **0 KB** — a
  **measurement bug**: it swept from floor `ATV_KERNEL_DEST + init_size ≈ 134 MiB` instead of the
  real reserve floor `ATV_STAGE_FLOOR = 16 MiB` (the ro_k search is `[ATV_STAGE_FLOOR, ro_kcap]`,
  `kexec.c:580`), so it missed the entire 16–134 MiB band and told us nothing.
- **b330 — corrected full free-map** (`kexec.c` + `boot-stage.c`): fix the window
  (`u64 lo_win = ATV_STAGE_FLOOR;`), sweep 4→13 MiB in the *right* window for the largest block,
  AND build a **full 32-band free bitmap** across [0, 2 GiB] (64 MiB bands, `#`=has ≥2 MiB free,
  reported via the repurposed `image_crc32` report field and rendered as a `FreeMap […]` string in
  the launcher log). This measures **WHERE** the holes are and **how far** the image must shrink,
  so the b329 window mistake cannot recur. Restamped to **`1.1-b330-memmap`** (15 chars, user-
  authorized) / `ATV_APP_VER 02.25`. Diagnostic build — no boot-mechanism change.
  **Ceiling note:** the 32-band loop pushed the payload 960 B over (1,025,201 B vs the frozen
  1,024,241 B). Reclaimed by **retiring the b326 high-RAM probe** (its `kernel_probe_contig`
  call + the `ATV_KERNEL_HI_CAP` 64-bit constant, counted ×20 blobs) — the 5-10 GiB RAM is
  field-confirmed not pool-allocatable ([[project_high_ram_not_pool_allocatable]]), so the
  probe informed nothing and the 32-band map replaces its single high bit. `old_method` is now
  the low-window probe only (1=fits, 2=none). `ATV_ALLOW_OVERSIZE_PAYLOAD` was **not** set —
  the ceiling stays frozen.

### b330 FIELD RESULT (2026-12-31, dirty open, startup #41): the FreeMap is ALL DOTS — no ≥2 MiB hole anywhere, which REFUTES the "shrink to fit a hole" lever

`launcher.log` from the dirty open (no power-cycle, per the project's test rule):
```
Memory: kernel in 0 pieces, initramfs in 0 pieces. LARGEST free low block: 0 KB ...
FreeMap [0..2GiB], 64MiB bands, #=has>=2MiB free (band0 from 16MiB): ................................
```
**All 32 bands empty.** Not one 2 MiB-aligned 2 MiB block exists anywhere in [16 MiB, 2 GiB];
the sweep agrees (0 KB ≥4 MiB); b321b independently measured the same 0 MiB. The kernel pool
(`kmem_alloc_contig` on `*kern.kernel_map`) is fragmented **below 2 MiB granularity everywhere** —
there is plenty of free RAM, but all in sub-2 MiB crumbs.

**This REFUTES the size framing below for the reserve path.** Shrinking the Android kernel from
9.16 MiB toward ps4-linux-pro's 7.45 MiB cannot help a path that needs *one ≥2 MiB contiguous
block* when **zero** exist. The current shipping config (`ATV_RESERVE_IMAGE_ONLY=1`,
`ATV_LAND_WITHOUT_RESERVE=0`, `ATV_BOOT_DMEM=0`) reserves the whole image as one block → fails →
`0 pieces` → code 12. **The lever is to BYPASS the kernel-pool reservation, not to shrink the
image.** Why the stock loader boots dirty is now explained: it does *not* need a big contiguous
reservation — it gathers the kernel from the fragmented pool and lands it at a fixed low window
after Orbis is dead (exactly what `ATV_LAND_WITHOUT_RESERVE` / the DMEM copy-to-low path do).

**The two no-reserve paths, and the detour we just closed:**
- **land-without-reserve (b320):** reached stage 9 and jumped on a dirty console (its small-piece
  staging worked where the big reserve cannot), but froze pre-`/init` non-deterministically (live
  device DMA into the unreserved low window). Mitigation `ATV_STOCK_BAIKAL_DMA_OFF` built, pending.
- **DMEM copy-to-low (b322 field #4):** allocate OWNED Orbis direct memory (a *different* pool, not
  `kmem`), copy it to the low window at jump — owned pages can't be DMA-reissued by Orbis, the fix
  for land-without-reserve's flaw. **Built but, per this log, never field-tested** — b327–b330
  detoured into the (now-refuted) app-footprint/size theory on the reserve path. b321b already
  concluded DMEM-destination is the only live path; the FreeMap re-confirms why.

**Next:** stop iterating the reserve path. Field-test the DMEM copy-to-low build (b322 #4), or
re-enable land-without-reserve + DMA-off. A possible cheaper probe: shrink the *staging piece size*
below 2 MiB so the gather can draw from the sub-2 MiB-fragmented pool (what the stock loader does).

---

**Historical framing below (b327–b329), now superseded by the b330 field map above:** the lever
was thought to be SIZE, not the loader.

| | kernel (bzImage) | initramfs | boots dirty? |
|---|---|---|---|
| **ps4-linux-pro** (`-cec`) | 7,816,704 B (7.45 MiB) | 6.6 MiB | **100%** |
| **our Android** | 9,606,656 B (9.16 MiB) | 10,191,400 B (9.72 MiB) | code 12 |

Both bigger → don't fit the dirty pool's holes. ps4-linux-pro boots because its *unmodified*
`-cec` payload is small enough that a hole always exists, not because of any quiesce magic. Both
use XZ at the same offset (18153) — compression is not the difference; Android's kernel is
genuinely ~1.8 MB bigger (binder, netfilter, USB-ethernet, Android subsystems: 48 config `=y`
additions). **Next lever after the b330 map: shrink the Android kernel's built-ins toward the
free-block ceiling / linux's 7.45 MiB** — drop non-essential `=y` to `=n` (NOT modularize, which
inflates the frozen initrd), then slim the frozen initrd (T23). See
[[project_kernel_shrink_not_the_lever]] (now CORRECTED: size *is* the lever for the dirty reserve)
and [[project_loader_reclaim_dormant_nosymtab]].

**Still a reliability problem, not a hard wall** — b316/b320-Boot-A booted when a hole happened to
exist. The map (b330) + a smaller image aim to make the hole *always* exist.

---

## How to update this file

1. Bump `ATV_BUILD_ID` and ship PKG → add a **table row** with kernel CRC from `boot-inputs.h`.
2. After FTP pull → update **Latest pull** and **Console Linux logs?** column.
3. If an approach is definitively ruled out → move bullet to **ruled out**.
4. Link new failure modes in [KERNEL-BOOT-FAILURE-MODES.md](KERNEL-BOOT-FAILURE-MODES.md) if the class of bug is new.