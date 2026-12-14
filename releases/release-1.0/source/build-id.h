/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b269-r2-restore-b265"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.79"
/* b269: b268 K1-m ip_block_mask=0xffffffdf CLEARLY BREAKS — orbis-pre-jump-cleared
 * / 15s hard (regressed past b267 /init Yes). Ban nosdma mask.
 * Restore closest working: neocine (=linux-pro bzImage CRC) + Nazky + G2 + runpm0
 * (b265 HDMI Yes). Same 5.4.247-neocine-1.1 as ps4-linux-pro; ATV delta is
 * kexec (G2 only) vs linux-1024mb softreset — softreset still banned on ATV path. */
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
