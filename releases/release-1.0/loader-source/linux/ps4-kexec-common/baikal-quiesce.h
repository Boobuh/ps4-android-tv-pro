/*
 * Baikal Pro kexec quiesce matrix (HPET always off — b189 ruled poke harmful).
 *
 * MATRIX CLOSED (b200): every cell 0–7 console-tested No (pre-/init).
 * b201+: ATV_MINIMAL_BOOT omits Baikal IOMMU/MSI MMIO.
 * b228: configure_vram + eeply softreset → 15s hard hold.
 * b229: configure_vram only → 15s hard hold (ruled out).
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

#ifndef ATV_BAIKAL_QUIESCE_MASK
#define ATV_BAIKAL_QUIESCE_MASK 0u
#endif

#define ATV_BAIKAL_QUIESCE_CELL (ATV_BAIKAL_QUIESCE_MASK & 7u)

#endif
