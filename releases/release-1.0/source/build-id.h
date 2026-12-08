/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b237-r2-init-hdd-log"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.47"
/* b237: b236 C2 my_edid No (same white→blue@15–25s + 15s hard). R1 e820 matches
 * PS4-Linux-Loader v25.2 — closed. Critical: R2 rescue /init never wrote ATV HDD
 * logs, so missing bootstrap ≠ pre-/init on neocine path. Arch.img mnt_count=13.
 * O3: patch R2 /init to write bootstrap/kernel/progress under
 * /user/app/ps4-android/logs after UFS mount. Keep MINIMAL / no quiesce reopen. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 0
#define ATV_SKIP_GPU_FREQ 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
