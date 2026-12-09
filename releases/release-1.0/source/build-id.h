/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b252-hz-periodic"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.62"
/* b252 K11: b251 tsc=reliable still orbis-pre-jump-cleared / white LED 15s hard
 * (stamp b251; launcher 5/5 bootargs 434/0x45a333bb; stage9/state2).
 * Sole new axis: CONFIG_HZ_PERIODIC=y (drop NO_HZ_IDLE). Keep tsc=reliable +
 * maxcpus=1 + tick accounting + PSI off + =m + G2. */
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
