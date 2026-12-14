# Baikal Pro — what clearly breaks

Living ban-list. Do **not** re-ship these as sole axes without new evidence.

## Working reference (ps4-linux-pro)

Same console boots **Arch** via [ps4-linux-pro](https://github.com/Boobuh/ps4-linux-pro):
- Kernel: **`5.4.247-neocine-1.1`** (CRC `0xffffffff` — **identical** to ATV R2 keep)
- Loader: **`linux-1024mb.bin`** — **VRAM reconfig + GPU softreset**
- ATV already proved that kernel over ATV kexec: **b239 / b265** → HDMI + Arch

We are investigating the **ATV kexec delivery delta** vs that loader — not “whether Baikal Linux exists.”

| Break | Build | Symptom | Why banned |
| --- | --- | --- | --- |
| Full eeply GPU softreset in ATV `cpu_quiesce_gate` | G1 b238 | pre-/init; 15s hard | Hangs on **ATV** path (stock `linux-1024mb` still softresets successfully) |
| SDMA halt + softreset in quiesce | K1-f b258 | `orbis-pre-jump-cleared` | Same hang class as G1 |
| Orbis GPU clear **with softreset** | K1-h b261 | **15s hard** | Softreset hangs even with Orbis IRQs live |
| Orbis GPU **halt-only** | K1-i b262 | **15s hard** | Any Orbis engine MMIO → pre-/init |
| `pci=biosirq` | K1-d b256 | pre-/init vs K1-c | Kills `/init` |
| `amdgpu.msi=0` | K1-e b257 | `cik_ih` **-22** | Worse than sdma0 -110 |
| `amdgpu.aspm=0` alone | K1-j b263 | same **sdma0 -110** | No HDMI fix |
| `amdgpu.cg_mask=0` + `pg_mask=0` | K1-k b264 | pre-/init | Regressed `/init` |
| Android probe initrd on neocine | K1-a/b | no `/init` | Use Nazky |
| **Android 6.15 + Lineage return** | b241 / **b266** | white; pre-/init | Wrong kernel family |
| **`amdgpu.ip_block_mask` skip cik_sdma** | **K1-m b268** | `orbis-pre-jump-cleared`; blue+white; **15s hard** | Regressed past b267 `/init` — **CLEARLY BREAKS** |
| `amdgpu.dpm=0` alone | K1-g b259 | same **sdma0 -110** | No HDMI fix |

## Closest working (do not abandon)

| Build | Result | Stack |
| --- | --- | --- |
| **b265** | HDMI + Arch **Yes** | neocine + Nazky + G2 + `amdgpu.runpm=0` |
| **b239** | HDMI + Arch **Yes** | G2 without runpm0 |
| **ps4-linux-pro** | Arch **Yes** | same neocine + **linux-1024mb softreset** |
| b255 / b267 | `/init` Yes; HDMI No | **sdma0 -110** (dirty GPU) |
| **b268** | `/init` **No** | nosdma — **banned** |

**Now shipping:** **b269** = restore **b265** (drop nosdma). Next real axis after that: make ATV kexec match **linux-1024mb** GPU bring-up without re-hitting G1 hang — not more cmdline guesses, not 6.15.
