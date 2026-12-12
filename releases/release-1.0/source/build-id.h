/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b260-k1h-orbis-gpu-clear"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.70"
/* b260 K1-h: pull still showed b258 (b259 never Package-Installed). K1-f SDMA in
 * cpu_quiesce_gate clearly hangs. Answer to dirty GPU from code: clear while Orbis
 * is alive in sys_kexec prepare (fail0verflow + udelay), NOT in quiesce.
 * Quiesce stays pure G2 configure_vram only (b239 anchor). Clean R2 bootargs. */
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
