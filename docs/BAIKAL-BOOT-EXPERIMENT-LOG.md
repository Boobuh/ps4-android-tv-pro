# Baikal Pro boot — experiment log (black HDMI / white LED)

Living record of **PKG builds**, **kernel/loader changes**, and **console FTP evidence**.  
Symptom: `launcher.log` through kexec **stage 9 / state=2**, then **no** `bootstrap.log` / `progress.log` until power cycle.

**Console:** CUH-7216B-class Baikal Pro, FW **11.00**, **4G VRAM** profile 0.  
**FTP check:** `bash scripts/android-tv-console-check-all-logs.sh`  
**Boot sync verify:** `bash scripts/android-tv-console-verify-boot.sh`

Related: [KERNEL-BOOT-FAILURE-MODES.md](KERNEL-BOOT-FAILURE-MODES.md), [BAIKAL-PRO-KERNEL-BLOCKER.md](BAIKAL-PRO-KERNEL-BLOCKER.md), [BAIKAL-BOOT-LOGGING.md](BAIKAL-BOOT-LOGGING.md).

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

**Still failing:** Linux **after kexec jump**, **before** initramfs `/init` (no `bootstrap.log`, no `pstore-last-boot.txt` on recent builds).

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
| b166 kexec-decompress-harden | `0xedbaa6d7` | **Decompress stub:** skip **TDX/SEV** + **EFI unaccepted-memory** when `type_of_loader=0xd0`; **head64:** skip `tdx_early_init` on kexec | **?** | **PKG uploaded** — install + test; kernel CRC change from b165 |

**Yes — track everything here** (`docs/BAIKAL-BOOT-EXPERIMENT-LOG.md`). Also [KERNEL-BOOT-FAILURE-MODES.md](KERNEL-BOOT-FAILURE-MODES.md) for failure classes.

Update this row when a new `ATV_BUILD_ID` ships (`releases/release-1.0/source/build-id.h`).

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

---

## FTP log checklist (each console test)

After install + one app open + one boot attempt + **reboot to Orbis**:

1. `launcher.log` — **build id**, **Kexec CRC** matches table above, **layout_ok=1**
2. `kexec-prep.log` — **stage=9 rc=0**, **state=2**
3. Presence: `bootstrap.log`, `progress.log`, `pstore-last-boot.txt`, `kernel-tail.log`
4. `bash scripts/android-tv-console-verify-boot.sh` — exit 0

**Latest pull (2026-11-28):** **b165** on HDD, kernel `0xa2721e64`, low initrd, kexec stage 9, **VERDICT: no initramfs logging** (`tmp/ps4-check-20261128-233357`).

---

## Not tried / deferred

| Idea | Why deferred |
|------|----------------|
| Physical UART @ `0xC890E000` 9600 8N1 | Best signal for **pre-`bootstrap`**; needs hardware |
| Bluetooth as serial | **Not possible** — separate Marvell SDIO; dead before Android |
| Swap to 5.4 neocine kernel | Full Android stack rebuild |
| More boot profile sweeps | Policy: no matrix until `bootstrap.log` once |

---

## How to update this file

1. Bump `ATV_BUILD_ID` and ship PKG → add a **table row** with kernel CRC from `boot-inputs.h`.
2. After FTP pull → update **Latest pull** and **Console Linux logs?** column.
3. If an approach is definitively ruled out → move bullet to **ruled out**.
4. Link new failure modes in [KERNEL-BOOT-FAILURE-MODES.md](KERNEL-BOOT-FAILURE-MODES.md) if the class of bug is new.