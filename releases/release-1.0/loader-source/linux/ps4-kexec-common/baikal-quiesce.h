/*
 * Baikal Pro kexec quiesce matrix (HPET always off — b189 ruled poke harmful).
 *
 * MATRIX CLOSED (b200): every cell 0–7 console-tested No (pre-/init).
 * b201+: ATV_MINIMAL_BOOT omits Baikal IOMMU/MSI MMIO.
 * b228/b229: configure_vram(+softreset) under MINIMAL → 15s hard *before*
 *   O3 logs. Superseded by b237: /init runs; amdgpu VRAM:0M without these
 *   writes; 15s hard also on b232–b236 with *no* GPU MMIO. b238 re-enables
 *   GPU block via ATV_MINIMAL_GPU_VRAM (mask stays 0 — not quiesce cell 4).
 * b230: @60D bootargs + no GPU MMIO → white-only 15s hard.
 * b231: IOMMU-only → delayed power / white-blue (No for clean soft).
 * b232: omit all Baikal IOMMU/MSI/GPU MMIO again; skip GPU FW prepend.
 *
 * Axes (historical — do not re-test without new evidence):
 *   ATV_BQ_IOMMU  clear bit0 at 0xfc000018
 *   ATV_BQ_MSI    disableMSI on Baikal funcs 0–7
 *   ATV_BQ_GPU    configure_vram + eeply softreset + HDMI pin defaults
 *
 * Cell map — docs/BAIKAL-QUIESCE-MATRIX.json:
 *   0x0 none          → b195 No
 *   0x1 IOMMU         → b194 No
 *   0x2 MSI           → b200 No
 *   0x3 IOMMU|MSI     → b193 No
 *   0x4 GPU           → b197 No
 *   0x5 IOMMU|GPU     → b196 No
 *   0x6 MSI|GPU       → b199 No
 *   0x7 IOMMU|MSI|GPU → b190/b191 No
 */
#ifndef ATV_BAIKAL_QUIESCE_H
#define ATV_BAIKAL_QUIESCE_H

#define ATV_BQ_IOMMU (1u << 0)
#define ATV_BQ_MSI   (1u << 1)
#define ATV_BQ_GPU   (1u << 2)

#ifndef ATV_MINIMAL_BOOT
#define ATV_MINIMAL_BOOT 1
#endif

/* Under MINIMAL: optionally write VRAM regs / softreset (split after b238). */
#ifndef ATV_MINIMAL_GPU_VRAM
#define ATV_MINIMAL_GPU_VRAM 0
#endif
#ifndef ATV_MINIMAL_GPU_SOFTRESET
#define ATV_MINIMAL_GPU_SOFTRESET 0
#endif
/* b258: halt SDMA0/1 + SDMA/GRBM softreset only (fail0verflow subset).
 * Full eeply softreset (G1/b238) hangs pre-/init; VRAM-only (G2/b239) once
 * Yes then later sdma0 -110 — engines likely dirty across soft reboots. */
#ifndef ATV_MINIMAL_GPU_SDMA_RESET
#define ATV_MINIMAL_GPU_SDMA_RESET 0
#endif
/* b270: match working linux-1024mb Baikal path (IOMMU off + VRAM + softreset).
 * New evidence: same neocine CRC as ps4-linux-pro; stock loader softresets+IOMMU
 * and boots Arch. Prior G1/b238 ban was softreset-only under MINIMAL without IOMMU. */
#ifndef ATV_MINIMAL_STOCK_BAIKAL
#define ATV_MINIMAL_STOCK_BAIKAL 0
#endif

#ifndef ATV_BAIKAL_QUIESCE_MASK
#define ATV_BAIKAL_QUIESCE_MASK 0u
#endif

#define ATV_BAIKAL_QUIESCE_CELL (ATV_BAIKAL_QUIESCE_MASK & 7u)

#endif
