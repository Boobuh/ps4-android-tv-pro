# Baikal Pro — what clearly breaks

Living ban-list. Do **not** re-ship these as sole axes without new evidence.

Full transfer map from the working Linux stack: [`LINUX-PRO-TRANSFER.md`](LINUX-PRO-TRANSFER.md).

## Working reference (ps4-linux-pro)

Same console + **same** `5.4.247-neocine-1.1` (CRC `0xffffffff`) boots Arch via [ps4-linux-pro](https://github.com/Boobuh/ps4-linux-pro) **`linux-1024mb`**:
- Strings: `disabling IOMMU` → `Reconfiguring VRAM` → `Resetting GPU`
- ATV MINIMAL path had stripped that; **b270** restores stock-parity under MINIMAL

| Break | Build | Symptom | Why banned |
| --- | --- | --- | --- |
| Softreset **without** IOMMU under MINIMAL | G1 b238 | pre-/init; 15s hard | Incomplete vs stock; retest only as stock-parity (IOMMU+VRAM+reset) |
| SDMA halt + softreset | K1-f b258 | pre-/init | Hang class |
| Orbis GPU clear/halt MMIO | K1-h/i b261/b262 | **15s hard** | Orbis-side engine MMIO |
| `pci=biosirq` / `amdgpu.msi=0` | b256/b257 | pre-/init or cik_ih -22 | IRQ cmdline |
| `amdgpu.aspm=0` / `dpm=0` | b263/b259 | sdma0 -110 | No HDMI fix |
| `cg_mask=0`+`pg_mask=0` | b264 | pre-/init | Regressed `/init` |
| Android probe / **6.15 Lineage return** | b253/b266 | pre-/init | Wrong stack |
| **`ip_block_mask` skip cik_sdma** | **b268** | pre-/init | Regressed past b267 `/init` |
| MSI disable under Baikal | quiesce | — | Not in stock linux-1024mb Baikal path |

## Closest working

| Build | Result | Stack |
| --- | --- | --- |
| **b265** | HDMI+Arch Yes | G2 + runpm0 (no softreset) when GPU clean |
| **ps4-linux-pro** | Arch Yes | same neocine + **IOMMU+VRAM+softreset** |
| b267 | `/init` Yes; HDMI No | sdma0 -110 dirty |
| **b268 / b269** | `/init` No | nosdma then restore still pre-/init after dirty |

**Shipping:** **b270** stock-parity Baikal cleanup (linux-1024mb). Keep Nazky + runpm0.
