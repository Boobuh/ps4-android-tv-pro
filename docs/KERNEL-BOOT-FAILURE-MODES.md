# Why Linux may never run after kexec (Baikal Pro)

Symptom: **launcher.log** shows handoff through **stage 7–11**, but **no** `bootstrap.log` / `progress.log` and the console **white-LED freezes** until power cycle.

That means the fault is **not** BinLoader, PKG install, or “Android UI” — it is **after the kexec jump**, in **early Linux** (or in the decompress stub **before** `start_kernel`).

## Boot chain (where execution can stop)

```mermaid
flowchart LR
  A[GoldHEN payload] --> B[kexec_load layout]
  B --> C[kexec ARM + thunk]
  C --> D[bzImage decompress @ 0x06000000]
  D --> E[start_kernel / setup_arch]
  E --> F[reserve_initrd + mount initramfs]
  F --> G["/init → bootstrap.log"]
```

| Stage | Still on Orbis? | Typical logs |
|-------|-----------------|--------------|
| A–B fail | Yes | `launcher.log` rc ≠ 0, stage &lt; 7 |
| C fail | Yes | stage 7, no stage 9 `state=2` |
| D–E hang | **No** (white LED) | `kexec-prep.log` only |
| F silent drop initrd | **No** | kernel ran; no `/init` — **fixed b157** |
| G+ | No | `bootstrap.log` |

## Root causes (ordered by likelihood on this project)

### 1. Initramfs rejected before `/init` (proven class)

- **Cause:** Initrd staged at **~0x86MB**; stock 6.15 `initrd_addr_max` **~48MB** → `reserve_initrd()` **disables initrd** → no `rdinit=/init`.
- **Mitigations shipped:**
  - Post-patch `bzImage` header (`atv-bzimage-initrd-max.py`)
  - Kexec `prepare_boot_params` + low-mem `setup_header` clamp (`initrd_addr_max = 0x7fffffff`)
  - Kernel inject **`ps4_high_initrd_ok()`** (b157, replaces flaky `0002p` patch)
  - Payload **aborts ARM** if `initrd_pa > initrd_addr_max` (`ATV_RC_INITRD_ABOVE_MAX`)

### 2. Stale / mismatched boot image (CRC “cover-up”)

- **Cause:** HDD `bzImage-baikal` or initramfs replaced without matching payload CRCs → handoff blocked or wrong bytes jumped to.
- **Mitigations:** Payload CRC check; app `package-build-id` stamp; **never** FTP-only kernel swap without new PKG.

### 3. Invalid kexec physical layout

- **Cause:** Kernel workspace at `0x06000000` overlaps staging buffers.
- **Mitigations:** `atv_boot_layout` / `layout_ok` in kexec; **b157** refuses ARM if `layout_ok=0` (`ATV_RC_LAYOUT_INVALID`).

### 3b. Builtin `CONFIG_CMDLINE` earlycon (b187 incomplete / b188)

- **Cause:** `baikal-cmdline.fragment` had `earlycon=uart8250,mmio32,0xC890E000` + `earlyprintk`. x86 **appends** builtin cmdline → `parse_early_param` maps UART MMIO before Baikal southbridge.
- **Mitigations:** **b188** strips those tokens; build rejects reintroduction. **Console b188 still failed** — not sole cause.

### 3c. Kexec Baikal UART in quiesce (b189)

- **Cause:** Forked `uart.c` used **Baikal** `@0xC890E000` in `cpu_quiesce_gate`; fail0verflow always uses **Aeolia** UART. `kexec-prep state=2` only means the ICC hook was armed — hang can still be **pre-jump**.
- **Mitigations:** **b189** no-op uart on Baikal; GPU softreset+udelay; `console=null` + HDMI `@60D`.

### 3d. Kexec Baikal HPET poke (b189 regression / b190)

- **Cause:** b189 zeroed Baikal HPET at `BAR2+0x109000`; tihmstar Baikal kexec leaves that disabled. Likely **bus hang in quiesce**.
- **Mitigations:** **b190** remove Baikal HPET poke.
- **Console:** **b190** still no `bootstrap.log` — HPET-alone **ruled out**.

### 3e. Platform quirks + fail0verflow GPU softreset (b191)

- **Cause:** b186 restored `x86_early_init_platform_quirks` on kexec (undoing untested b185 skip). Separately, b189 swapped tihmstar/eeply GPU softreset for fail0verflow.
- **Mitigations:** **b191** keep quirks skipped on `type_of_loader==0xd0`; restore eeply `0x30005` softreset.
- **Console:** **b191** still no `bootstrap.log` — ruled out as sole fix.

### 3f. Early ACPI / hang locus unknown (b192)

- **Cause:** Possible early ACPI/SCI path hang on Pro (ps4.c SCI notes); still no UART.
- **Mitigations:** **b192** `acpi=off`; early-boot scratch at `0x7efe8000` (ATV1 thunk / ATV2 extract / ATV3 start_kernel) → `logs/early-boot-scratch.log` after soft reboot.
- **Console:** **b192** stage=11, scratch `0x08c330c2` (not ATV*) — acpi=off **ruled out**; locus points **pre-thunk**.

### 3g. Baikal quiesce GPU/VRAM MMIO (b193)

- **Cause:** After ARM (`state=2`, stage=11) hang before thunk ATV1 → `configure_vram` / eeply softreset / pin MMIO on Gladius can bus-hang.
- **Mitigations:** **b193** skip that MMIO on Baikal; stamp ATV0 before the skipped window.
- **Console:** **b193** still no `bootstrap.log` — ruled out as sole fix. Note: power-cycle clears scratch.

### 3h. Baikal MSI teardown in quiesce (b194)

- **Cause:** Remaining Baikal MMIO before jump is `disableMSI` on `0xf80a*`; ps4-linux-loader removed USB xHCI MSI after hang.
- **Mitigations:** **b194** skip all Baikal MSI (+ keep GPU skip); ATV0 after CPUs halt; ATV4 pre-jump.
- **Console:** **b194** still no `bootstrap.log` — ruled out 2026-12-04.

### 3i. Baikal IOMMU poke in quiesce (b195)

- **Cause:** Last shared MMIO before jump is `*(0xfc000018) &= ~1` (IOMMU disable) — still ran on Baikal through b194.
- **Mitigations:** **b195** skip IOMMU poke on Baikal (cmdline already `iommu=off intremap=off`); keep Aeolia path.

### 4. Decompress stub / `extract_kernel` (pre-`start_kernel`)

- **Cause:** Bad `boot_params`, wrong `hardware_subarch`, corrupt bzImage, or MTRR/e820 mismatch → triple fault **before any printk**.
- **Mitigations:** Kexec sets `X86_SUBARCH_PS4`; e820 map in `prepare_boot_params`; early boot inject markers (`ATV early boot: …`) + **pstore** for *next* boot if Linux runs once.
- **Tried b166 (ruled out as sole fix):** skip TDX/SEV/unaccepted-memory in decompress + skip `tdx_early_init` on kexec — handoff OK, still no logs.
- **Tried b167 (ruled out):** KASLR header bits in decompress — handoff OK, still no logs.
- **Tried b169 (ruled out):** skip `choose_random_location()` on kexec — still no logs (`0x414a35d7`).
- **Tried b168 loader (ruled out as sole fix):** high initrd @ `0x8600000` before jump — handoff OK, still no logs (same kernel family as b167).
- **Tried b170 (ruled out):** skip VGA / sanitize / RSDP / relocs on kexec (`0x7e74acb2`) — console 2026-11-29, no `bootstrap.log`.
- **Tried b171–b173 (ruled out):** skip `console_init` + `init_default_io_ops` on kexec — still no `bootstrap.log`.
- **Tried b219:** skip **`parse_mem_encrypt` alone** — **No** (2026-12-07 ~18:18, still pre-`/init`).
- **Tried b220 / D2:** true stock decompress — **No** (2026-12-07 ~20:00, still pre-`/init`).
- **Ruled out b221 / H1:** skip **`x86_early_init_platform_quirks` alone** on D2 stock — same white LED / no bootstrap.
- **Ruled out b222 / L1:** dry-run still white-LED / hard-power scratch — hang is in **jump-gate prep** (MTRR/PT/GDT), not `lretq` alone.
- **Ruled out b223 / L2-MTRR:** skip loader **`setup_mtrr()`** alone — same white LED / no bootstrap.
- **Ruled out b224 / L2-ident:** Orbis-ident PDP rewrite skip alone — same white LED / no bootstrap.
- **Ruled out b225 / L2-page0:** skip page0 EBDA **`memset((void*)0,0,0x1000)`** alone — same white LED / no bootstrap → **L2 CLOSED**.
- **b226 / R2 contaminated:** neocine via ATV kexec reached **stage=11** / white LED, but profile0 **forced vram_mb=4096** despite `vram.txt=1024`.
- **b227 / R2@1024:** `vram_mb=1024` confirmed; blue/white LED + **one-push** reboot (not 15s hold) ⇒ ICC alive / not hard freeze; still no HDMI.
- **Ruled out b228:** configure_vram + **eeply softreset** → **15s hard hold** (ICC dead vs b227 one-push).
- **Ruled out b229:** **configure_vram only** → **15s hard hold** (same as softreset combo).
- **Ruled out b230:** Pro `@60D`/`pci=nocrs` bootargs on R2 neocine → **white-only 15s hard** (worse than b227).
- **Ruled out b231:** Baikal **IOMMU-only** → pure white, delayed power response, then white/blue; ~5s hold (not clean soft).
- **Trying b232:** restore no Baikal MMIO + **skip ATV Gladius FW cpio prepend** (neocine already has edid; injected FW may hang HDMI).

### 5. Baikal Pro / Gladius 6.15 bring-up (open engineering)

- **Cause:** v60 southbridge + **9924** GPU path validated on Slim upstream; **Pro early `bpcie` / ICC / amdgpu** on **6.15** still unconfirmed vs working **5.4 neocine**.
- **Mitigations in tree:** Southbridge MSI v60, ICC poll/reboot patches, `ps4_bridge` v60, `panic=30` + `icc_reboot`, nomodeset + amdgpu module blacklist for first reach of `/init`.

### 6. “Cover-ups” that do **not** fix a dead kernel

| Idea | Reality |
|------|---------|
| Rotate boot profiles / cmdline roulette | Same early-kernel bug → burns console time (**ladder off** since b156) |
| More GPU on first boot | Can **worsen** Pro hang before southbridge is up |
| Built-in early UART on Pro | Hypothesis: hang **before** southbridge; removed in b156 cmdline |
| Reinstall same PKG | No change if kernel bytes unchanged |
| Black HDMI after stage 7 | **Expected** — Orbis released display; not proof of Linux boot |

## What to verify on console (one launch)

1. `launcher.log`: **`1.1-b157-initrd-guard`**, kernel CRC, **`layout_ok=1`**, `initrd_pa` vs `initrd_addr_max`.
2. `kexec-prep.log` / `kexec-e820.log`: handoff parameters.
3. **`bootstrap.log`** — if present, kernel + initrd path works; remaining work is GPU/Android.
4. **`pstore-last-boot.txt`** — if present, read printk from the **failed** prior boot.

## Engineering priority after b160

1. Confirm **`ATV early boot: ps4 skip mtrr_trim_uncached_memory`** / **`setup_arch done`** in `pstore-last-boot.txt` or `kernel-tail.log`.
2. Confirm **`unpack_kexec_initrd`** — initramfs unpack started; if missing, death is still in `setup_arch` / `init_mem_mapping`.
3. **b161+** skips `mtrr_trim_uncached_memory` on `X86_SUBARCH_PS4` (kexec already programs VRAM UC MTRRs).
4. **b163+** **`ps4 kexec memblock reserve`** + **`init_mem_mapping arena`** so pfn mapping includes initrd PA (~0x86MB) even when `max_low_pfn` is tight; **`reset_devices`** on cmdline.

See also: [BAIKAL-PRO-KERNEL-BLOCKER.md](BAIKAL-PRO-KERNEL-BLOCKER.md), [BAIKAL-BOOT-LOGGING.md](BAIKAL-BOOT-LOGGING.md).