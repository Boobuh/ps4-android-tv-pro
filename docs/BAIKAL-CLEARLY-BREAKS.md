# Baikal Pro — what clearly breaks

Living ban-list. Do **not** re-ship these as sole axes without new evidence.
Anchor that worked: **b239** G2 `configure_vram` only → HDMI + Arch.

| Break | Build | Symptom | Why banned |
| --- | --- | --- | --- |
| Full eeply GPU softreset in `cpu_quiesce_gate` | G1 b238 | pre-/init; 15s hard; no `/init` rewrite | Bus hang after CPUs halted |
| SDMA halt + SDMA/GRBM softreset in quiesce | K1-f b258 | `orbis-pre-jump-cleared`; blue+white 3–5s | Same hang class as G1 |
| Orbis GPU clear **with softreset** (`0x8020`/`0xe60`) | K1-h b261 | `orbis-pre-jump-cleared`; long white → blue/white 1–2s; **15s hard** | Softreset hangs even while Orbis IRQs live |
| `pci=biosirq` | K1-d b256 | pre-/init regression vs K1-c | Early PCI IRQ path kills `/init` |
| `amdgpu.msi=0` | K1-e b257 | `/init` Yes but `cik_ih` sw_init **-22** | Worse than sdma0 -110 |
| Android probe initrd on neocine | K1-a/b b253/b254 | no `/init` | Nazky rescue is the `/init` path |
| 6.15 tick/cmdline micro-toggles | K2–K11 | white 15s pre-/init | Exhausted; not the Gladius layer |
| Treat “can't find IRQ for PCI INT A” as sole HDMI cause | — | b239 HDMI **Yes** with same warn | Red herring |
| `amdgpu.dpm=0` alone on pure G2 | K1-g b259 | `/init` Yes; same **sdma0 -110** as b255 | DPM off ≠ SDMA unwedge |

## Dirty GPU vs dirty memory

| Kind | Needed? | Notes |
| --- | --- | --- |
| **Dirty Gladius engines (GPU)** | **Yes** (still) | Soft reboot leaves SDMA wedged → `sdma0` -110 (b255/b259) with same assets as b239 HDMI Yes. |
| **Dirty system RAM** | **No** for this hang | kexec already loads a fresh kernel/initrd; e820 + page tables rebuilt. |

### Dirty GPU — what failed / what’s next

- **Post-quiesce** MMIO softreset (G1/K1-f) → **hangs** — banned.
- **Orbis prepare** softreset (K1-h b261) → **hangs** — banned (same class).
- **Code next (b262 K1-i):** Orbis **halt-only** (RLC/CP/MEC/SDMA halt regs, **no** softreset), then G2 VRAM-only in quiesce.
- Hard-unplug / cold power still works as manual fallback.

## Closest working (do not abandon)

| Build | Result | Stack |
| --- | --- | --- |
| **b239** | HDMI + Arch **Yes** | neocine 5.4 + Nazky rescue + G2 VRAM-only + clean R2 bootargs + vram1024 |
| b255 | `/init` Yes; HDMI No | same stack; `sdma0` -110 |
| b259 | `/init` Yes; HDMI No | +`amdgpu.dpm=0`; same `sdma0` -110 |
| b237 | `/init` Yes; VRAM:0M | proved HDD log rewrite |
