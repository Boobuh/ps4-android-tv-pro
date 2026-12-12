/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b266-o2-android-g2-runpm0"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.76"
/* b266 O2: b265 R2 HDMI Yes — Initialized amdgpu (no sdma -110) then Nazky→Arch
 * (expected). Android return: clean android-pro (6.15 + Lineage initramfs + vram4096),
 * same G2 loader, +amdgpu.runpm=0 (HDMI fix from b265). No R2 leftovers (b240 lesson).
 * b241 was clean Android+G2 without runpm0 and died pre-/init — retest with runpm0. */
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
#define ATV_MINIMAL_GPU_SDMA_RESET 0
#define ATV_ORBIS_GPU_CLEAR 0
#define ATV_ORBIS_GPU_HALT 0
