# Baikal Pro — what clearly breaks

Living ban-list. Do **not** re-ship these as sole axes without new evidence.

## Working reference (ps4-linux-pro) — 2026-12-17

Same console boots Arch desktop. Ported to ATV as **b271**:

| Piece | Proven value |
| --- | --- |
| Kernel | `5.4.247-neocine-1.1-mts` (`ps4_gbe` LAN) |
| Bootargs | `acpi=noirq clocksource=tsc amdgpu.dpm=0 video=HDMI-A-1:1920x1080@60` + anim quiet bits — **no** `drm.edid_firmware` |
| Loader | `linux-1024mb`: IOMMU off + VRAM + softreset (ATV `ATV_MINIMAL_STOCK_BAIKAL`) |

**Never:** `acpi=off` / `pci=noacpi` / forced `drm.edid_firmware=…` (blanks HDMI).

| Break | Build | Symptom | Why banned |
| --- | --- | --- | --- |
| Softreset **without** IOMMU under MINIMAL | G1 b238 | pre-/init | Incomplete vs stock |
| SDMA halt / Orbis GPU MMIO | b258/b261/b262 | pre-/init | Hang class |
| `pci=biosirq` / `amdgpu.msi=0` | b256/b257 | pre-/init or cik_ih -22 | IRQ cmdline |
| `amdgpu.aspm=0` alone / cg+pg | b263/b264 | -110 or pre-/init | No sole fix |
| Android 6.15 Lineage return | b266 | pre-/init | Wrong family |
| `ip_block_mask` skip cik_sdma | b268 | pre-/init | Regressed `/init` |
| ATV `my_edid` / forced EDID firmware | ATV R2 / linux-pro NEVER-BREAK | blank HDMI | Drop; linux-pro bans it |
| `amdgpu.dpm=0` **alone** on dirty G2 | b259 | sdma -110 | OK **inside** full linux-pro cmdline (b271) |

## Closest working

| Build | Result |
| --- | --- |
| **ps4-linux-pro** | Arch desktop Yes (2026-12-17) |
| **b265** | HDMI+Arch Yes (clean GPU; G2+runpm0) |
| b267 | `/init` Yes; HDMI No (sdma -110) |
| b268–b269 | pre-/init after dirty streak |

**Shipping:** **b271** = linux-pro bootargs + neocine-mts + Nazky + stock-parity loader.
