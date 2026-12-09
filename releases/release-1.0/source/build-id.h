/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b250-maxcpus1"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.60"
/* b250 K9: b249 tick-accounting still pre-/init / white LED 15s hard (user report;
 * FTP data-channel down at pull time — same failure class as K2–K8).
 * Sole new axis: maxcpus=1 on android-pro bootargs (SMP bring-up isolate).
 * Keep tick accounting + NO_HZ_IDLE + PSI off + =m + preempt=voluntary + G2. */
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
