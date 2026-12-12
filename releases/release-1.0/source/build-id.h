/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b257-k1e-amdgpu-msi0"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.67"
/* b257 K1-e: b256 pci=biosirq No — stage9 OK but bootstrap stayed orbis-pre-jump-
 * cleared (pre-/init regression). b255 /init Yes + sdma0 -110; b239 same kernel/
 * initrd/bootargs/vram got HDMI despite identical "can't find IRQ for PCI INT A".
 * IRQ hint was a red herring. Sole new axis: amdgpu.msi=0 on R2 keep (no biosirq).
 * Keep G2 VRAM-only + Nazky rescue. Success=Initialized amdgpu / HDMI / Arch. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 0
#define ATV_SKIP_GPU_FREQ 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
#define ATV_MINIMAL_GPU_VRAM 1
#define ATV_MINIMAL_GPU_SOFTRESET 0
