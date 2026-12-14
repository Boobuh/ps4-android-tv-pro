# Baikal Pro — what clearly breaks

Living ban-list. Do **not** re-ship these as sole axes without new evidence.
Anchor that worked: **b239** G2 `configure_vram` only → HDMI + Arch.

| Break | Build | Symptom | Why banned |
| --- | --- | --- | --- |
| Full eeply GPU softreset in `cpu_quiesce_gate` | G1 b238 | pre-/init; 15s hard; no `/init` rewrite | Bus hang after CPUs halted |
| SDMA halt + SDMA/GRBM softreset in quiesce | K1-f b258 | `orbis-pre-jump-cleared`; blue+white 3–5s | Same hang class as G1 |
| Orbis GPU clear **with softreset** (`0x8020`/`0xe60`) | K1-h b261 | `orbis-pre-jump-cleared`; long white → blue/white 1–2s; **15s hard** | Softreset hangs even while Orbis IRQs live |
| Orbis GPU **halt-only** (RLC/CP/MEC/SDMA) | K1-i b262 | `orbis-pre-jump-cleared`; blue/white 1–2s; **15s hard** | Any Orbis engine MMIO → pre-/init |
| `pci=biosirq` | K1-d b256 | pre-/init regression vs K1-c | Early PCI IRQ path kills `/init` |
| `amdgpu.msi=0` | K1-e b257 | `/init` Yes but `cik_ih` sw_init **-22** | Worse than sdma0 -110 |
| `amdgpu.aspm=0` alone on pure G2 | K1-j b263 | `/init` Yes; same **sdma0 -110** as b255 | ASPM off ≠ SDMA unwedge |
| `amdgpu.cg_mask=0` + `pg_mask=0` | K1-k b264 | `orbis-pre-jump-cleared`; blue/white 1–2s; **15s hard** | Regressed past b263 `/init`; ban CG/PG mask pair |
| Android probe initrd on neocine | K1-a/b b253/b254 | no `/init` | Nazky rescue is the `/init` path |
| 6.15 tick/cmdline micro-toggles | K2–K11 | white 15s pre-/init | Exhausted; not the Gladius layer |
| Treat “can't find IRQ for PCI INT A” as sole HDMI cause | — | b239 HDMI **Yes** with same warn | Red herring |
| `amdgpu.dpm=0` alone on pure G2 | K1-g b259 | `/init` Yes; same **sdma0 -110** as b255 | DPM off ≠ SDMA unwedge |

## Dirty GPU vs dirty memory

| Kind | Needed? | Notes |
| --- | --- | --- |
| **Dirty Gladius engines (GPU)** | Open | Soft reboot → `sdma0` -110 with same assets as b239 HDMI Yes. Hard-power still often needed to leave Orbis. |
| **Dirty system RAM** | **No** | Fresh kernel/initrd; e820 rebuilt. |
| **Orbis/quiesce MMIO “clear”** | **Banned** | Halt and softreset both hang pre-/init (b258/b261/b262). |

### Dirty GPU — where that leaves us

- Do **not** poke Gladius engine regs from Orbis or quiesce (beyond G2 `configure_vram`).
- Stay on **pure G2** (b239/b255 `/init` path). Attack `sdma0` -110 from **Linux cmdline / driver**.
- Tried No for HDMI: `dpm=0`, `aspm=0`, IRQ cmdline.
- **b264 K1-k No:** `cg_mask=0`/`pg_mask=0` regressed to pre-`/init`.
- **b265 K1-l:** pure G2 + `amdgpu.runpm=0`.

## Closest working (do not abandon)

| Build | Result | Stack |
| --- | --- | --- |
| **b265** | HDMI + Arch **Yes** | neocine 5.4 + Nazky + G2 + `amdgpu.runpm=0` → `Initialized amdgpu` (no sdma -110) |
| **b239** | HDMI + Arch **Yes** | same G2 stack without runpm0 (earlier) |
| b255 / b263 | `/init` Yes; HDMI No | G2; `sdma0` -110 |
| b241 / **b266** | Android 6.15 + Lineage + G2 (±runpm0) **No** | pre-/init — runpm0 does not fix 6.15 hang; stay on neocine/R2 for HDMI until K1 |

**Note:** R2 PKG boots **psxitarch Arch by design** (Nazky `switch_root` → `Arch.img`). Android TV needs Lineage initramfs + 6.15 (O2), not Nazky.
