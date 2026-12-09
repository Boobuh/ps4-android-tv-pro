/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b249-tick-accounting"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.59"
/* b249 K8: b248 NO_HZ_IDLE still orbis-pre-jump-cleared / white LED 15s hard.
 * Sole new axis: CONFIG_TICK_CPU_ACCOUNTING=y / VIRT_CPU_ACCOUNTING_GEN=n.
 * Keep NO_HZ_IDLE + PSI off + =m + preempt=voluntary + G2 configure_vram. */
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
