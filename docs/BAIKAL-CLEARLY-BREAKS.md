# Baikal Pro — what clearly breaks

Living ban-list. Do **not** re-ship these as sole axes without new evidence.
Anchor that worked: **b265** / **b239** — G2 + neocine + Nazky → HDMI (+ Arch).

| Break | Build | Symptom | Why banned |
| --- | --- | --- | --- |
| Full eeply GPU softreset in `cpu_quiesce_gate` | G1 b238 | pre-/init; 15s hard; no `/init` rewrite | Bus hang after CPUs halted |
| SDMA halt + SDMA/GRBM softreset in quiesce | K1-f b258 | `orbis-pre-jump-cleared`; blue+white 3–5s | Same hang class as G1 |
| Orbis GPU clear **with softreset** (`0x8020`/`0xe60`) | K1-h b261 | `orbis-pre-jump-cleared`; **15s hard** | Softreset hangs even while Orbis IRQs live |
| Orbis GPU **halt-only** (RLC/CP/MEC/SDMA) | K1-i b262 | `orbis-pre-jump-cleared`; **15s hard** | Any Orbis engine MMIO → pre-/init |
| `pci=biosirq` | K1-d b256 | pre-/init regression vs K1-c | Early PCI IRQ path kills `/init` |
| `amdgpu.msi=0` | K1-e b257 | `/init` Yes but `cik_ih` sw_init **-22** | Worse than sdma0 -110 |
| `amdgpu.aspm=0` alone on pure G2 | K1-j b263 | `/init` Yes; same **sdma0 -110** as b255 | ASPM off ≠ SDMA unwedge |
| `amdgpu.cg_mask=0` + `pg_mask=0` | K1-k b264 | `orbis-pre-jump-cleared`; **15s hard** | Regressed past b263 `/init` |
| Android probe initrd on neocine | K1-a/b b253/b254 | no `/init` | Nazky rescue is the `/init` path |
| **Android 6.15 + Lineage return** (clean android-pro + G2 ± runpm0) | b241 / **b266** | white LED; `orbis-pre-jump-cleared`; **15s hard** | 6.15 still dies pre-`/init` on this Pro; runpm0 irrelevant |
| 6.15 tick/cmdline micro-toggles | K2–K11 | white 15s pre-/init | Exhausted |
| Treat “can't find IRQ for PCI INT A” as sole HDMI cause | — | b239/b265 HDMI **Yes** with same warn | Red herring |
| `amdgpu.dpm=0` alone on pure G2 | K1-g b259 | `/init` Yes; same **sdma0 -110** as b255 | DPM off ≠ SDMA unwedge |
| Treat **15s power-hold** as GPU recovery after pre-/init hang | b267 after b266 | identical b265 assets → **sdma0 -110** | Dirty Gladius; need **AC unplug ~30s**, not soft hard-reset |
| Ship a new cmdline/PKG when assets CRC-match a Yes build | b267 | `/init` Yes; HDMI No | Proves dirty GPU, not stack drift — cold-clear first |

## Closest working (do not abandon)

| Build | Result | Stack |
| --- | --- | --- |
| **b265** | HDMI + Arch **Yes** | neocine 5.4 + Nazky + G2 + `amdgpu.runpm=0` → `Initialized amdgpu` |
| **b239** | HDMI + Arch **Yes** | G2 without runpm0 |
| b255 / b263 / **b267** | `/init` Yes; HDMI No | Same R2 assets; **sdma0 -110** (dirty GPU class) |

**Android TV path:** not another 6.15 O2. Next real work is **K1** (Android userspace on the **neocine 5.4** family that already shows HDMI).

**Dirty-GPU recovery (ops, not a new axis):** After any pre-/init white/15s hang (e.g. b266), **unplug AC ~30s** → cold boot GoldHEN → open the known-good R2 PKG (**01.77** / b267 = byte-identical to b265). Do **not** change bootargs until a cold clear still shows sdma -110.

**Note:** R2 PKG boots **psxitarch Arch by design** (Nazky → `Arch.img`). That is the working proof stack, not the final Android product.
