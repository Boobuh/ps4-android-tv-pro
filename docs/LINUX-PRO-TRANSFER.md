# Transfer map: ps4-linux-pro → Android TV on Baikal Pro

**Date:** 2026-12-17  
**Hardware:** Baikal Pro `DG1307SML87IB` (Gladius, 4G VRAM)  
**Source of truth (Linux):** [Boobuh/ps4-linux-pro](https://github.com/Boobuh/ps4-linux-pro) — especially `docs/PS4-BOOT-STATE.md`, `docs/PS4-AGENT-NEVER-BREAK.md`, `downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER`, `tools/ps4-linux-sync.swift` (`assertBaikalHdmiBootargs`).  
**This repo status:** Orbis kexec / stage-9 proven; shipping **6.15 + Lineage initramfs** still dies **after jump, before `/init`** (`docs/BAIKAL-PRO-KERNEL-BLOCKER.md`). R2 neocine 5.4 can reach `/init` + HDMI (`experiments/r2-neocine/`).

Linux-pro already solved the **Baikal Pro hardware contract**. Android should reuse that contract and not re-learn HDMI/USB/net. The remaining gap is **6.15 kernel + Android initramfs**, not rediscovering Pro display/southbridge rules.

---

## Must reuse (hardware contract)

| Truth | Why |
|-------|-----|
| **`acpi=noirq`**; never `acpi=off` / `pci=noacpi` | `acpi=off` → no-signal / hard freeze (Linux BREAKS; Android b192 ruled out). |
| **`clocksource=tsc`**, **`amdgpu.dpm=0`** | Pro HDMI stability; Baikal MTX noise. |
| **`video=HDMI-A-1:1920x1080@60`** mode hint; **do not** put `drm.edid_firmware=…` on cmdline | Linux: forced EDID blanked HDMI. Keep EDID blob in initramfs if needed; do not force via cmdline. |
| **4G VRAM** (`vram.txt` 4096) on Pro | Wrong VRAM → bad e820/MTRR before kernel runs. |
| **Kexec quiesce: IOMMU off + VRAM configure only (G2); softreset / Orbis GPU MMIO dangerous** | Align with stock `linux-1024mb` / ATV **b270** stock Baikal parity. Dirty GPU → `sdma0 -110` until cold power. |
| **USB host = `xhci_aeolia`** (name is normal on Baikal) | Never live `authorized` toggle / reckless xHCI unbind — input dead until power-hold. |
| **Ethernet = MTS / `ps4_gbe` (`104d:90d8`), not `sky2`** | Proven on Linux `neocine-1.1-mts`. Port driver idea to 6.15 (`psx_mts_net`); same silicon rules. |
| **Internal disk = partition 27 / HDD-only** | See `docs/PS4-HDD-ONLY.md`. |
| **HDMI recovery:** physical unplug ~5s after `clock recovery failed` | Never auto HPD / debugfs `force` off→on loops. |
| **`libata.force=noncq`** (Linux proven) | Heavy writes can drop SATA under NCQ. |
| **GoldHEN Package Installer + FTP :2121; single PKG on `/data/pkg/`** | Same ops as Linux; TITLE/path differ (`ATVX13001` → `/user/app/ps4-android/`). |
| **Kexec contract** | `X86_SUBARCH_PS4`, `type_of_loader=0xd0` — shared fail0verflow-family loader. |

### Cmdline tension (fix when touching android-pro)

Canonical `releases/release-1.0/kernel/baikal/bootargs.baikal.txt` still has **`drm.edid_firmware=edid/1920x1080.bin`** and **lacks `acpi=noirq`**. Align with Linux `assertBaikalHdmiBootargs` before the next bootargs A/B (one axis only).

---

## Directly portable artifacts / patterns

| From linux-pro | Android use |
|----------------|-------------|
| `assertBaikalHdmiBootargs` + `scripts/check-baikal-*.sh` | Mirror required/forbidden tokens into Android release lint / `android-tv-docker-release.sh` preflight. |
| `PS4-BOOT-ORDER` display-first discipline | Early printk / HDMI bring-up notes; no vtcon thrash before paint. |
| `bzImage-neocine-1.1-mts` + `vendor/ps4-mts-linux-driver/` | Concept + driver port only — **not** drop neocine into `boot-profile.android-pro.json` (profile forbids `neocine`). |
| FTP boot-slot sync scripts | Retarget to `/user/app/ps4-android/boot/`. |
| Dual-slot / bootargs identity | Android already has `package-build-id` + `boot-install-verify`. |
| Console cycle / log pull | `tools/ps4-android-tv-console.swift` ↔ linux `ps4-linux-console-cycle.swift`. |
| Scoreboard style | Keep extending `docs/BAIKAL-CLEARLY-BREAKS.md` + `docs/BAIKAL-BOOT-EXPERIMENT-LOG.md`. |
| R2 neocine kit | HDMI smoke test after dirty 6.15 attempts — `experiments/r2-neocine/README.md`. |

---

## Does **not** transfer

- Arch rootfs, jwm/pcmanfm/tray, Wine, Lightshot UI gates  
- Linux initramfs watchdog / LKG / `switch_root` → Arch  
- `/data/linux/boot/` + `CSTP00003` `BuildBootargs` (Android uses `/user/app/ps4-android/boot/`)  
- Shipping **neocine bzImage** as android-pro runtime (`kernel_must_not_contain: ["neocine"]`)  
- Boot-time SSH / live NM heal patterns  

---

## Recommended order (safest → riskiest)

1. **Doc/lint:** require `acpi=noirq`, forbid `acpi=off`, flag cmdline `drm.edid_firmware` (file-only).  
2. **R2 smoke** after dirty 6.15 / SDMA -110 (cold AC ~30s if needed) — do not overwrite android-pro assets.  
3. **Hold b270 stock Baikal kexec parity** with linux-pro `linux-1024mb` quiesce — one launch axis, no profile roulette.  
4. **Cmdline A/B on R2 only:** Linux-proven line vs current `bootargs.baikal.txt`.  
5. **UART / early diag** for 6.15 pre-`/init` death (`docs/BAIKAL-BOOT-LOGGING.md`) — avoid banned `earlycon` experiments in CLEARLY BREAKS.  
6. **6.15 kernel** (Gladius `0x9924`, decompress) only after UART pins the rung.  
7. **K1: full Android on 5.4** (binder + Mesa) — long fallback, not next step.  

---

## Blockers (unchanged by this note)

| Blocker | Notes |
|---------|--------|
| 6.15 dies after successful kexec, before `bootstrap.log` | Hundreds of builds; not a boot-profile bug. |
| Gladius Pro vs Slim v60 | Upstream Pro often untested; R2 HDMI used **5.4**, not 6.15. |
| Dirty GPU after 6.15 tries | Cold power before trusting HDMI again. |
| Payload CRC lock | FTP-only bzImage swap needs payload rebuild. |

---

## Cross-links

- Linux live scoreboard: `ps4-linux-pro/docs/PS4-BOOT-STATE.md`  
- Android experiment log: `docs/BAIKAL-BOOT-EXPERIMENT-LOG.md`  
- Android never-again: `docs/BAIKAL-CLEARLY-BREAKS.md`  
- Kernel blocker: `docs/BAIKAL-PRO-KERNEL-BLOCKER.md`  
