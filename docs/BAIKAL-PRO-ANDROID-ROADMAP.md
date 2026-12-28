# Baikal Pro → Android TV: audit and roadmap

**Date:** 2026-12-20, updated 2026-12-21 · **Console:** Baikal Pro CUH-7216B class, FW 11.00, Gladius GPU · **Latest shipped:** b272 (`1.1-b272-s0-calibrate-parity`, SFO 01.82), see § 9–11 · **Status 2026-12-23: b280 = BEST SUCCESS** — Linux logs on HDMI then the Android boot animation (first ever; b278 pinned-net kernel + stock-parity GPU reset loader + crash-loop breaker; reference in BAIKAL-CLEARLY-BREAKS.md § Best known-good). Earlier: b276 reached Android init; b278 ran Android with dirty GPU (sdma0 -110). **b274 = FIRST SUCCESS** (2026-12-21: HDMI Linux text + LAN on K1-0 Android stack; key: keep `drm.edid_firmware=edid/my_edid.bin`) · **b272 result: No** (2026-12-21, pre-/init, white LED) → next **K1-0**

**Goal:** Android TV (Android 13 runtime from this repo) running on this Baikal Pro, started from the PKG, with HDMI, input, network and a clean return to Orbis.

**Sources read for this audit:** every `docs/BAIKAL-*` file and the two JSON matrices, `KERNEL-BOOT-FAILURE-MODES.md`, `LINUX-PRO-TRANSFER.md`, `PS4-ANDROID-TV-BAIKAL-PRO-FIX.md`, the three `/init` scripts (`runtime/`, `runtime-probe/`, `runtime-r2/`), the kernel config and Baikal fragments, sibling repo `ps4-linux-pro` (`docs/PS4-BOOT-STATE.md`, its configs and builds), upstream GitHub pages (rtyker, feeRnt, crashniels, odiecay), and a graphify code graph of this repo (see § 8).

---

## 1. Verdict in one paragraph

The Orbis side is solved: payload, kexec staging, CRCs and the stage-9 handoff work every time. The **6.15 Android kernel** has never reached `/init` on this console in about 120 builds (b151–b266), across loader quiesce, decompress stub, head64, cmdline and Kconfig experiments. Upstream has no report of any 6.x kernel working on a Baikal Pro either. feeRnt's compatibility table lists CUH-7216B on **5.4.247 only**, and the only modern-kernel claim for a Pro is rtyker's **7.0** tree. Meanwhile **5.4.247-neocine** boots this exact console through *our* kexec to `/init` and HDMI (b239, b265), and in `ps4-linux-pro` it runs a full Mesa desktop with LAN, Wi-Fi, BT, USB and CEC. **Recommendation:** make "Android on 5.4 neocine-mts" (K1, currently parked at priority 5) the main track. Keep 6.15/7.0 as a side track, and run it only with new observability (UART or a reference kernel), never with more blind single-axis sweeps.

---

## 2. Where we are (layer scoreboard)

| Layer | Status | Evidence |
|---|---|---|
| GoldHEN payload, BinLoader, PKG install | ✅ Solved | `launcher.log`, boot verify 5/5 since b159 |
| `kexec_load`, layout, CRC, e820 (19 entries) | ✅ Solved | stage 9 rc=0, state=2, `layout_ok=1`; e820 identical to PS4-Linux-Loader v25.2 (R1) |
| Loader Baikal quiesce | ✅ Known-good recipe | G2 (`configure_vram` only) gave HDMI at b239/b265; b270 = stock `linux-1024mb` parity (untested) |
| 5.4 neocine kernel via ATV kexec | ✅ `/init` + HDMI | b237 (O3), b239 (G2), b265 (`amdgpu.runpm=0`) |
| 5.4 neocine full hardware (other repo) | ✅ Desktop | Arch + Mesa, `ps4_gbe` LAN, Marvell Wi-Fi/BT, xHCI, `/dev/cec0` |
| 6.15 Android kernel on this Pro | ❌ Never reached `/init` | White LED + 15 s hard hold on every run; b266 last confirmation |
| Android userspace on Baikal Pro | ⬜ Never reached | Blocked by the kernel |
| Dirty-GPU hazard | ⚠ Known | After a failed 6.15 run, the next neocine run gets `sdma0 -110` until cold AC power (b267/b269) |

**What the LED tells us (reliable discriminator):** neocine runs show **blue blinking or soft one-push power-off**, so the kernel's ICC driver is alive. 6.15 runs show **white LED + 15 s hard hold**, so the kernel never got as far as the southbridge/ICC driver. That points at early 6.15 boot (decompress → `start_kernel` → early platform/timer/ACPI), not at Android userspace.

---

## 3. What has been tried (condensed map)

Full detail: [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md). Bans: [BAIKAL-CLEARLY-BREAKS.md](BAIKAL-CLEARLY-BREAKS.md).

| Bucket | Builds | Result |
|---|---|---|
| Initrd placement / `initrd_addr_max` / memblock / pfn map | b152–b165, b168 | Closed, not the cause alone |
| Boot-profile and cmdline roulette | b141–b151, b165 | Closed (policy: no more ladders) |
| Decompress stub skips (TDX/SEV, KASLR, VGA, sanitize, RSDP, relocs, console, validate) | b166–b186, b205–b220 | Closed; true stock decompress (D2/b220) also fails |
| head64 skips (verify_cpu, ucode, SME/KASAN, trampoline, CR4, quirks) | b177–b191, b221 | Closed |
| Builtin earlycon / UART MMIO | b187–b189 | Closed, **never re-enable** |
| Loader quiesce matrix (IOMMU × MSI × GPU, 8 cells) + HPET MMIO poke | b190–b200 | Closed, all 8 cells No |
| Jump-gate prep (MTRR, Orbis-ident PDP, page0) | b222–b225 | Closed (L2) |
| Soft-power DRAM scratch as UART proxy | b192, b202–b204 | Closed (power wipes it) |
| 6.15 Kconfig/cmdline axes (amdgpu=m, nomodeset, no fbcon, preempt, PSI, NO_HZ, tick acct, maxcpus=1, tsc=reliable, HZ_PERIODIC) | b243–b252 | Closed, all No |
| R2 neocine reference (VRAM honour, FW prepend, GPU freq, wlanbt, bootargs) | b226–b239 | `/init` proven at b237, HDMI at b239 |
| GPU knobs on R2 (biosirq, msi=0, SDMA halt, Orbis softreset/halt, dpm0, aspm0, cg/pg, runpm0, ip_block_mask) | b255–b265, b268 | Only `runpm=0` helped (b265); softreset and any Orbis GPU engine MMIO are banned |
| 6.15 + Lineage with the good G2 loader | b240–b242, b266 | No |
| **neocine + Android probe init** | **b253 (K1-a), b254 (K1-b)** | Logged as "No", but see finding F1: **probably a false negative** |
| linux-pro parity (loader, then bootargs + mts kernel) | b270, b271 | **Shipped, untested** |

**Not tried yet:** physical UART (O1), `hpet=disable` on 6.15, any 7.0/6.18 Baikal tree, a 5.4 kernel built with Android options, the full Android `/init` on 5.4.

---

## 4. New findings from this audit

**F1 — K1-a/K1-b were probably false negatives.** `runtime-probe/init` scans `/sys/block/sd*` for partition 27 **once, immediately**, and then sysrq-reboots after 2 s. On Baikal the SATA disk shows up seconds after `/init`. The working R2 init does `sleep 10` before `cryptsetup`, and the Android init retries for 30 s plus a background loop every 8 s. So "neocine + probe = no `bootstrap.log`" does **not** show that 5.4 dies with an Android initramfs. K1-b's blue blinking also fits "kernel alive, logging skipped". The same flaw affects the 6.15 probe runs (b178, b198–b201), but those also had the white-LED hard hang, so their verdict stands.

**F2 — The 5.4 → Android kernel gap is small and specific.** A diff of `releases/release-1.0/kernel/config` (6.15 Android) against `config-neocine-1.1-mts`:

| Needed by Android runtime | 6.15 Android | neocine-mts |
|---|---|---|
| `ANDROID_BINDER_IPC`, `ANDROID_BINDERFS`, `BINDER_DEVICES` | y | **n / absent** |
| `QUOTA`, `QFMT_V2`, `QUOTACTL` (vold project quotas) | y | **n** |
| `CPUSETS` | y | **n** |
| `VETH`, `IP_NF_IPTABLES`, `IP6_NF_IPTABLES`, `XT_MATCH_OWNER`, `XT_TARGET_IDLETIMER` (netd) | y | **n** |
| `SECURITY_SELINUX` (permissive, but selinuxfs expected) | y | **absent** |
| `DMABUF_HEAPS` (upstream only since 5.6) | y | absent → use `ION` (staging, 5.4) or backport |
| `xt_quota2.ko` (out-of-tree) | built for 6.15 | port to 5.4 |
| `DRM_AMDGPU` | m | y (keep builtin: that is the proven path) |
| `PS4_GBE`, `MWIFIEX_SDIO`, `BT_MRVL_SDIO` | absent | y (keep) |
| `PSI` | off | off → lmkd needs `ro.lmk.use_psi=false` (vmpressure) |

Everything else the runtime uses (namespaces, BPF syscall, cgroup BPF, squashfs-xz, FUSE, overlay, uhid/uinput, sync_file, DM_CRYPT, UFS write) already matches.

**F3 — A 5.4 build pipeline already exists.** `ps4-linux-pro/build/neocine-mts/kernel/` is a configured feeRnt 5.4 tree that already produced `-mts` and `-mts-cec`. The K1 note "no in-tree feeRnt build pipeline yet" is out of date: K1 is a config + one module port on a tree that builds.

**F4 — The canonical Android cmdline contradicts the proven hardware contract.** `kernel/baikal/bootargs.baikal.txt` and `boot-profile.android-pro.json` **require** `drm.edid_firmware=edid/1920x1080.bin` (linux-pro: blanks HDMI) and **lack** `acpi=noirq`. The profile also *requires* `maxcpus=1 tsc=reliable preempt=voluntary`, which are leftovers of the ruled-out K5/K9/K10 experiments, now locked in as mandatory tokens. `LINUX-PRO-TRANSFER.md` already flagged the first two and they are still unfixed.

**F5 — HPET was only tested on the loader side.** rtyker's 7.0 Pro tree states that the HPET clocksource must be disabled ("black screen when enabled"). Our 6.15 kernel has `CONFIG_HPET_TIMER=y`, and `hpet=disable` has **never** been on a 6.15 cmdline. b189/b190 only changed a loader-side HPET MMIO poke. `clocksource=tsc` does not stop early HPET setup in `time_init`. This is cheap, untested, and matches the "dies before ICC" signature.

**F6 — Android `/init` loads amdgpu before it writes HDD logs.** `runtime/init` calls `insmod amdgpu.ko` (synchronously) before the `early_hdd_logs` loop. Until now the `.ko` was not in the initramfs (b243 note), so this did nothing. The untracked `releases/release-1.0/runtime/lib/modules/*/extra/amdgpu.ko` suggests it is about to be packed. A Gladius probe hang would then also swallow `bootstrap.log`. Write the logs first.

**F7 — Housekeeping debt that costs console runs.** `scripts/lib/atv-kernel-patch-flow.sh` is 3 048 lines with 103 `atv_kernel_inject_*` functions, and b181 already shipped a partially applied inject. The 6.15 kernel should be returned to a minimal, reviewed patch set before any new 6.15 test. `pytest` is not installed on the Mac Python, so the test suite is not running.

---

## 5. Roadmap

Console runs are the scarce resource. Each phase lists its expected console launches and a hard exit gate. Before **every** run: cold AC unplug ~30 s if the previous run touched 6.15 or hung with 15 s hard hold (dirty Gladius).

### Phase 0: Close out what is shipped (1–2 console runs)

1. Cold AC power cycle, install **b271**, one launch, `bash scripts/android-tv-console-check-all-logs.sh`.
2. Expected: HDMI + Arch via Nazky (R2 by design). That re-proves a clean GPU and linux-pro parity of loader and cmdline through ATV kexec.
3. Only if b271 fails: run b270 (loader parity alone) to split loader from cmdline.

**Exit gate:** HDMI **Yes** on b271 → the *linux-pro contract* (loader + cmdline + mts kernel) becomes the frozen base for everything below. Record it in the experiment log and the remaining test matrix.

### Phase 1: Hygiene before the next kernel (0 console runs)

| # | Task | Where |
|---|---|---|
| 1.1 | Probe init: wait for p27 like R2 (poll up to 30 s), retry `open_user`, log "SKIPPED reason" to kmsg and tty0, **no** sysrq reboot until after logging | `runtime-probe/init` |
| 1.2 | Android init: move `amdgpu` insmod **after** the first successful `early_hdd_logs` (or into the background loop) | `runtime/init` |
| 1.3 | New boot profile **`android-pro-54`**: allows `neocine`, requires `acpi=noirq clocksource=tsc amdgpu.dpm=0 amdgpu.runpm=0 video=HDMI-A-1:1920x1080@60`, forbids `drm.edid_firmware`, `acpi=off`, `pci=noacpi`, `earlycon`, `C890E000` | `kernel/baikal/boot-profile.*.json`, `scripts/lib/atv-boot-profile.sh` |
| 1.4 | Fix `android-pro` (6.15) profile the same way: drop the K5/K9/K10 "required" tokens, forbid `drm.edid_firmware`, require `acpi=noirq` | same |
| 1.5 | Mirror linux-pro `assertBaikalHdmiBootargs` into release preflight | `atv_kernel_assert_baikal_policy` (`scripts/lib/atv-kernel-patch-flow.sh:2928`) |
| 1.6 | Install pytest (venv), run the unit tests in CI and before each PKG | `scripts/run-unit-tests.sh` |
| 1.7 | Decide whether `runtime/lib/modules/` (untracked) is meant to be committed; if yes, add it after 1.2 | git |

### Phase 2: Android on 5.4 neocine-mts (main track)

| Step | What | Console | Exit gate |
|---|---|---|---|
| **K1-0** | Build `5.4.247-neocine-1.1-mts-android` from the existing feeRnt tree: add the F2 options (binder/binderfs, quota, cpusets, veth, iptables+owner+idletimer, SELinux, ION), keep `DRM_AMDGPU=y`, `PS4_GBE`, Marvell. Port `xt_quota2` and `psx_mts_net` handling (use builtin `ps4_gbe` instead). Add `scripts/android-tv-kernel-neocine-build.sh` (Docker, same as linux-pro) | 0 | bzImage + `/proc/config.gz` show all F2 options |
| **K1-a′** | Re-run the fixed probe (1.1) on **plain neocine-mts** with the b271 contract | 1 | `bootstrap.log phase=k1a-neocine-probe` → proves an ATV-built initramfs reaches `/init` and HDD on 5.4 |
| **K1-b′** | `-mts-android` kernel + **full Android initramfs** (`runtime/init`), Android userspace start disabled (`androidtv.failsafe` hold) | 1 | `phase=android-init`, `/dev/binderfs` mountable, `/proc/config.gz` correct, HDMI fbcon text |
| **K1-c** | Enable Android start: `system.sfs`, binderfs devices, Mesa 24.0.8 radeonsi on Gladius (DRM 3.35 on 5.4), gralloc on ION, lmkd without PSI | 1–3 | boot animation on HDMI, then the Android TV launcher |
| **K1-d** | Peripherals: DS4 over BT (Marvell), USB HID via `xhci_aeolia`, `eth0` (`ps4_gbe`), Wi-Fi `mlan0`, HDMI audio | 2–4 | Each item checked on the TV, with a screenshot pull |
| **K1-e** | VRAM sizing: linux-pro proven 1024 MB vs Android's 4096 MB; pick by `meminfo` + GPU stability | 1–2 | No OOM in first setup; stable 30 min playback |
| **K1-f** | Return to Orbis: ICC reboot/power path, HDMI recovery via 720p↔1080p mode bounce (never HPD loops) | 1 | Clean power-off and reboot from the Android menu |

Ordering rule: one axis per run, the same as today. If K1-b′ fails, compare with K1-a′. The only differences are the kernel options and the initramfs, so bisect the options (binder first, SELinux second).

### Phase 3: Product (after K1-c)

1. Release pipeline builds both kernels; payload CRC pins the 5.4 kernel on Baikal Pro, 6.15 stays on Aeolia/Belize.
2. In-app preflight + failsafe: HDMI failsafe timer, auto-return to Orbis on no picture.
3. Hardware video decode (UVD via VA-API, upstream roadmap item). It is a different driver path on 5.4, so test separately.
4. Update `docs/HARDWARE.md` / `COMPATIBILITY.md`, file a console report upstream (odiecay issue #2 is the CUH-7216B black-screen thread).
5. Optional: CEC from `-mts-cec` (TX unproven; keep `tx_mode=1`).

### Phase 4: 6.15 / 7.x side track

**Superseded in part by § 10:** the 0002r calibrate finding is a concrete, code-level root-cause candidate, so it ships first as **S0 = b272** without waiting for UART.

| Step | What | Console | Why |
|---|---|---|---|
| **S0** | **b272:** 6.15 + **0002r** (skip Baikal EMC/WDT calibration MMIO, 5.4 parity) + linux-pro-aligned cmdline + G2 loader | 1 | § 10: the one early-boot path where 5.4 and 6.15 provably differ on this console. **Result 2026-12-21: No** — calibrate skip not sufficient; 6.15 still dies pre-/init → go to K1-0 |
| S1 | 6.15 + **`hpet=disable`** + linux-pro cmdline (`acpi=noirq`, no `drm.edid_firmware`) on the b271 loader | 1 | F5: cheapest untested lever that fits the "dies before ICC" signature |
| S2 | **Strawberry 7.3.4** (`gitlab.com/rmuxnet/linux`, `ps4/7.3.4`, `bzImage-7.3.4-General`), else rmux Baikal 7.0.8, as an R2-style reference through ATV kexec with the #108 cmdline (`amdgpu.dc=0 pci=nocrs intremap=off video=HDMI-A-1:1920x1080@60D`) | 1–2 | Splits "our 6.15 patch set" from "any modern kernel on this Pro via our loader". Upstream odiecay already moved to Linux 7.2.11 (Android TV 16 v0.1). If it reaches `/init`, rebase the Android kernel on Strawberry instead of crashniels 6.15 |
| S3 | **Physical UART** on Baikal UART pads, 3.3 V adapter, 9600 8N1 (O1) | n/a | The only way to see the last rung. Required before **any** further 6.15 inject/Kconfig experiment |
| S4 | Shrink the 103-inject tower to a reviewed minimal set before any further 6.15 test | 0 | F7 |

**Ban until S3 exists:** more single-axis 6.15 Kconfig or cmdline sweeps (K2–K11 style), decompress/head64 skips, quiesce cells.

---

## 6. Decision gates

```mermaid
flowchart TD
  P0[Phase 0: b271 on cold GPU] -->|HDMI yes| BASE[Freeze linux-pro contract]
  P0 -->|no| B270[b270 loader-only split] --> BASE
  BASE --> H[Phase 1 hygiene]
  H --> K10[K1-0 build neocine-mts-android]
  K10 --> K1a[K1-a' fixed probe on neocine]
  K1a -->|bootstrap yes| K1b[K1-b' Android initramfs on mts-android]
  K1a -->|no| DBG[Fix initramfs/logging; compare with Nazky R2]
  K1b -->|android-init yes| K1c[K1-c Android userspace]
  K1b -->|no| BIS[Bisect Android kconfig options]
  K1c --> K1d[K1-d peripherals] --> P3[Phase 3 product]
  H -.parallel, optional.-> S1[S1 hpet=disable on 6.15]
  S1 -->|no| S2[S2 rtyker 7.0 reference]
  S2 -->|no| S3[S3 UART]
```

---

## 7. Risks

| Risk | Mitigation |
|---|---|
| Android 13 framework on kernel 5.4 (BPF netd, dmabuf heaps) | 5.4 is an Android 11/12 GKI generation, so BPF is fine; use ION for buffers; verify codec2/gralloc on ION early in K1-c |
| Mesa radeonsi on Gladius under 5.4 | Already proven by linux-pro (mesa-git GL on Gladius); the runtime's raster patch (`patch-mesa-raster.py`) targets Liverpool/Gladius |
| 5.4 amdgpu GPU hangs under load (`ring gfx timeout` seen with DXVK in linux-pro) | Android TV GL ES load is lighter; keep `runpm=0`, `dpm=0`; watch `amdgpu_job_timedout` in logs |
| Dirty Gladius after failed runs pollutes results | Cold AC unplug ~30 s before any run after a 6.15 attempt or a 15 s hard hold; log it in the experiment row |
| Profile/asset contamination between R2, 6.15 and 5.4 | Separate profiles (`android-pro`, `android-pro-54`, `r2`) with preflight gates; payload CRC + `package-build-id` |
| Kexec handoff flakiness (rtyker reports 1 in 5 on 7.0) | Re-run once on an unclear result before marking No |

---

## 8. Knowledge tooling

- **graphify (code graph):** built with `graphify extract . --code-only` (gitignore-aware; 205 code files → 1 242 nodes, 2 666 edges, 92 communities). Useful lookups:
  - `graphify def cpu_quiesce_gate` → `releases/release-1.0/loader-source/linux/ps4-kexec-common/linux_boot.c:393`
  - `graphify def prepare_boot_params` → `linux_boot.c:107`
  - `graphify callers early_hdd_logs`, `graphify god-nodes`, `graphify query "baikal quiesce"`
  - Limits: the 105 `.patch` / `.fragment` / `.md` files have no extractor, so kernel patches and docs are **not** in the code graph. A full (LLM) `graphify extract` or `graphify add` is needed to bring docs in.
- **Suggested setup:** run it into `graphify-out/` in the repo (add to `.gitignore`), `graphify hook install` for post-commit refresh, and use `graphify save-result` after each console verdict (as `ps4-linux-pro` already does), so `graphify reflect` builds a lessons file.
- **Living docs remain the source of truth:** experiment log, CLEARLY-BREAKS, the two JSON matrices. Add this roadmap's steps (K1-a′, K1-b′, S1–S4) to `BAIKAL-REMAINING-TEST-MATRIX.json` when they start.

---

## 9. Research: what other projects know (2026-12-21)

| Source | Finding | Use here |
|---|---|---|
| [feeRnt/ps4-linux-12xx](https://github.com/feeRnt/ps4-linux-12xx) compatibility table | CUH-7216B (Pro, Baikal) supported on **5.4.247** only; archived 5.15 Baikal branch "doesn't work"; newest tag `v6.15.4__crashnt-4.8.3` is Aeolia/Belize | Confirms K1 (5.4) as the main track |
| [X-F1REBALL-X/PS4-Linux](https://github.com/X-F1REBALL-X/PS4-Linux) | `bzImage-baikal-7.0.8` (rmux) works on Slim CUH-2116A; Baikal Pros "depend on the motherboard", untested. Use `linux-1024mb.elf`. "A black screen for a minute or two is normal." LED white→blue within ~15 s = kernel started; white past 20 s = wrong kernel | Loader/VRAM 1024 as default; **wait ≥3 min** before power-hold (FN-G) |
| rmux Baikal 7.0 port (BiteYourConsole, LS forums, May 2026) | Changes: ICC IRQ hardening, Liverpool/Gladius MSI, **deadline on the x86 calibration loop "to prevent hangs"**, **limited EMC timer stabilization reads**, xHCI Aeolia fixes. Open bug: false USB over-current drops rootfs. Wants UART testers | Led directly to **0002r** (§ 10) |
| [odiecay #108](https://github.com/odiecay/android-tv-ps4/issues/108) | Baikal Slim: ATV b132 dies after handover; **Strawberry 7.3.4** (`gitlab.com/rmuxnet/linux`) + feeRnt initramfs + ArabPixel `linux-1024mb.elf` boots to the rescue shell with `amdgpu.dc=0 console=uart8250,mmio32,0xC890E000 console=tty0 pci=nocrs intremap=off video=HDMI-A-1:1920x1080@60D` | S2 reference kernel; note that this uses UART console on a Slim (our b188 ban on builtin earlycon stays for the Pro) |
| [odiecay #2](https://github.com/odiecay/android-tv-ps4/issues/2), [#89](https://github.com/odiecay/android-tv-ps4/issues/89), releases | Maintainer: Baikal consoles "still going black after the handover", no Baikal console has reached Android. Upstream **v0.1 (Android TV 16) ships Linux 7.2.11** | 6.15 is no longer upstream's kernel line |
| Strawberry `arch/x86/platform/ps4/calibrate.c` | Baikal branch: reads real BAR4 from PCI `00:14.4`, register `0x18` at `BAR4+0x9000`, **no start/reset writes on Baikal**, every loop bounded (10 000-read stabilise, TSC deadlines) | Basis for 0002r; a later 0002s can port this measuring code if the default TSC is ever a problem |

Best practices adopted from these sources: `linux-1024mb` loader with VRAM 1024 for the reference path; cold AC power before trusting any GPU result; wait several minutes before a power-hold; repeat a "No" once (rtyker reports ~1 in 5 kexec handoffs fail on 7.0); prefer a kernel the community has seen boot this board.

## 10. False-negative audit (2026-12-21)

| ID | Verdict in the log | Problem | Status |
|---|---|---|---|
| **FN-A** | K1-a (b253), K1-b (b254): "5.4 also dies here" | `runtime-probe/init` scanned for `sd*27` once, with no wait, and sysrq-rebooted after 2 s. Baikal SATA appears seconds after `/init` (R2 init sleeps 10 s) | **Confirmed by code; fixed** (probe now polls up to 45 s, logs the skip reason to kmsg/tty0, holds 20 s before reboot) |
| **FN-B** | Every Android `/init` run: kmsg "early_hdd_logs: failed after 15 attempts" | `/run/androidtv-ps4/bootstrap-synced` was checked but never written anywhere | **Confirmed; fixed** (marker written on success) |
| **FN-C** | R2 b226–b236 "No bootstrap" (incl. b229 *configure_vram only* = No) | R2 rescue init could not log to ATV paths until O3 (b237). b229 = No and b239 = Yes ran the **same** G2 quiesce | **Confirmed:** pre-b237 R2 verdicts are LED-only; L3, L4, C1, C2 and b229 are unproven, not ruled out |
| **FN-D** | GPU knobs: dpm0 (b259), aspm0 (b263) "No"; runpm0 (b265) "Yes" | Each `sdma0 -110` came right after a run that hung or touched the GPU, with no cold AC power recorded; b267 showed byte-identical b265 assets flip Yes→No on a dirty GPU, and b239 got HDMI **without** runpm0 | **Confounded:** treat dpm0/aspm0 as untested and runpm0 as unproven. Protocol fix: cold AC unplug ~30 s before every GPU-sensitive run |
| **FN-E** | 6.15 "dies pre-`/init`" (b240–b252, b266, probes b178/b198–b201) | Observation needed SATA + dm-crypt + UFS (logs), Gladius HDMI (screen) or ICC (LED), none of which is proven on 6.15 Pro | **Most likely true, not proven.** Add an independent channel: netconsole needs a builtin NIC (5.4: `ps4_gbe` builtin; 6.15: `psx_mts_net` is a module) |
| **FN-F** | Every "No" | One launch per hypothesis; kexec handoff can fail intermittently | Repeat a "No" once when it would close a bucket |
| **FN-G** | LED/power-hold verdicts | No record of how long each run was given; 7.x Baikal docs say 1–2 min of black is normal | Wait ≥3 min before power-hold; record the wait in the log row |
| **FN-H** | All 6.15 buckets "closed" | No experiment ever touched `ps4_calibrate_tsc`, the one early path that provably differs (below) | **Tested b272 → No** (not sufficient alone) |

**FN-H detail.** Every working neocine 5.4 kernel log on this console (`tmp/ps4-android-tv-check-*/…kernel.log`, 9 boots; and linux-pro logs) shows `ps4: Unable to measure TSC frequency, assuming default.` with **no** "EMC timer" line before it. In 5.4 `calibrate.c` that combination only happens when `ioremap(EMC_TIMER_BASE)` returns NULL that early, so 5.4 **never touches** the EMC block. The 6.15 tree switched to `early_ioremap()`, which succeeds. It then writes `EMC_TIMER_ON_OFF`/`RESET_VALUE` at `0xc9009000+` (our header comments this block as the "Baikal WDT"), and spins in two loops with no timeout, inside `setup_arch()` → `tsc_early_init()`, before console, southbridge or ICC. That matches the white-LED signature, and it is exactly what rmux had to fix for Baikal 7.0. **0002r** (`releases/release-1.0/kernel/baikal/0002r-ps4-baikal-calibrate-54-parity.patch`) restores 5.4 behaviour (default TSC; `lapic_timer_period` still set) and adds `ps4_emc_calibrate=1` for a later A/B.

## 11. Work done 2026-12-21

| Item | Files |
|---|---|
| 0002r kernel patch + build wiring (also on the fast path) | `kernel/baikal/0002r-…patch`, `scripts/android-tv-kernel-baikal-build.sh` |
| Probe init: disk wait, skip reasons, 20 s hold (FN-A) | `runtime-probe/init` |
| Android init: amdgpu after first HDD log (F6); `bootstrap-synced` marker (FN-B) | `runtime/init` |
| android-pro cmdline/contract aligned to linux-pro (F4) | `kernel/baikal/bootargs.baikal.txt`, `boot-profile.android-pro.json`, `baikal-cmdline.fragment` |
| New `android-pro-54` profile; profile lib reads sources from each contract | `boot-profile.android-pro-54.json`, `bootargs.baikal-54.txt`, `vram.baikal-pro-54.txt`, `scripts/lib/atv-boot-profile.sh`, `scripts/android-tv-build-live.sh` |
| K1-0 kernel build script (5.4 + Android kconfig) | `scripts/android-tv-kernel-neocine-android-build.sh` |
| Test venv (`.venv/`, pytest) — unit suite passes; legacy C tests need Linux (`sys/statfs.h`) | `.gitignore` |
| Restore script robust to shared-folder ownership | `scripts/android-tv-restore-full-initramfs.sh` |
| b272 stamp: G2 loader (`ATV_MINIMAL_STOCK_BAIKAL 0`), SFO 01.82 | `source/build-id.h` |
also main app icon should also s

## 12. Next goals after Android TV boot (2026-12-26)

Android TV boots and plays Spotify (quota2 build: `xt_quota2` built into the K1 5.4 kernel). Root over adb (10.0.1.6:5555) and dropbear SSH (`scripts/ps4-android-ssh.sh`).

| # | Goal | State / first step |
|---|---|---|
| T1 | **TV remote over HDMI-CEC** (RX only) | **Status 2026-12-27 23:30: open; the route from the EMC to the OS is the gap.** Signal path: TV remote → TV → CEC wire → MN864729 bridge → I2C owned by the EMC (its own firmware task reads the bridge) → ICC → APU; the bridge is not wired to the APU. Watch with the user pressing Up/Down/Left/Right/OK/Back (one key about every 4 s, `atv-icc-cq-peek`, 1 Hz, read-only): CQ `0x8061` changed only on a fixed ~14.6 s beat (39.2, 53.8, 09.4, 23.9, 39.5, 54.1, 08.7, 23.2 s) with `0x806a` pulsing 0x09, and `0x8062`/`0x8063` stayed 0: periodic traffic or an EMC refresh, not per-key data (corrects an earlier "changes per key" reading). The kernel log covered the whole watch (uptime 763–882 s inside 528–1438 s) and has no `icc:` line; the Baikal ICC driver logs every unhandled EMC event (`icc: event arrived, not yet supported` + dump, `drivers/ps4/ps4-bpcie-icc.c` `handle_event`), so the EMC sent the APU no event for the presses. Orbis does take TV-remote keys with HDMI Device Link on (psdevwiki HDMI page, user guides), so a route exists under Orbis. **2026-12-28: proven on this TV under Orbis** (user): Bravia Sync drives the PS4 menu and even some games with the TV remote, so the TV sends the keys and the EMC hands them to Orbis. fail0verflow ("PS4 Aux Hax 4", 2018) names the EMC firmware's receive path: `doRecvInterruptEvent` → `getRecvMsg` (I2C 0x7A regs 0x61/0x62/0x63/0x69) → `CecAn_analyzeMessage` → `sendCecMsgReceiveEventNotify(…, msg, len)` for an accepted message, and CEC can be forced on with ICC commands sent to the EMC. ICC events do reach our kernel (the power button is event 0x08:8010) but no CEC event ever has (no `icc:` line in any saved log, Linux or Android): the EMC pushes CEC only to a subscriber the OS registers, or the subscription does not survive our handoff. **Next:** log the ICC requests Orbis sends while "Enable HDMI Device Link" is toggled and remote keys are pressed: a pass-through version of the kexec's `icc_query_nowait` hook (offsets already in `loader-source/linux/magic.h`), printing major/minor/payload to the Orbis kernel log, delivered through GoldHEN's payload loader in a separate session, never in the boot path. linux-pro `ps4-cec` soft-NACK calls `cec_transmit_attempt_done` under `adap->lock` → self-deadlock (claiming a logical address hangs in D state). **Then:** find how Orbis receives the keys from the EMC (an ICC request Orbis polls with, or an EMC state Orbis sets that the kexec handoff loses), or fix the driver to complete from a work item. Kept out of the overlay until proven (guardrail). **Never TX** (unknown kick wedged ICC). |
| T2 | **Use all RAM** (zram part DONE: 1 GiB zram swap active since b294, checked live on b305) | Linux 6.83 GiB + VRAM 1 GiB carve-out = all 8 GB GDDR5 (DDR3 1 GB belongs to southbridge). ZRAM 1 GB configured but `SwapTotal 0` → enable zram swap at boot. Then measure VRAM 512 MB / 1 GB / 2 GB vs GTT 3 GB. |
| T3 | **Full APU** | CPU 8/8 Jaguar cores at ~2.09 GHz (fixed, no cpufreq) = full. GPU: no `pp_dpm_*` sysfs → verify GPU clock and **36 CU Neo vs 18 CU base mode** (dmesg CU line at boot, debugfs amdgpu info), then glmark2/GPU benchmark. |
| T4 | SSH on every boot | **LOW PRIORITY (user, 2026-12-27):** SSH already works on demand via `scripts/ps4-android-ssh.sh` (starts dropbear over adb root). b288 showed the rc service can break boot; revisit later, alone, start-after-LAN (`disabled` + `on property:sys.boot_completed=1`). |
| T5 | Bluetooth stack | **SOLVED 2026-12-27 (live on b299, automated in b301):** EMC power-cycle from Linux (ICC 5/0 OFF then ON) + mwifiex card reset → fresh firmware → BT on. **Pairing (corrected 2026-12-28):** power-save off was not the fix; the chip refuses authentication while link-setup commands are pending and Android sends it ~19 ms after the connection, so b309's overlay `libbt-vendor` holds authentication until the link is set up and turns sniff off (BAIKAL-WHAT-WORKS Bluetooth row). Strict boot order: `atv-bt-power` (exec_start, post-fs-data) → Wi-Fi handoff → framework. History: **Root cause (2026-12-26):** Marvell 88W8897 (SDIO 02DF:912E, `btmrvl_sdio`) — Linux inherits Orbis FW 15.130.11.p32 (`WLAN FW already running! Skip FW dnld`); btmrvl `module_cfg_cmd(f1)` times out → hci0 never finishes setup → vbt HAL "no HCI device" → BT off. **2026-12-27:** the mwifiex debugfs reset re-enumerates the card but does NOT cut power (FW stays), and the 5.4 sd8897 entry has no FW reset register, so only the loader `kern.wlanbt(0x2)` (`ATV_WLANBT_RESET`) can help — never tested cleanly (b234/b235 failed; b283/b284 failed from long stamps). b297 (`ATV_WLANBT_RESET 1` alone vs b296) died pre-/init twice; b298 died the same way with b296's exact boot files, so the wlanbt verdict is unproven (kept off). **b299: Linux-side heal ported from ps4-linux-pro** (rebind only SDIO fn2 + Wi-Fi power-save off; see BAIKAL-WHAT-WORKS). **Loader comparison (2026-12-27, disassembly of linux-pro `linux-1024mb.elf` `kexec_1100`):** stock = IOMMU off → `disableMSI` on Baikal funcs 0–7 → VRAM → GPU reset (same writes as ours), hook = `wlanbt(2)` → ACPI fix → rendezvous. Ours lacks only the MSI step and wlanbt. The quiesce matrix that "ruled out" MSI ran on 6.15 (never /init on any loader), so MSI-off is untested on K1. `ATV_STOCK_BAIKAL_MSI` (default 0, loader byte-identical: sha 9fd4954c) adds it. Next announced experiment: full stock parity (MSI + wlanbt) — targets both the dirty-state deaths and Bluetooth (fresh Marvell FW). linux-pro's non-MINIMAL loader resets wlanbt and Arch boots, so the difference lies in what else that path does; next: compare the two loader paths offline, or reset the card from Linux (power control) instead of the loader. Also: `libatv-bluetooth-sd8797.so` shim only matches 02DF:912A. |
| T6 | ps4_gbe log spam | `linkctrl`/`txwatch` debug lines every ~3 s flood dmesg (boot log rotated out). Quiet the driver debug. |
| T7 | Unknown root "optimizer" | **Found 2026-12-27 (b307):** the base image's `/vendor/brtdtv/` scripts, sourced as root by `/system/etc/init.sh bootcomplete` (an init exec, 106–121 s): `tweaks.sh` (ARM cpuinfo bind over `/proc/cpuinfo`, night mode, animation scales, native bridge, render props, **`pm disable` + `pm enable com.android.bluetooth`**), `tweaks2.sh` (the Portuguese `*_boost.log` writer: dirty ratios 80/50, `sync` + `drop_caches`, MTU 1000 then 9000, IGMP max 2 groups, IPv6 off, thermal trips 99999, `max_cached_processes=4`, `persist.mac`), `mount.sh` (lazy-unmounts every sd/hd/vd/nvme mount, sleeps 2 s, mounts USB FAT/exFAT/NTFS), `block.sh` (also an rc service: edits Play Store databases to block GMS updates, blocks KernelSU traffic). **Decision (b307):** PS4 copies of tweaks.sh / tweaks2.sh / mount.sh in the HDD overlay keep what the image needs and drop the harmful parts (see the b307 row in BAIKAL-BOOT-EXPERIMENT-LOG). Still open, each a separate decision: IPv6 off, `max_cached_processes=4` (persisted setting), block.sh (Play/GMS update policy, T14). The ARM cpuinfo bind fails harmlessly (no source file). |
| T8 | Commit b281 quota2 work | Uncommitted in tree (other session); commit with docs once that session is done. |
| T9 | Apps | Facebook / Instagram sideload (APK source decision pending); scrcpy installed in `tools/scrcpy/` for mouse/keyboard control from the Mac. |
| T10 | **Proper PS4 Pro identity** | Now reports "Pixel 10 Pro XL / mustang" (deliberate, for Play/GMS device checks), serial `ps4<random>` (per-install ID by design, no real serial). Goal: Settings → About shows Sony PlayStation 4 Pro (CUH-7216B), AMD Jaguar 8-core 2.1 GHz, Gladius/Neo GPU 36 CU, 8 GB GDDR5 (6.8 GiB + 1 GiB VRAM), real console serial (pass from Orbis launcher via cmdline → `ro.serialno`?). Keep the fingerprint props Play checks; change only display-facing props (device name, marketname, `ro.soc.*`, About strings) and test Play Store after each change. |
| T11 | **Same logger/emitter as ps4-linux-pro** | Adopt linux-pro LOGGER-ONLY rule (`docs/PS4-BOOT-LOGS.md` there): every HDMI line via one emitter (`ps4-boot-log.sh` / `ps4_blog_emit`) in `[YYYY-MM-DD HH:MM:SS] >>> message` with Nazky colours, same events mirrored to one SoT file (`system/boot/ps4-boot.log` style) — no raw printk spam (`loglevel` low in logs mode, `fbcon=scrollback`), no bare `printf` to `/dev/console`. Apply to runtime `init` + `androidtv-ps4-start` (+ `ps4_gbe` debug quieted, T6) so the whole boot reads like linux-pro's. |
| T12 | Games | Hill Climb Racing (TV + gamepad) via APKPure for now; Play Store needs a Google account signed in on the TV (none yet). Candidates: Asphalt 8, Beach Buggy Racing, Riptide GP: Renegade, Crossy Road, Sonic Classic. |
| T13 | **Storage I/O stalls** | userdata = loop image on UFS2 on dm-crypt on PS4 HDD, `loop2 dio=0` → double page cache + writeback stalls. 2026-12-26: GMS data clear + 3 APK installs → 692% iowait, load 20, 2.5 s per key event, `system_server_pre_watchdog`. Try loop direct-io (UFS may lack O_DIRECT → test on spare loop first), larger `dirty_*` / `read_ahead_kb` tuning, or ext4/f2fs on a dedicated partition. **Root cause found 2026-12-27 (b307):** the image's tweaks2.sh set `vm.dirty_ratio 80` / `dirty_background_ratio 50` at boot completion (up to ~5 GB unwritten, so one fsync on the loop image waits seconds) and ran `sync` + `drop_caches`. b307 drops both and `atv-storage` bounds writeback at post-fs-data (16 MiB background / 64 MiB limit, kill switch `persist.atv.writeback 0` for a same-build A/B) and logs iowait over the first minute after boot. Loop direct-io stays a later test. **b307 result:** writeback is no longer the problem (2 MiB unwritten) but iowait was 78 % in the first minute: reads. System is an ext4 image (loop1) inside a squashfs (loop0) inside a file on UFS2 on dm-crypt, none with direct I/O, and the image set 512 KB read-ahead on every layer. Live A/B: 128 KB read-ahead cut a cold app start's reads about 3× (33–48 vs 87–258 MiB) and its time about 40 % (2.1–3.5 vs 4.2–6.0 s). **fsync (b309):** the /data loop device reported a volatile write cache, so every fsync on /data made the loop driver fsync the whole data.img on UFS2: 74–195 ms idle, 4–16 s while apps write (GMS SharedPreferences histograms). That aborted Bluetooth's 5 s stack stop in its Storage Module on every off/on toggle (7 tombstones) and the audio server's TimeCheck once. b309 sets `write through` on the /data loop device in `atv-storage` at post-fs-data (knob `persist.atv.dataflush 1` keeps the flushes): fsync 28 ms, Bluetooth off 0.94 s and on 0.64 s live on b308. Kernel writeback (30 s) and Android's shutdown still write everything; a power cut can lose the last seconds. |
| T14 | **Google sign-in** | "Something went wrong" (server-side refusal, not password). GSF id registered at google.com/android/uncertified 2026-12-26; needs propagation + reboot. If still refused: inconsistent fingerprint (`google/mustang/mustang:16/...` on SDK 33, "foldable/Android Phone") → consistent Android 13 TV fingerprint (overlaps T10). Google Assistant (katniss, 32-bit via native bridge) SIGABRT during sign-in. |
| T15 | **Wi-Fi + Ethernet together** | **✅ Works since b296 (2026-12-27), no kernel rebuild.** Ethernet = macvlan `atv0`→Android `eth0`. Wi-Fi: HDD overlay `atv_wifi_netns.ko` sets `WIPHY_FLAG_NETNS_OK` on the live wiphy; `atv-wifi-handoff.sh` (init `post-fs-data`) moves the phy into Android's netns, renames to `wlan0`; Android connects (WPA2, 5 GHz, DHCP, internet). A card reset makes a new wiphy → the script reloads the module. **Open:** Android shows RSSI −127 / link speed −1 (signal bars empty); handoff log lines not visible in dmesg → also log to logcat. |
| T16 | TV shortcut apps (no launcher) | `apps/tv-shims/` — tiny LEANBACK_LAUNCHER apps (banner) that start the phone app; Facebook + Instagram installed 2026-12-26. Phone apps: `wm set-ignore-orientation-request true` + `wm set-letterbox-style --aspectRatio 1.01` (upright, ~1070 px wide), persisted via `atv_orient`. adb installs need `verifier_verify_adb_installs 0` after a GMS data clear. |
| T24 | **DualSense speaker + mic in Android** (after T5) | Goal (user, 2026-12-27): use the controller's speaker and microphone for Discord/Telegram calls on the TV. Starts only after Bluetooth (T5) is proven; same delivery approach (HDD overlay modules/HAL/daemon, no initramfs change). See § 12.12. **2026-12-28 live:** speaker heard; mic 91 frames/s with 0 lost; mute button + light PS5 style; buttons handed back to Android. Next: mic into apps (loopback card), daemon in the overlay. |
| T25 | **Mobile Legends (MLBB) performance** | Goal (user, 2026-12-27): optimize Mobile Legends: Bang Bang on the TV. **Live b307:** MLBB is installed with 32-bit ARM libraries only (`lib/arm`), so it runs through ARM translation; check whether an arm64 or x86 build installs instead. Seen live: MLBB (`com.mobile.legends`, Unity) runs; WindowManager logged an input ANR in `MobaGameUnityActivity` (5 s) while other apps started. Investigate: native ABI (x86 vs ARM translation), GPU/driver path (Mesa, frame pacing), CPU governor (8 Jaguar cores at a fixed 2.09 GHz), RAM/zram pressure, storage stalls (T13), in-game graphics/frame-rate settings for 1080p. Measure FPS before and after each change. |
| T26 | **DualSense controls for MLBB** | Goal (user, 2026-12-27): find the best way to play MLBB with the DualSense. MLBB is a touch MOBA without native gamepad support, so this needs a mapping layer: compare an on-device key-to-touch mapper (an accessibility/overlay app, or a uinput daemon that turns pad input into multitouch at MLBB's on-screen button positions: left stick = joystick, face buttons = skills, triggers = attack/recall) against in-game options. The pad works as a standard gamepad today (hid-generic + `Vendor_054c_Product_0ce6_Version_0100.kl`). Universal (any 1080p TV), no Play-account dependency. |
| T27 | **AIDA64 shows incomplete hardware info** (last) | Reported by the user, 2026-12-27: AIDA64 on the TV does not show everything properly. First list exactly which pages and fields are missing or wrong (CPU, GPU, sensors, battery, display, network, Bluetooth), then match each to the Android source it reads (/proc/cpuinfo, /sys/devices/system/cpu cpufreq, thermal zones, hwmon, the GL/Vulkan renderer strings, build props) and fix only what the kernel or overlay can expose honestly. Read-only investigation first, over adb. Universal for every Baikal console. **Checked live on b307:** the image's tweaks.sh tries to bind `/system/lib/arm/cpuinfo` over `/proc/cpuinfo`, but that file does not exist and no bind is active, so it is not the cause. AIDA64 is native x86_64 and reads the real `/proc/cpuinfo`. Next: screen captures of each AIDA64 page over adb, then match every missing field to its source. |
| T28 | **Universal PlayStation-pad driver policy** (DONE, overlay) | New 2026-12-28, proven live on b308. On this frozen 5.4 kernel hid-sony (built in) claims the DualShock 4 over Bluetooth, fails to read its calibration feature report through Android's uhid bridge (all zeros), and tears the device down ("failed to claim input"): no input, no `/dev/hidraw`, so no buttons and no speaker ([[ds4-hidsony-cal-fail]]). Fix with **no boot-file change**: set the HID core's runtime switch `ignore_special_drivers=1` at boot, so every HID device uses plain hid-generic (as the DualSense already does). Live result: the DS4 came up with the stock keylayout (`Vendor_054c_Product_09cc.kl`) on `event9` **and** `/dev/hidraw3`; the test tone was heard. Shipped as the overlay service `atv-hid-policy` (post-fs-data, kill switch `persist.atv.hidgeneric=0`, tests `test_baikal_rules.py::test_hid_policy_*`). Trade-off: in-kernel special HID handling (hid-sony rumble/calibration, wiimote, logitech-hidpp) is off; our userspace pad daemon drives rumble and audio over the raw node instead. Enables T29 and T30. |
| T29 | **DualShock 4 speaker + wired headset mic in Android** | Goal (user, 2026-12-28): DS4 built-in speaker, 3.5 mm headphone-jack output, and the headset-jack mic as Android devices. Needs T28 (the DS4 node). Speaker proven live 2026-12-28 (`atv-pad-audio tone … hidraw3`, user heard it). To add in `atv-pad-audio`: the output 0x11 route byte (0x02 speaker / 0x24 headphone jack) and volumes; the headset mic (arm output byte 2 = 0xA1, SBC/mSBC input reports decoded, see the DS4 protocol notes in § 12.12). Like the DualSense, sending audio switches the pad to its vendor full report 0x11, which silences hid-generic input, so the daemon must re-inject the pad's buttons/sticks/triggers (a DS4 translation beside `ds-pad.h`). The DS4 has no built-in mic (jack only) and no mic-mute button. Universal, hardened, unit-tested; nothing in the overlay until proven live. |
| T30 | **DualShock 3 (Sixaxis) as a standard Bluetooth gamepad with vibration** | Goal (user, 2026-12-28): the DS3 works as a regular BT gamepad with rumble. The DS3 does not do standard Bluetooth pairing (the host writes its BD address into the pad over USB; the pad then opens the HID L2CAP channels itself). With T28 the DS3 (054C:0268) binds hid-generic and gets a node, but sends no input until the host sends its enable report; a small userspace enabler (feature report, `sixaxis_set_operational`-style over hidraw) starts reporting, and rumble is an output report (LED + motors). Needs: a DS3 to test, a USB-pair step or helper, the enabler as an overlay service when a DS3 connects. Stock keylayout `Vendor_054c_Product_0268.kl` already present. Universal, unit-tested, nothing shipped until proven live. |
| T31 | **Android audio-device picker for pad speakers and mic** | Goal (user, 2026-12-28): Android's output picker offers **HDMI / DualSense speaker / DualShock 4 speaker** and the input is **DualSense mic** (the only mic), out of the box. **Output engine proven live 2026-12-28:** point the primary HAL at the `snd-aloop` loopback (`hal.audio.out=pcmC1D0p`) and `atv-pad-audio router` drains the loopback mirror (pcmC1D1c) to the DualSense speaker in real time — real Android sound reached the pad (framework audio captured peak 28006), 0 dropped. **No audioserver restart and no heal:** the HAL re-reads `hal.audio.out` on standby-exit, so the picker script `atv-audio-out` (hdmi\|dualsense) just sets the prop and starts/stops the router through the one logger (kill switch `persist.atv.audiopicker=0`; tests `test_audio_out_*`, `test_pad_audio_router_*`). The router reads ALSA with the SNDRV_PCM ioctls directly (tinyalsa-style, no extra library). **Baked at boot (b309):** the `atv-audio-boot` init service (`late_start`/`oneshot`, started on `sys.boot_completed`) runs `atv-audio-out` once with the saved `persist.atv.audio.out`, so the chosen output comes up out of the box (kill switch `persist.atv.audioboot=0`; tests `test_audio_boot_*`). No heal/watcher: a pad output does not auto-resume on a later pad connect (no connect hook exists; re-apply the picker with the pad connected). Authored + unit-tested; pending its first clean-boot A/B. **Left:** surface the choice in Android's Settings sound picker; the DualSense mic as a selectable input; the DualShock 4 as an output (needs 48 k → 32 k, T29). The mic runs only while an app records, with Opus PLC on a steady 10 ms clock. |
| T32 | **Simultaneous multi-output (output done live) and multi-input audio** | Goal (user, 2026-12-28): more than one output active at once (e.g. TV **and** DualSense speaker together), and multiple inputs (incl. a DS4 wired mic). **Output fan-out proven live 2026-12-28:** rather than Android stream-duplication, the router itself fans one stream out to several sinks — `atv-pad-audio router <hidraw> <hdmi-node>` reads the loopback once and writes both the DualSense (opus) and HDMI (`pcmC0D3p`, PCM) each 512-frame block; `atv-audio-out hdmi,dualsense` selects it. Ran 74.4 s with **0 gaps / 0 underruns** on either card and stopped cleanly on pad disconnect. The two cards run off different clocks (loopback write-clock vs HDA), so a long session can drift to a recovered xrun; an async resampler is the robust fix (later). **Left:** audible double-confirmation by ear (the test pad jumped to a nearby PS5 mid-test); a third output (DS4, needs T29); and multi-**input** (concurrent capture, incl. a DS4 wired mic) via the audio-policy config. Universal, unit-tested (`test_pad_audio_router_*`, `test_audio_out_runs_both_at_once`). |

**Consolidated status:** [BAIKAL-WHAT-WORKS.md](BAIKAL-WHAT-WORKS.md) — what clearly works / doesn't, each row tied to a console boot.

### 12.0 Root cause of b283–b286 (2026-12-27)

**ROOT CAUSE (2026-12-27): build stamp length.** Rebuilding with b281's exact stamp `1.1-b281-quota2` on this account gives an eboot.bin **byte-identical** to b281 (payload SHA `207410a4…`, **1,024,241 B**). My longer stamps (16–26 chars) grew the bundled GoldHEN payload (+32 B → 1,024,273 B) and **b283–b286 all died before /init**, even b286 whose boot files were byte-identical to b281. Kernel, rc file and console-state theories were wrong. **Rule: `ATV_BUILD_ID` stays exactly 15 chars (`1.1-bNNN-xxxxxx`), `ATV_APP_VER` 5 chars; the build refuses other lengths.** **Confirmed: b287 (`1.1-b287-quota2`) boots.**

**Second trigger (b288, 2026-12-27):** an initramfs **repacked on this account** (b281 cpio + one rc service, +176 B compressed) also dies before /init with a correct 15-char stamp. The repack is not byte-reproducible vs b281 (same cpio, different xz output and size). Leading theory: the loader appends its firmware cpio (GPU fw, EDID, HDD key) right after the initrd; if the kernel does not parse it, there is no GPU firmware (no HDMI) and no key (no HDD logs) — exactly the symptom. b289 decides bytes/size vs rc content.

**Size ceilings (b290, confirmed):** initramfs must be ≤ 10,204,968 B and bundled payload ≤ 1,024,241 B (largest proven-booting); b288/b290 and b283–b286 died past them. Enforced by `atv_size_ceiling_guard` in `android-tv-build-live.sh` (override only `ATV_ALLOW_SIZE_GROWTH=1` for diagnostics). Root cause open (loader/kexec layout suspected; KASLR off). To add features: trim dead weight first (6.15 `lib/modules` etc.) or fix the root cause.

### 12.0.1 Pre-ship checklist (mandatory, from b283–b288)

1. Stamp exactly 15 chars, APP_VER 5 chars (guard enforces).
1b. Initramfs ≤ 10,204,968 B and payload ≤ 1,024,241 B (guard enforces).
2. `Bundled GoldHEN payload` size == last booting build (1,024,241 B).
3. Byte-diff every boot artifact vs the last booting build (`bzImage-baikal`, `initramfs.cpio.xz`, `bootargs.txt`, `vram.txt`, `linux.elf`, `kexec/PS4_11_00/kexec.bin`, `eboot.bin`) and list each difference in the build notes.
4. Exactly **one** intended difference per build. A repacked initramfs counts as a change even if the files inside are identical; so does any byte-size change.
5. Keep the last booting PKG on the console as fallback; never remove it before the new one boots.
6. Never call a difference harmless without a boot test.

### 12.1 Verified state (2026-12-27)

| Area | Status | Evidence |
|---|---|---|
| Android TV boot | **Works on b281** | Spotify playback, Google TV home, apps |
| Ethernet | **Works** | macvlan `atv0` → Android `eth0`, 10.0.1.6 |
| SSH / root | **Works (manual)** | adb root + dropbear :22 via `scripts/ps4-android-ssh.sh`; boot service `atv_sshd` reverted (b283–b285 did not boot) |
| Wi-Fi in Android | **Does not work** | `iw phy#N set netns` → EOPNOTSUPP (mwifiex, no NETNS_OK) |
| Bluetooth | **Does not work** | `module_cfg_cmd(f1) failed`; Orbis Marvell FW inherited; driver rebinds do not fix |
| Unified logger (T11) | **Not implemented** | runtime still prints raw printk + mixed `echo`; linux-pro single-emitter not ported |
| b283 / b284 / b285 | **Do not boot** | all pre-/init, no HDMI. b285 = b281 byte-for-byte except `androidtv-ps4.rc` (+3 services) and rebuilt `eboot.bin` |
| b281 re-test | **Boots** | right after b285 → not console state; the rc/eboot difference breaks boot |

**Rule: every file and every change matters.** One change per test build, byte-diff against b281 before shipping, keep b281 on the console as fallback. b283 bundled loader + kernel + rc; b284/b285 still carried the rc + eboot change and failed; I wrongly argued the rc file could not matter.

### 12.2 T17 — Fully utilise PS4 Pro capabilities (note, 2026-12-27)

Goal: Android should use the Pro as a Pro, not as a base PS4. Measure first, change one thing per build.

| Capability | Pro hardware | Now (b281) | To do |
|---|---|---|---|
| GPU compute | 36 CU "Neo", 911 MHz | 36 CU configured (gca_config 4 SE x 9 CU, 8 RB) | **Verify clock** (no `pp_dpm_*`; Orbis-set clock may be base-mode 800 MHz) → read via `amdgpu_regs_smc`/benchmark (glmark2); if base clock, find Neo clock setup in loader/Orbis handoff |
| GPU driver features | GCN with Polaris-era additions (delta colour compression, FP16 packed math) | Mesa radeonsi treats it as `kaveri` (gfx7) → extras unused | Check Mesa/kernel support for Gladius-specific paths; at least confirm no fallbacks to software |
| CPU | 8× Jaguar 2.13 GHz | 8/8 online, ~2.09 GHz fixed | Nothing to tune (no cpufreq); keep all 8 online |
| Memory | 8 GB GDDR5 (+1 GB DDR3 not reachable) | 6.83 GiB + 1 GiB VRAM; ZRAM 1 GB (live; boot service in b283+) | VRAM 512/1024 A/B vs GTT; zram tuning (T2) |
| Video output | HDMI 2.0, 4K60, HDR | `video=HDMI-A-1:1920x1080@60` | Try 2160p30/60 mode + `my_edid` 4K modes; HDR later (Android TV display modes) |
| Video decode | UVD (H.264/HEVC) + VCE | Android MediaCodec uses software codecs | Enable hardware decode (VA-API → Android codec2/OMX path) for smooth 4K/HEVC |
| Storage I/O | SATA HDD (or user SSD) | loop image on UFS on dm-crypt, `dio=0` → stalls (T13) | direct-io / dedicated ext4 partition |
| Network | GbE + Wi-Fi ac + BT 4.0 | GbE only | Wi-Fi netns (T15), Bluetooth FW reset (T5) — **without** breaking boot (b283/b284 lesson) |
| Audio | HDMI multichannel, passthrough | HDMI PCM works | Check 5.1/passthrough for Kodi/Plex |
| Identity | CUH-72xx PS4 Pro | reports Pixel 10 Pro XL | Show real PS4 Pro specs in About (T10) |

### 12.3 Known-good reference timeline — b281 (2026-12-27 02:06 boot, from `logs/dmesg.txt`)

| t | event |
|---|---|
| 0.0 s | `Linux version 5.4.247-neocine-1.1-mts-android` (Dec 23 03:07 build, sha `141d73b9`), b265 cmdline |
| 0.3 s | harmless PS4 noise: legacy timer IRQ, ACPI SCI/PM-timer errors |
| 12.6 s | harmless: i2c-1 (amdgpu bit-bang) `i2c_outb … timeout` |
| **13.18 s** | `fbcon: amdgpudrmfb (fb0) is primary device` → **HDMI text appears** |
| 13.20 s | mwifiex: `WLAN FW already running! Skip FW dnld` (Orbis FW inherited) |
| 13.49 s | `[drm] Initialized amdgpu 3.35.0` |
| 14.89 s | `Run /init` → `PS4 Android TV: init entry 14.57s` |
| ~67–71 s | Android runtime + SurfaceFlinger start |
| 175.9 s | `[Android TV] Boot complete` (Android counts 119.7 s) |

Use: a black screen means death **before 13.2 s** (kernel), not in `/init` or Android. Note: the live `dmesg` ring loses the early boot within ~3 min (ps4_gbe link spam + BpfLoader) — read `logs/dmesg.txt` (snapshot written by `/init`) instead; fixing the spam is T6/T11.

### 12.4 T18 — HDMI after a TV input switch (2026-12-27)

Switching the TV to another input (PS5) for a few minutes → back on PS4: **no signal**, while Android reports connector `connected`, DPMS `On`, display ON. `input keyevent SLEEP/WAKEUP` hung `system_server` (binder transaction stuck, `dumpsys power` timeout). Then `stop; start` (Android framework restart) → boot animation came back (picture restored) **but Android never finished booting** and dropped off the network (no IP, no adb/ssh) → needs a full console reboot. Likely a kernel-side hang in the amdgpu/HDMI path left by the SLEEP/WAKEUP attempt. **Do NOT** use `input keyevent SLEEP/WAKEUP` or `stop; start` for HDMI recovery; until a safe method is found, recovery = full reboot. Fix idea: on HDMI hot-plug re-assert, force a full modeset (or restart the composer) from a small watcher; check whether `cmd display set-user-preferred-display-mode 1920 1080 60` (run just before) played a part.

### 12.5 T19 — Boot time (from the b281 boot, 2026-12-27)

| Phase | Time | Cause | Fix idea (one per build, A/B vs b281) |
|---|---|---|---|
| Orbis launcher stage 7 → 9 | ~19.4 s | 12 s "handoff in" countdown + HDMI/HDD snapshots + display release | shorten countdown to ~1–2 s, keep the pre-jump log write (**launcher change — wait for b286 result, eboot may be fragile**) |
| Kernel 2.97 → 12.57 s | **9.6 s silent** | a blocking initcall/probe between TSC switch and `xhci_aeolia` AHCI (Baikal SATA PHY / bpcie?) | diagnostic build with `initcall_debug` to name it, then fix |
| Kernel initramfs unpack | 1.5 s | 28 MB xz initramfs | smaller initramfs / faster codec (later) |
| Android `init.sh bootcomplete` | **106–121 s** (b301/b302/b305) | an init exec of the base image: it holds init's queue at boot completion while the brtdtv tweaks run (`sync` of up to GBs of dirty data, `drop_caches`, `pm`/`settings` calls, mount.sh's 2 s sleep + blkid) | b307: lighter PS4 copies of the tweaks; `atv-boot-times` logs the hold time each boot |
| `/init` 14.9 → 25.4 s | ~10.5 s | early HDD-log sync opens+mounts the encrypted HDD, then closes it | run it in the background or keep the mapping for the start script |
| Start script storage 25.4 → 36.4 s | ~11 s | opens+mounts the encrypted HDD **again** | reuse the `/init` mapping (one open instead of two) |
| Android 41.4 → 175.9 s | ~135 s | package scan / GMS on the slow loop-on-UFS-on-dm-crypt storage (T13), fbcon log printing | T13 storage fix; quieter console once T11 logger exists |

Realistic first wins: ~15 s (countdown) + ~10 s (single HDD open) + up to ~9 s (kernel gap) ≈ 30–35 s of ~3.5 min, before touching storage.

### 12.6 T11 — Unified logger: requirement + port plan (2026-12-27)

**Requirement (user):** every log line goes through one logger/emitter and is auto-formatted, **even when something goes wrong**.

**Source to port:** ps4-linux-pro `scripts/linux-postinstall/ps4-boot-log.sh` (695 lines): `einfo` / `ewarn` / `eerror` → `[YYYY-MM-DD HH:MM:SS] >>> msg` (cyan/yellow/red) to tty0/tty1/console + one SoT file; minimal fallback formatter before helpers are sourced; quiets raw printk (`1 4 1 7`); wall clock from an Orbis UTC epoch so stamps are not 1970.

**Plan (each step = its own build, 15-char stamp, A/B vs b281):**
1. Add `atv-log.sh` emitter to the initramfs (no callers yet) — proves the initramfs change alone boots.
2. Route `runtime/init` through it, with EXIT/ERR traps that format the failing stage; SoT = `logs/boot.log` on the HDD (same file continues from Android start).
3. Route `androidtv-ps4-start` / `autoboot.sh` through it.
4. Quiet raw printk on HDMI only after the emitter is proven (keep `dmesg.txt` snapshot).

**Risk:** linux-pro passes the Orbis epoch on the kernel cmdline. Adding cmdline text changes what the launcher bundles — b283–b286 showed payload-length changes can break boot. Get the clock another way first (e.g. from the HDD log file times or `/user` timestamps), or A/B the cmdline change alone.

### 12.7 T20 — Build speed on the Mac / Docker (2026-12-27)

| Step | Now | Cause | Fix (must produce byte-identical artifacts) |
|---|---|---|---|
| K1 kernel | ~31 min | `rsync --delete` into the build volume wipes all `.o` each run → full rebuild; x86 under Rosetta; `--cpus 4 -j4` of 10 cores | out-of-tree `O=` build dir so objects persist (incremental, same gcc); `-j8`+ / more Docker CPUs & RAM |
| helper containers (repack, tv-shims, CEC, apkeep) | 1–3 min each | `apt-get update/install` every run under emulation | one pre-baked tool image (aapt, apksigner, dx, android.jar, jdk, PIL, build-essential, xz) |
| release / PKG | 5–8 min | 3 GB PFS build + signing, copies | measure; keep intermediates on a volume |

Verification rule for every speedup: build old way and new way, `atv-diff-vs-known-good.sh` must show identical boot artifacts. **Not without a boot test:** native arm64 cross-compiled kernel (3–5× faster, but a different kernel binary).

### 12.8 T21 — Smaller "boot-only" update PKG (2026-12-27)

PKG 2,977 MB = `system.sfs` 2,154 MB + `bundled-apps.sfs` 721 MB (both squashfs, already compressed → recompressing gains ~nothing) + `libgallium` 32 MB + `ndk-translation` 17 MB + ~55 MB that test builds actually change (kernels, initramfs, launcher, boot files).

Idea: a boot-only update PKG (~60–100 MB) without the unchanged big images → upload and Package Installer in seconds instead of minutes. Blocker: the launcher opens **every** asset from `/app0/assets` at start (`source/install-prebuilt.c` ~l.498) and the copy step already skips verified files (`*.verified` markers). Needed: if an asset is absent from the PKG but `/user/app/ps4-android/<asset>` + `.verified` matches the expected version, use it. That is an `eboot.bin` change → its own build + boot test; full PKG stays the first-install / fallback path.

### 12.10 T23 — Frozen initramfs, runtime on the HDD (2026-12-27)

Rule from ps4-linux-pro: the initramfs is boot code. It brings up HDMI, unlocks the HDD and hands off; the system lives on the HDD. Our Android runtime (start script plus 32 files in `opt/androidtv-ps4/`) lives inside the initramfs, so every tweak changes the boot bytes. b292/b293 died with a *smaller* initramfs, and b286 with b281's exact initramfs but a payload 32 B bigger. Byte-exact layout luck is not a rule we can follow. Plan:
1. One final initramfs change, a stage-2 hook: after `/mnt/ps4-user` mounts, `exec "$installation/runtime/androidtv-ps4-start"` if present, with assets from `$installation/runtime/opt/androidtv-ps4/`; otherwise keep the built-in copies.
2. The PKG installer copies `runtime/` to the HDD; manifest + CRC checked like other boot files.
3. Freeze: `atv-build-k1.sh` refuses any initramfs whose sha differs from the frozen one (single source: `atv-boot-limits.env`).

### 12.11 T22 — HDMI first (2026-12-27)

The user wants HDMI initialised first. Baikal has no pixels before amdgpu → fbcon (~13 s). The K1 kernel already has `X86_SYSFB` + `FB_SIMPLE` + `FB_VESA`. The loader can fill `boot_params.screen_info` with the Orbis framebuffer that is still scanning out (LFB base, 1280x720x32, stride), and simplefb then shows the kernel console from about 1 s. This is a loader change, so build and test it alone with byte checks.

### 12.13 First-attempt boot, even from a dirty console: how ps4-linux-pro does it (checked 2026-12-27)

User goal: "boot with 100% success rate even on dirty, we achieved this with linux". Android and Linux stay separate: own images, own folders, never mounted in each other's place, no USB stick ever.

| Step | ps4-linux-pro (Arch, reliable even right after dirty ATV runs) | Android TV (pre-/init deaths with byte-identical files) |
|---|---|---|
| 1 Launcher | Full FS permissions → write launch intent + boot files to its own folder → verify initramfs → boot-stack check | Verify/install boot files (own folder) |
| 2 Payload | **Unmodified ps4-linux-loader v25.2** `linux-1024mb.bin`, 329,088 B, one binary for every firmware, sent to GoldHEN BinLoader 127.0.0.1:9090 | Our forked kexec (custom ATV_BOOT_* protocol, reports, early scratch), bundled payload ≤ 1,024,241 B, also sent to 9090 |
| 3 Hand-off | Loader's `kexec_load`, then Orbis's own shutdown (`SceSysCoreReboot` event cancel + `kill(1, 30)`); the ICC hook takes over at the end of shutdown | Same trigger (evf_cancel + `kill(1, 30)`) |
| 4 Hook cleanup | `wlanbt(2)` → ACPI fix → CPU rendezvous → IOMMU off → **MSI off on Baikal functions 0–7** → VRAM → GPU soft reset + HDMI audio | MINIMAL: ACPI fix → rendezvous → IOMMU off → VRAM → GPU soft reset + HDMI audio. **No MSI off, no wlanbt** (flags `ATV_STOCK_BAIKAL_MSI`, `ATV_WLANBT_RESET`, both 0) |
| 5 Kernel/cmdline | neocine 5.4.247 family; `acpi=noirq clocksource=tsc amdgpu.dpm=0 libata.force=noncq` | K1 (same family, Android kconfig); those four tokens are absent (b273 with them = self power-off) |

The stock loader's boot-file order is /mnt/usb0, /mnt/usb1, /data/linux/boot (Arch's), /user/system/boot. Plan (announced boot experiment, alone in its build, b301 result first): run the stock v25.2 loader code path for Android. Either (a) its exact bytes with only the boot-folder path changed to an Android-only folder of the same length (Arch untouched), or (b) our fork at stock parity (MSI + wlanbt on), which first needs the payload to fit. (a) is the path linux-pro proves and removes the 1 MB payload ceiling.

### 12.12 T24 — DualSense speaker and mic in Android (goal, 2026-12-27)

User goal: after Bluetooth (T5) is proven, do it "same as in linux for ps4": the DualSense's speaker and microphone (and the DualShock 4 speaker) work in Android TV, for voice calls in Discord, Telegram and similar apps.

**Proven reference (sibling repo ps4-linux-pro, 2026-12-22, on hardware, same K1 5.4 kernel):** `docs/PS4-DUALSENSE-AUDIO.md` + daemon `scripts/linux-postinstall/ps4-dualsense-audio.py`. DualSense CFI-ZCT1 (054C:0CE6): speaker heard, mic 30 s continuous. Bluetooth has no A2DP/HFP on the pad; audio is Opus inside vendor HID reports on the pad's hidraw node, each BT output report ending in CRC32 over `0xA2`+report:
- Speaker: output report 0x36, 398 B, one per 512/48000 s; config sub-packet `0x91` (mask `0xFE` speaker, `0xFF` speaker+mic), state `0x90`, haptics `0x92`, speaker `0x93` + 200-byte Opus frame (48 kHz, 10 ms, CBR 160 kbit/s); setup report 0x31 (volume, path, preamp byte 40=0x02); 24 silent reports before audio.
- Mic: input report 0x31 with low nibble of byte 1 = 2; bytes 3..73 = one 10 ms mono Opus packet; flows only while 0x36 reports with mask `0xFF` keep coming.
- DualShock 4 v1/v2 (05C4/09CC): speaker only, 32 kHz, same daemon.
- USB: standard USB Audio Class card, no daemon needed.

**Android port (same delivery approach as Wi-Fi: HDD overlay, no initramfs change):**
1. Daemon: port the protocol to a static native binary (C + static libopus, unified logger), started by an init rc on a Bluetooth DualSense/DS4 hidraw (Android's BT stack creates it through uhid). Keep the linux-pro timing rules (512-frame pacing, 2 s idle stop, mic on only while recorded).
2. Audio plumbing (PulseAudio's role on Arch): give Android a speaker sink and a mic source, e.g. `snd-aloop` loopback cards (build in `atv-runtime-modules-build.sh` if the K1 config lacks it) exposed through the existing `audio.usb`/primary HAL policy, or a small audio HAL. Choose after a live test.
3. Verify USB first on the console: `/proc/asound/cards`, then a Telegram/Discord call (`SND_USB_AUDIO=y`, `HID_SONY=y`, Android ships `audio.usb.default.so`).
4. Rules: universal for every Baikal console and pad, unified logger, unit tests, nothing in the overlay until proven on the console.

**Live facts (b299 session, 2026-12-27, DualSense paired over Bluetooth):**
- `CONFIG_SND_ALOOP` is not set in K1: build `snd-aloop.ko` with `atv-runtime-modules-build.sh` (MODVERSIONS off, as for the Wi-Fi modules).
- `CONFIG_UHID=y`, `CONFIG_HIDRAW=y`: the pad appears as `/dev/hidrawN` (0005:054C:0CE6, hid-generic), owner system, mode 660.
- `/system/lib64/libopus.so` exists. The audio HALs are `audio.primary.x86_celadon`, `audio.usb.default`, `audio.r_submix.default` and `audio.bluetooth.default`. ALSA has a single card, HD-Audio Generic (HDMI).
- Plan: snd-aloop card → daemon bridges loopback PCM ↔ Opus HID reports; Android sees the loopback card as a USB headset (`audio.usb` with card/device), so calls route to it.

**Progress 2026-12-27 (b307 session):**
- Step 1 shipped earlier: the `snd-aloop` card (`atv-audio-loopback`, card 1 "Loopback") loads on every boot.
- `releases/release-1.0/tools/atv-pad-audio/atv-pad-audio.c`: the C port of the proven protocol (same report bytes, Opus 48 kHz CBR 160 kbit/s 10 ms, SBC 32 kHz bitpool 25, 512-frame pacing, preroll 24/4), static with libopus + libsbc (`atv-pad-audio.libs`). Live-proof commands: `probe`, `tone [s] [hidrawN]`, `mic s OUT [hidrawN]`. Experiment tool: not in the overlay until the console proves it.
- ~~Android-specific trap: hid-generic turns report 0x31 into phantom presses.~~ Wrong for Android (corrected 2026-12-28): the pad's Bluetooth descriptor calls 0x31 vendor data, so hid-generic makes no input from it at all (no phantom presses, but no buttons either); the phantom presses were Linux's hid-playstation (ps4-linux-pro, Wine).
**Progress 2026-12-28 (live on b308 + b309 overlay candidates):**
- **The pad starts in its basic report 0x01** (10 B: sticks, hat, 14 buttons, triggers). It is the only report hid-generic turns into input, and it has **no mic mute bit**. Any output report 0x31 or 0x36 switches the pad to its full report 0x31 until it reconnects. From then on Android gets no input from hid-generic, so the speaker and mic commands also silence the pad's buttons. Whoever switches the pad must hand its input back.
- `atv-pad-audio pad SECONDS [hidrawN] [OUT]` does this (logic in `ds-pad.h`, unit tests `tests/unit/test_pad_mute.py`). It sends one 0x31 (mute light + mic power only), reads full reports from hidraw, and writes button, stick, trigger and hat changes into the pad's own event node with hid-generic's codes (BTN_GAMEPAD+i, X/Y/Z/RZ, RX/RY, HAT0X/Y). Android keeps one device with the same key layout and player number. No EVIOCGRAB: a grab would hide those events from Android. Live: D-pad navigation worked through it.
- **Mute, PS5 style:** a press toggles; muted = light on (state byte 8) and the pad's mic powered off (byte 9 bit 4, enabled by byte 1 bits 0–1). While the mic streams, every 0x36 carries the light, and the daemon writes silence while muted. Live: speech peaked at 16086–18370 unmuted; muted gave exactly 0.
- **Mic rate:** 42/s with Android's sniff mode, 88–96/s with sniff off (b309 `libbt-vendor`); 0 reports lost on the air (byte 1's high nibble counts every 0x31 input report). The pad's frame rate follows our 0x36 rate (93.75/s gives about 91/s), so the Android side needs packet-loss concealment on a steady 10 ms clock.
- **Speaker:** a tone heard on the pad (492 reports, 0 dropped).
- Next: one daemon owns the pad (input, mute, mic on demand while Android records from the loopback card, speaker later), run from the overlay when a DualSense connects. Android's tinyalsa primary HAL reads `hal.audio.in.mic` (a card for the built-in mic), so the plan is: daemon writes the pad's mic to `pcmC1D0p` and `hal.audio.in.mic=pcmC1D1c`.
- Routing plan: media must stay on the TV when a pad connects (Android ranks a USB headset above HDMI for media), so only calls go to the pad: register the loopback card as the USB headset and set the media strategy's preferred device to HDMI. To decide after the live test.

### 12.9 Build order after b290 (user priority, 2026-12-27)

**Rule change (user, 2026-12-27): at least 3 to-do items per build** ("we waste too much time"). Byte checks stay mandatory on every build: 15-char stamp, size ceilings, `atv-diff-vs-known-good.sh`. If a batched build fails to boot, split it in halves.

**b293 also died** (12/8 s, same initramfs) → countdown ruled out; the changed initramfs itself is the problem (see BAIKAL-WHAT-WORKS.md "Initramfs rule"). **Next: T23 frozen initramfs + HDD runtime, then T22 HDMI first.** **b294 BOOTS** (identity + zram + module paths, a changed initramfs). **Frozen image since b295** (regenerates byte-for-byte; T23 hook no longer needed for the model).

**b292 (batch 1) — did NOT boot** (died after the jump, before /init; the 5/2 s countdown is the only pre-/init change). **b293** = b292 with 12/8 s restored, same initramfs. b292 contents: b291 trim (dead 6.15 modules) + T19 launcher countdown 12/8 → 5/2 s (pre-b213 values) + T10 detected identity (`Sony PS4 Pro Baikal` / `PS4 <southbridge>`; model+manufacturer only, fingerprint kept for Play) + T2 1 GiB zram swap from the start script (non-fatal).

SSH boot service deprioritised. Remaining order, batched 3+ per build, each diffed vs the last booting build:
1. Unified logger (T11) — step 1 emitter file only, then `/init`, then start script, then quieter printk.
2. Boot time (T19) — launcher countdown (5/2 s failed in b292; keep 12/8 unless a lone test proves shorter), kernel 9.6 s gap (diagnostic `initcall_debug` first), single HDD open.
3. Wi-Fi (T15), then Bluetooth (T5) — carefully, never bundled.
4. Pro/standard branding auto-detect; boot-only update PKG (T21); build speed (T20, no build output change).
5. ZRAM / orientation services and SSH service later (rc services are a proven boot risk — b288).
If b290 fails (size ceiling), finding the initramfs limit comes first: every item above grows the initramfs.
