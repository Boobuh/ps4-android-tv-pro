/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b256-k1d-pci-biosirq"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.66"
/* b256 K1-d: b255 K1-c reached /init (phase=r2-pre-switch-root, neocine 5.4) but
 * amdgpu GLADIUS sdma0 ring test failed (-110); dmesg: can't find IRQ for PCI INT A.
 * User blue blink 3–5s = post-/init GPU fail (not pre-/init white 15s).
 * Sole new axis: pci=biosirq on R2 keep bootargs. Keep full R2 + G2 + vram1024. */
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
