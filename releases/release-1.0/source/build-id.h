/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b261-k1h-orbis-gpu-clear"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.71"
/* b261 K1-h: b259 amdgpu.dpm=0 No for HDMI (/init Yes, sdma0 -110 same as b255).
 * Dirty RAM clear not needed for this class. Dirty GPU engines are — clear in Orbis
 * sys_kexec prepare (fail0verflow+udelay), NOT quiesce (G1/K1-f hang). Quiesce=G2.
 * Same axis as b260; SFO bump so Package Install cannot be skipped. Clean R2 args. */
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
#define ATV_ORBIS_GPU_CLEAR 1
