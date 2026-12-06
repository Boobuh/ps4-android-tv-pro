/*
 * Baikal Pro kexec quiesce matrix (HPET always off — b189 ruled poke harmful).
 *
 * Axes (each Y/N → 8 cells):
 *   ATV_BQ_IOMMU  clear bit0 at 0xfc000018
 *   ATV_BQ_MSI    disableMSI on Baikal funcs 0–7
 *   ATV_BQ_GPU    configure_vram + eeply softreset + HDMI pin defaults
 *
 * Set ATV_BAIKAL_QUIESCE_MASK to the cell under test, bump ATV_BUILD_ID to match,
 * rebuild/upload PKG, Package Install + open once, then:
 *   bash scripts/android-tv-console-check-all-logs.sh
 * Success = bootstrap.log / progress.log present. Else mark cell No and advance.
 *
 * Cell map — keep in sync with docs/BAIKAL-QUIESCE-MATRIX.json (do not re-test "no"):
 *   0x0 none          → b195 No
 *   0x1 IOMMU         → b194 No
 *   0x2 MSI           → untested (next after 4+6)
 *   0x3 IOMMU|MSI     → b193 No
 *   0x4 GPU           → b197 shipped (console pending)
 *   0x5 IOMMU|GPU     → b196 No
 *   0x6 MSI|GPU       → untested
 *   0x7 IOMMU|MSI|GPU → b190/b191 No
 */
#ifndef ATV_BAIKAL_QUIESCE_H
#define ATV_BAIKAL_QUIESCE_H

#define ATV_BQ_IOMMU (1u << 0)
#define ATV_BQ_MSI   (1u << 1)
#define ATV_BQ_GPU   (1u << 2)

#ifndef ATV_BAIKAL_QUIESCE_MASK
/* b197 cell 4 — GPU only (IOMMU/MSI off); pair with HDMI-capable bootargs. */
#define ATV_BAIKAL_QUIESCE_MASK (ATV_BQ_MSI | ATV_BQ_GPU)
#endif

#define ATV_BAIKAL_QUIESCE_CELL (ATV_BAIKAL_QUIESCE_MASK & 7u)

#endif
