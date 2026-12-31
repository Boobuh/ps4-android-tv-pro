/* The app stays visible while GoldHEN prepares Linux in ScePartyDaemon.
 * Only the receiver executes the handoff. This app releases its display when
 * preparation is verified, then acknowledges that condition to the receiver. */
#include "../loader-source/linux/ps4-kexec-common/boot-control.h"
#include "build-id.h"
#include "ps4-stat-abi.h"
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <stddef.h>
#include <sys/stat.h>
#include <orbis/libkernel.h>
#include "payload-send.h"
#include "ps4-orbis-reboot.h"
#include "bundled-payload.h"
#include "installer-ui.h"
#include "launch-progress.h"
#include "launch-protocol.h"
#include "boot-profile-launcher.h"
#include "boot-install-verify.h"
#include "atv-hdd-io.h"
#ifndef ROOT
#define ROOT "/user/app/ps4-android"
#endif
extern int ps4_as_root(void (*fn)(void *),void *arg);
/* Soft reboot only helps if kexec ARM never runs (Orbis still alive). After a successful
 * jump the CPU leaves Orbis — this timer never fires. Prefer PS4 power-button soft restart
 * (not unplug) so early-boot scratch can survive if Linux wrote ATV* before hang. */
#define ATV_AUTOREBOOT_AFTER_PAYLOAD_US (20ULL * 1000000ULL)
#define ATV_LAUNCH_HARD_TIMEOUT_US (300ULL * 1000000ULL)
static int logfd=-1,controlfd=-1,resultfd=-1,access_error;
static unsigned g_attempt; /* b311: persisted startup-attempt count, shown on the HDMI failure panel */
static struct atv_launch_control control;
static int regular_file(int fd){struct stat st;return fd>=0&&!fstat(fd,&st)&&S_ISREG(st.st_mode);}
static void open_channels(void *unused){
 (void)unused;
 /* All logs live in ROOT/logs, the start before in logs/previous: after a
  * black screen the next launch would otherwise overwrite the only record
  * of how far it got. Linux moves its own logs the same way. */
 (void)mkdir(ROOT "/logs",0755);(void)mkdir(ROOT "/logs/previous",0755);
 (void)rename(ROOT "/logs/launcher.log",ROOT "/logs/previous/launcher.log");
 logfd=open(ROOT "/logs/launcher.log",O_WRONLY|O_CREAT|O_TRUNC|O_NOFOLLOW,0600);
 controlfd=open(ATV_CONTROL_PATH,O_RDWR|O_CREAT|O_NOFOLLOW,0600);
 resultfd=open(ATV_RESULT_PATH,O_RDWR|O_CREAT|O_NOFOLLOW,0600);
 /* b311: bump a persisted startup-attempt count so the HDMI failure panel can show how
  * many times startup has been tried. One small HDD file; survives reboots. */
 {int af=open(ROOT "/logs/attempts",O_RDWR|O_CREAT|O_NOFOLLOW,0600);
  if(af>=0){char nb[16]={0};ssize_t r=pread(af,nb,sizeof(nb)-1,0);unsigned v=0;
   if(r>0)for(ssize_t i=0;i<r&&nb[i]>='0'&&nb[i]<='9';i++)v=v*10u+(unsigned)(nb[i]-'0');
   g_attempt=v+1;char ob[16];int ol=snprintf(ob,sizeof(ob),"%u\n",g_attempt);
   if(ol>0&&ftruncate(af,0)==0)(void)pwrite(af,ob,(size_t)ol,0);close(af);}}
 if(!regular_file(logfd)||!regular_file(controlfd)||!regular_file(resultfd))goto failed;
 if(ftruncate(controlfd,0)||ftruncate(resultfd,0))goto failed;
 if(write(controlfd,&control,sizeof(control))!=(ssize_t)sizeof(control)||fsync(controlfd))goto failed;
 return;
failed:access_error=errno?errno:EIO;
}
static void marker(const char *s){
 sceKernelDebugOutText(0,s);
 if(logfd>=0){ssize_t n=write(logfd,s,strlen(s));if(n>=0)(void)fsync(logfd);}
}
/* Linux can't log anything if it stops before its startup script runs (for
 * example a kernel that hangs on unsupported hardware). Catch that here: if
 * the last launch handed over to Linux but Linux's progress.log is older than
 * that launch's log, Linux never got as far as writing it. */
static void previous_start_note(void *unused){
 (void)unused;
 char text[8192];struct stat last,linux_log;
 int fd=open(ROOT "/logs/previous/launcher.log",O_RDONLY|O_NOFOLLOW);if(fd<0)return;
 ssize_t n=read(fd,text,sizeof(text)-1);int ok=fstat(fd,&last);close(fd);
 if(n<=0||ok)return;text[n]=0;
 if(!strstr(text,"authorizing the prepared Linux handoff"))return;
 if(stat(ROOT "/logs/progress.log",&linux_log)||linux_log.st_mtime<last.st_mtime)
  marker("Previous start: handed over to " ATV_OS_NAME ", but it never wrote its logs, so it stopped before its startup (kernel, southbridge or display).\n");
 else marker("Previous start: " ATV_OS_NAME " ran; its logs are in this folder.\n");
}
static int g_boot_verify_failed;
static int g_package_stamp_stale;
static int package_stamp_matches_embedded(void){
	char got[80] = {0};
	int fd = open(ROOT "/package-build-id", O_RDONLY | O_NOFOLLOW);

	if (fd < 0)
		return 0;
	ssize_t n = read(fd, got, sizeof(got) - 1);
	close(fd);
	if (n <= 0)
		return 0;
	got[n] = 0;
	while (n > 0 && (got[n - 1] == '\n' || got[n - 1] == '\r'))
		got[--n] = 0;
	return strcmp(got, ATV_BUILD_ID) == 0;
}
static void boot_install_verify_note(void *unused){
	(void)unused;
	if (atv_hdd_only_paths_ok(marker))
		marker("HDD-only path check failed — refusing USB storage roots.\n");
	(void)atv_sfo_app_ver_check(marker);
	g_boot_verify_failed = atv_boot_assets_verify(ROOT "/boot", marker);
	atv_package_build_stamp_note(marker);
	if (g_boot_verify_failed)
		marker("Boot verify: HDD boot/ size/CRC does not match this PKG — install latest PKG, open app once.\n");
	g_package_stamp_stale = package_stamp_matches_embedded() ? 0 : 1;
	if (g_package_stamp_stale)
		marker("Package stamp STALE: install Android-TV-baikal-kernel.pkg in GoldHEN Package Installer, then open this app once.\n");
}
static void boot_profile_note(void *unused){
 (void)unused;
 int p=atv_boot_profile_sync_for_launch(ROOT);
 const struct atv_boot_profile_row *row=&atv_boot_profiles[p];
 char line[192];
 snprintf(line,sizeof(line),"Boot profile %d: %s (see docs/BOOT-FALLBACK.md)\n",p,row->label);
 marker(line);
}
/* Mirrors key launcher.log lines; written to boot-screen.log and pre-jump-summary.log. */
static char screen_extras[720];
/* b307: the same facts as one normalized on-screen row ("SFO 02.16 | profile 0 | ..."). */
static char g_screen_row[160];
static void fill_screen_extras(void *unused){
 (void)unused;
 char text[8192],prev_build[96]="(none)",prev_stage[80]="";
 int profile=atv_boot_profile_sync_for_launch(ROOT);
 if(profile<0||profile>=ATV_BOOT_PROFILE_COUNT)profile=0;
 int silent=0;
 int fd=open(ROOT "/logs/previous/launcher.log",O_RDONLY|O_NOFOLLOW);
 if(fd>=0){
  ssize_t n=read(fd,text,sizeof(text)-1);
  struct stat last;
  int ok=!fstat(fd,&last);
  close(fd);
  if(n>0){
   text[n]=0;
   char *nl=strchr(text,'\n');
   if(nl){
    size_t len=(size_t)(nl-text);if(len>=sizeof(prev_build))len=sizeof(prev_build)-1;
    memcpy(prev_build,text,len);prev_build[len]=0;
   }else snprintf(prev_build,sizeof(prev_build),"%.*s",(int)sizeof(prev_build)-1,text);
   if(strstr(text,"never wrote its logs"))silent=1;
   else if(ok&&strstr(text,"authorizing the prepared Linux handoff")){
    struct stat plog;
    if(stat(ROOT "/logs/progress.log",&plog)||plog.st_mtime<last.st_mtime)silent=1;
   }
   char *st=strstr(text,"Startup stage=");
   if(st){
    char *e=strchr(st,'\n');
    size_t len=e?(size_t)(e-st):strlen(st);
    if(len>=sizeof(prev_stage))len=sizeof(prev_stage)-1;
    memcpy(prev_stage,st,len);prev_stage[len]=0;
   }
  }
 }
 /* b197: surface early-boot scratch on Orbis UI (survives soft reboot only). */
 char scratch_note[72]="";
 {
  int sfd=open(ROOT "/logs/early-boot-scratch.log",O_RDONLY|O_NOFOLLOW);
  if(sfd>=0){
   char sbuf[256]={0};ssize_t sn=read(sfd,sbuf,sizeof(sbuf)-1);close(sfd);
   if(sn>0){
    sbuf[sn]=0;
    char *sp=strstr(sbuf,"scratch=");
    char *dec=strstr(sbuf,"decode=");
    if(sp&&dec){
     char *nl=strchr(dec,'\n');if(nl)*nl=0;
     char *nl2=strchr(sp,'\n');if(nl2)*nl2=0;
     snprintf(scratch_note,sizeof(scratch_note),"\n%s %s",sp,dec);
    }
   }
  }
 }
 /* b206: show SFO APP_VER on Orbis UI — Library "v 01.xx" is this field, not ATV_BUILD_ID. */
 {
  char last[48]="";
  if(silent)snprintf(last,sizeof(last)," | last launch: no " ATV_OS_NAME " logs");
  else if(prev_stage[0]){
   int ps=0,v;  /* highest stage the previous launch logged */
   for(const char *q=strstr(text,"Startup stage=");q;q=strstr(q+1,"Startup stage="))
    if(sscanf(q,"Startup stage=%d",&v)==1&&v>ps)ps=v;
   snprintf(last,sizeof(last)," | last launch reached stage %d",ps);
  }
  snprintf(g_screen_row,sizeof(g_screen_row),"SFO " ATV_APP_VER " | profile %d%s",profile,last);
 }
 if(silent)
  snprintf(screen_extras,sizeof(screen_extras),
   "SFO " ATV_APP_VER " | " ATV_BUILD_ID "\nProfile %d | last: no " ATV_OS_NAME " logs%s",profile,scratch_note);
 else if(prev_stage[0])
  snprintf(screen_extras,sizeof(screen_extras),
   "SFO " ATV_APP_VER " | " ATV_BUILD_ID "\nProfile %d\n%s%s",profile,prev_stage,scratch_note);
 else
  snprintf(screen_extras,sizeof(screen_extras),
   "SFO " ATV_APP_VER " | " ATV_BUILD_ID "\nProfile %d%s",profile,scratch_note);
}
static int flag_at(off_t offset){
 unsigned int flag=1;
 return pwrite(controlfd,&flag,sizeof(flag),offset)==sizeof(flag)&&!fsync(controlfd)?0:-1;
}
#if defined(ATV_MINIMAL_BOOT) && ATV_MINIMAL_BOOT
/* b213: longer on-screen window to read CRC/layout + HDD log hints before black.
 * b292 tried 5/2 s here and died after the jump, before /init (dest_end 0x91d8510,
 * under the size ceiling): keep 12/8 until a build proves a shorter wait. */
#define ATV_HANDOFF_COUNTDOWN_DEFAULT 12
#define ATV_HANDOFF_COUNTDOWN_FAST 8
#else
#define ATV_HANDOFF_COUNTDOWN_DEFAULT 5
#define ATV_HANDOFF_COUNTDOWN_FAST 2
#endif
static int handoff_countdown_seconds(void){
 return atv_prev_launch_handoff_silent(ROOT)?ATV_HANDOFF_COUNTDOWN_FAST:ATV_HANDOFF_COUNTDOWN_DEFAULT;
}
/* Filled by log_kexec_prepared — written under root to HDD (boot-screen, handoff-armed). */
static char g_kexec_screen[480];
/* b307: one on-screen row part, e.g. "layout ok, VRAM 1024 MB, initrd CRC 29f58260". */
static char g_kexec_row[96];
static char g_kexec_hdd[960];
static int acknowledge_handoff_release(void){
 int attempt;
 for(attempt=0;attempt<10;attempt++){
  if(!flag_at(offsetof(struct atv_launch_control,released)))return 0;
  sceKernelUsleep(50000);
 }
 return -1;
}
static void release_display_best_effort(void){
 int rc=installer_ui_close();
 if(rc){
  marker("display close failed; retrying for " ATV_OS_NAME " handoff\n");
  for(int i=0;i<4;i++){
   sceKernelUsleep(100000);
   rc=installer_ui_close();
   if(!rc)break;
  }
 }
 if(rc)
  marker("display may still be open; authorizing handoff anyway so kexec can ARM\n");
}
static void close_channels(void){
 if(logfd>=0)close(logfd);if(controlfd>=0)close(controlfd);if(resultfd>=0)close(resultfd);
 logfd=controlfd=resultfd=-1;
}
static int fail_with_detail(const char *message,const char *explanation,int code){
 char detail[160],log[320];
 if(explanation)snprintf(detail,sizeof(detail),"%s (code %d)",explanation,code);
 else snprintf(detail,sizeof(detail),"Startup stopped (code %d). See logs/launcher.log.",code);
 snprintf(log,sizeof(log),"%s: %d (startup attempt #%u)\n",message,code,g_attempt);marker(log);
 if(code==ECONNREFUSED){
  message="BinLoader unavailable. Press PS, fully close this app, then toggle BinLoader off and on.";
  snprintf(detail,sizeof(detail),"Reopen Android TV to continue. Installation is preserved. (code %d)",code);
 }
 if(code==ENOMEM){
  /* Linux needs one large contiguous block; long PS4 sessions fragment memory. */
  message="Restart your PS4, then open Android TV again";
  snprintf(detail,sizeof(detail),"There wasn't enough free memory to start " ATV_OS_NAME ". This is common right after installing or updating. Nothing was changed. (code %d)",code);
 }
 /* Everything the PS4 side can stop on is explained here, so a report says
  * what happened rather than only a number. Nothing below changes the PS4. */
 const char *advice=NULL;
 switch(code){
 case ATV_RC_KERNEL_MISSING:
  message="bzImage not found on HDD";
  advice="Expected /user/app/ps4-android/boot/bzImage-baikal (Baikal) or bzImage. Reinstall PKG, open app once. See logs/boot-path-check.log";break;
 case ATV_RC_INITRD_MISSING:
  message="initramfs missing on HDD";
  advice="Expected /user/app/ps4-android/boot/initramfs.cpio.xz. Reinstall PKG and open app once.";break;
 case ATV_RC_BOOT_SIZE_MISMATCH:
  message="Boot file size does not match this PKG";
  advice="HDD boot/ is stale or partial. Reinstall PKG, open app once (FTP alone is not enough).";break;
 case -1:case -2:case -3:case -104:case -105:case -108:
  message="Android TV's startup files are missing or damaged";
  advice="Open Android TV again to repair them. Your Android data is kept. Check logs/boot-path-check.log";break;
 case -103:
  message="Couldn't identify this console's southbridge";
  advice="Nothing was changed. Please report your console model and firmware.";break;
 case -106:
  message=ATV_OS_NAME " didn't pass its final check";
  advice="Nothing was started. Restart the PS4 and try again; report it if it repeats.";break;
 case -107:
  message=ATV_OS_NAME " couldn't be armed to start";
  advice="Nothing was started. Restart the PS4 and try again; report it if it repeats.";break;
 case EINVAL:
  if(strcmp(message,ATV_OS_NAME " preparation reported an error"))break;
  message="The " ATV_OS_NAME " loader couldn't prepare this console";
  advice="Its GPU firmware or kernel check failed. Nothing was changed. Please report your model.";break;
 case ETIMEDOUT:
  message="GoldHEN didn't finish starting " ATV_OS_NAME;
  advice="Nothing was changed. Restart the PS4, load GoldHEN and try again.";break;
 }
 if(advice)snprintf(detail,sizeof(detail),"%s (code %d)",advice,code);
 {size_t dl=strlen(detail);if(dl<sizeof(detail)-1)snprintf(detail+dl,sizeof(detail)-dl," [attempt #%u]",g_attempt);}
 if(controlfd>=0)(void)flag_at(offsetof(struct atv_launch_control,cancelled));
 (void)installer_ui_init();installer_ui_boot_error(message,detail);close_channels();return -1;
}
static int fail(const char *message,int code){return fail_with_detail(message,NULL,code);}
/* b311/b312: a pre-ARM failure happens with Orbis — and the HDMI output — still alive.
 * The payload no longer reboots before ARM (boot-payload.c), so the launcher is the one
 * place that shows the reason on the TV. It paints the "why" panel (fail_with_detail
 * above) and KEEPS it on screen. It must NOT warm-reboot: a warm reboot does not clear a
 * fragmented Orbis (only a hard power-off does — see the new-build boot procedure), so
 * rebooting into the same dirty state refuses again and loops, and after the first warm
 * reboot the display does not re-init, so the loop runs with a black screen (b311 field
 * report, 2026-12-29). Staying on the painted reason is the only non-looping behaviour,
 * and it keeps the reason on HDMI for 100% of the time Orbis survives a failed start —
 * which, since b310's never-freeze guard refuses instead of jumping when doomed, is every
 * dirty-state "no free block" refuse. The panel says to restart the PS4; the user
 * hard-powers-off, the one thing that clears the fault. */
#define ATV_FAIL_STAY_FRAMES 7200 /* 7200 * 500 ms = ~1 h: effectively "until you power off" */
static void hold_and_stay(void){
 marker("HDMI is showing the startup failure; staying on it, no reboot (a hard power-off clears a dirty Orbis)\n");
 for(int i=0;i<ATV_FAIL_STAY_FRAMES;i++){installer_ui_boot_refresh();sceKernelUsleep(500000);}
 marker("Pre-ARM failure panel shown; exiting launcher to the Orbis home screen (still no reboot)\n");
}
static int fail_hold(const char *message,int code){fail_with_detail(message,NULL,code);hold_and_stay();return -1;}
static int fail_hold_detail(const char *message,const char *explanation,int code){fail_with_detail(message,explanation,code);hold_and_stay();return -1;}
/* get_sb_id returns the raw ID (0x10300 on a CUH-1102A); the family is the top byte. */
/* The runner's result file is the launch status followed by the loader's
 * boot report; log its memory diagnostics once they are filled in. */
static void log_memory(void){
 struct atv_boot_report r;char line[512];
 if(pread(resultfd,&r,sizeof(r),sizeof(struct atv_launch_status))!=(ssize_t)sizeof(r)||!r.old_method)return;
 /* b330: old_method carries the low-window probe only (1 = a block fitting the image is
  * free, 2 = none). The b326 high-RAM bit was RETIRED — the 5-10 GiB RAM is field-confirmed
  * not pool-allocatable (project_high_ram_not_pool_allocatable); the FreeMap below now shows
  * the whole low picture, far more than the single high bit ever did. */
 int lo_free=(r.old_method==1);
 /* b329: smallest_piece now carries the swept LARGEST free contiguous low block (bytes),
  * 4..13 MiB in 1 MiB steps — the ceiling Android's ~9.16 MiB image must shrink under
  * (ps4-linux-pro's 7.45 MiB image boots dirty). 0 = nothing >=4 MiB free. */
 snprintf(line,sizeof(line),"Memory: kernel in %u pieces, initramfs in %u pieces. LARGEST free low block: %u KB (Android image=9381 KB must fit under this; ps4-linux-pro image=7633 KB boots dirty). Low image block: %s\n",
  r.kernel_pieces,r.initrd_pieces,r.smallest_piece/1024,
  lo_free?"fits":"no free block (code 12 if staging also fails)");
 marker(line);
 /* b330: render the full low-RAM free map carried in image_crc32 — 32 bands x 64 MiB
  * over [0,2GiB]; '#' = a >=2 MiB block is allocatable in that band, '.' = wired/none.
  * Band 0 covers 0-64 MiB (probed from 16 MiB up). This shows WHERE the holes are. */
 {char mapstr[33];unsigned bm=r.image_crc32;for(int b=0;b<32;b++)mapstr[b]=(bm&(1u<<b))?'#':'.';mapstr[32]=0;
  snprintf(line,sizeof(line),"FreeMap [0..2GiB], 64MiB bands, #=has>=2MiB free (band0 from 16MiB): %s\n",mapstr);
  marker(line);}
}
static void log_kexec_prepared(void){
 struct atv_boot_report r;char line[512];
 g_kexec_screen[0]=0;g_kexec_hdd[0]=0;g_kexec_row[0]=0;
 if(pread(resultfd,&r,sizeof(r),sizeof(struct atv_launch_status))!=(ssize_t)sizeof(r))return;
 if(r.magic!=ATV_BOOT_REPORT_MAGIC||r.state<1)return;
 snprintf(line,sizeof(line),
  "Kexec layout: e820_entries=%u gpu_fw=%u image_pa=0x%llx initrd_pa=0x%llx params=0x%llx hook=0x%llx\n",
  r.e820_entries,r.firmware_bytes,(unsigned long long)r.image_pa,(unsigned long long)r.initrd_pa,
  (unsigned long long)r.params_pa,(unsigned long long)r.hook_address);
 marker(line);
 snprintf(line,sizeof(line),
  "Kexec CRC: image=0x%08x initrd=0x%08x (state=%u). If no bootstrap.log after this, fault is the early " ATV_OS_NAME " kernel, not the handoff.\n",
  r.image_crc32,r.initrd_crc32,r.state);
 marker(line);
 snprintf(g_kexec_screen,sizeof(g_kexec_screen),
  "CRC img=0x%08x initrd=0x%08x st=%u\ninitrd_pa=0x%llx layout_ok=%u vram=%u",
  r.image_crc32,r.initrd_crc32,r.state,
  (unsigned long long)r.initrd_pa,(unsigned)(r.report_version>=2?r.layout_ok:0),
  (unsigned)(r.report_version>=2?r.vram_mb:0));
 snprintf(g_kexec_row,sizeof(g_kexec_row),"layout %s, VRAM %u MB, initrd CRC %08x",
  r.report_version>=2?(r.layout_ok?"ok":"BAD"):"n/a",(unsigned)(r.report_version>=2?r.vram_mb:0),r.initrd_crc32);
 snprintf(g_kexec_hdd,sizeof(g_kexec_hdd),
  "image_crc32=0x%08x\ninitrd_crc32=0x%08x\nstate=%u\n"
  "image_pa=0x%llx\ninitrd_pa=0x%llx\nparams_pa=0x%llx\n"
  "e820_entries=%u\ngpu_fw=%u\n",
  r.image_crc32,r.initrd_crc32,r.state,
  (unsigned long long)r.image_pa,(unsigned long long)r.initrd_pa,(unsigned long long)r.params_pa,
  r.e820_entries,r.firmware_bytes);
 if(r.report_version>=2){
  snprintf(line,sizeof(line),
   "Kexec diag: vram_mb=%u initrd_addr_max=%#x dest_end=%#llx layout_ok=%u gladius=%u packed_vram=%#x\n",
   r.vram_mb,r.initrd_addr_max,(unsigned long long)r.dest_end,(unsigned)r.layout_ok,
   (unsigned)r.gpu_gladius,r.packed_vram_arg);
  marker(line);
  {
   size_t used=strlen(g_kexec_hdd);
   snprintf(g_kexec_hdd+used,sizeof(g_kexec_hdd)-used,
    "vram_mb=%u\ninitrd_addr_max=%#x\ndest_end=%#llx\nlayout_ok=%u\ngladius=%u\n"
    "packed_vram=%#x\ne820_kernel_ram=%u\ne820_initrd_ram=%u\n",
    r.vram_mb,r.initrd_addr_max,(unsigned long long)r.dest_end,(unsigned)r.layout_ok,
    (unsigned)r.gpu_gladius,r.packed_vram_arg,
    (unsigned)r.reserved_diag[0],(unsigned)r.reserved_diag[1]);
  }
  snprintf(line,sizeof(line),
   "Kexec e820: kernel_in_ram=%u initrd_in_ram=%u (see logs/kexec-e820.log b155+)\n",
   (unsigned)r.reserved_diag[0],(unsigned)r.reserved_diag[1]);
  marker(line);
  if(r.initrd_pa>(unsigned long long)r.initrd_addr_max)
   marker("initrd_pa above initrd_addr_max — kernel would reject initramfs before /init\n");
  if(!r.layout_ok)
   marker("kexec layout_ok=0 — staging overlaps kernel workspace (should not reach stage 7)\n");
  if(!r.gpu_gladius)
   marker("gpu_gladius=0 — unexpected on Baikal Pro; check devid probe in payload\n");
 }
}
/* b214: always via atv_hdd_* (elevates). Never plain open(O_CREAT) on ROOT. */
static void write_pre_jump_summary(void *unused){
 (void)unused;
 char sum[2048];
 char screen_path[sizeof(ROOT)+64];
 int n;
 if(atv_hdd_ensure_logs_dir()){
  marker("HDD logs/ mkdir FAIL (atv_hdd_ensure_logs_dir)\n");
  return;
 }
 n=snprintf(sum,sizeof(sum),
  "build=%s\napp_ver=%s\nboot_dir=%s\nbaikal_kernel=bzImage-baikal\n"
  "stage=7 handoff_next=1\n"
  "note=after jump: black HDMI OK; wait 2-3 min if LED stays lit before soft power; pull logs/\n"
  "look_for=bootstrap.log progress.log boot-path-check.log kexec-prep.log "
  "in-app-preflight.log boot-verify-crc.log boot-screen.log\n"
  "%s",
  ATV_BUILD_ID,ATV_APP_VER,ATV_BOOT_DIR,
  g_kexec_hdd[0]?g_kexec_hdd:"(kexec report not captured yet)\n");
 if(n<=0||atv_hdd_write_file(ATV_PRE_JUMP_SUMMARY_LOG,sum,(size_t)n)){
  char err[128];
  snprintf(err,sizeof(err),"pre-jump-summary write FAIL errno=%d\n",errno);
  marker(err);
  return;
 }
 marker("Wrote logs/pre-jump-summary.log (HDD via atv_hdd_write_file/root)\n");
 snprintf(screen_path,sizeof(screen_path),"%s/logs/boot-screen.log",ROOT);
 n=snprintf(sum,sizeof(sum),
  "build=%s\napp_ver=%s\n"
  "screen_extras=\n%s\n"
  "kexec=\n%s\n",
  ATV_BUILD_ID,ATV_APP_VER,screen_extras,
  g_kexec_screen[0]?g_kexec_screen:"(none)");
 if(n>0&&!atv_hdd_write_file(screen_path,sum,(size_t)n))
  marker("Wrote logs/boot-screen.log (on-screen text mirror via root)\n");
 else
  marker("boot-screen.log write FAIL\n");
}
static void log_payload_post_release(void){
 struct atv_launch_status st;char line[256];
 ssize_t n=pread(resultfd,&st,sizeof(st),0);
 if(n==(ssize_t)sizeof(st)&&atv_status_valid(&st,control.nonce)&&st.stage>=8){
  snprintf(line,sizeof(line),
   "Payload last stage=%d rc=%d cancel_rc=%d (read after handoff; if stage 9–11 OK, kexec ARM ran on Orbis)\n",
   st.stage,st.rc,st.cancel_rc);
  marker(line);
 }
}
static const char *southbridge_name(int sb){
 switch(sb>>16){case 1:return "Aeolia";case 2:return "Belize";case 3:return "Baikal";case 4:return "Belize 2";default:return "unknown";}
}
static int unsupported_firmware(const struct atv_launch_status *s){
 char message[96];
 snprintf(message,sizeof(message),"Firmware %u.%02u isn't supported yet",s->firmware/100,s->firmware%100);
 return fail_hold_detail(message,"The " ATV_OS_NAME " loader has no kernel offsets for this firmware. Nothing was changed.",s->rc);
}
/* b307: one normalized title per stage, shown as "Stage N: ..." on the boot panel. */
static const char *stage_message(int stage){
 switch(stage){
 case 0:return "Sending the payload to GoldHEN";
 case 1:return "Checking the console";
 case 2:return "Reading the kernel and startup files";
 case 3:return "Preparing the console for " ATV_OS_NAME;
 case 4:return "Preparing " ATV_OS_NAME " memory";
 case 5:case 6:return "Verifying " ATV_OS_NAME " is ready";
 case 7:return ATV_OS_FULL " ready";
 case 8:return "Handoff armed";
 case 9:return "Jumping to " ATV_OS_FULL;
 default:return "Starting " ATV_OS_FULL;
 }
}
/* Boot panel: "Stage N: title" and one row. The multi-line detail goes to the logs. */
static void boot_screen(int stage,const char *title,const char *row){
 char t[96];
 snprintf(t,sizeof(t),"Stage %d: %s",stage,title?title:stage_message(stage));
 installer_ui_boot_status(t,row);
}
int atv_launch_with_progress(void){
 logfd=controlfd=resultfd=-1;access_error=0;
 memset(&control,0,sizeof(control));control.magic=ATV_LAUNCH_MAGIC;control.version=ATV_LAUNCH_VERSION;
 control.launcher_pid=(unsigned)getpid();
 control.nonce=((unsigned long long)sceKernelGetProcessTime()<<16)^(unsigned)getpid();if(!control.nonce)control.nonce=1;
 /* Open descriptors while privileged, then restore credentials BEFORE delivery. */
 int root_rc=ps4_as_root(open_channels,NULL);
 if(root_rc||access_error)return fail_hold("Cannot open Android TV startup controls",root_rc?root_rc:access_error);
 marker("Android TV for PS4 " ATV_BUILD_ID "\n");
 marker("Android TV: keeping the app visible during GoldHEN loopback startup\n");
 marker("Destination 127.0.0.1:9090; payload SHA256 " ATV_PAYLOAD_SHA256 "\n");
 (void)ps4_as_root(previous_start_note,NULL);
 (void)ps4_as_root(boot_profile_note,NULL);
 (void)ps4_as_root(boot_install_verify_note,NULL);
 (void)ps4_as_root(fill_screen_extras,NULL);
 if (g_boot_verify_failed)
	 return fail_hold("Boot files on HDD do not match this package build", EIO);
 if (g_package_stamp_stale)
	 return fail_hold("Install latest PKG from Package Installer (FTP upload is not enough)", EEXIST);
 /* Our own notification, so the console says what is starting. GoldHEN still
  * shows its BinLoader line for the payload sent just below. */
 {
  OrbisNotificationRequest note;memset(&note,0,sizeof(note));
  note.type=NotificationRequest;note.targetId=-1;
  snprintf(note.message,sizeof(note.message),"%s","PS4 Android TV Booting");
  (void)sceKernelSendNotificationRequest(0,&note,sizeof(note),0);
 }
 {
  char row[200];
  snprintf(row,sizeof(row),"0 s | %s",g_screen_row);
  boot_screen(0,NULL,row);
 }
 size_t sent=0;int rc=atv_send_payload(atv_bundled_payload,sizeof(atv_bundled_payload),&sent),saved=errno;
 char line[256];snprintf(line,sizeof(line),"Payload delivery result=%d bytes=%zu/%zu errno=%d. Delivery alone does not confirm the " ATV_OS_NAME " boot.\n",rc,sent,sizeof(atv_bundled_payload),rc?saved:0);marker(line);
 if(rc)return fail_hold(saved==ECONNREFUSED?"Enable GoldHEN > Servers > BinLoader, then open Android TV again.":"Android TV payload could not be sent",saved);
 unsigned long long started=sceKernelGetProcessTime(),last_draw=0,handoff_auth_at=0;
 int last_stage=0,handoff_authorized=0,display_closed=0,console_logged=0,memory_logged=0,kexec_logged=0;
#if !(defined(ATV_MINIMAL_BOOT) && ATV_MINIMAL_BOOT)
 int autoreboot_done=0;
#endif
 /* b217: write handoff-armed + paint HDMI BEFORE authorize (b215 raced past stage 9).
  * Payload pauses ~2.5s after stage 9 so Orbis can refresh the log. */
 for(;;){
  unsigned long long now=sceKernelGetProcessTime();
  struct atv_launch_status status;
  ssize_t n=pread(resultfd,&status,sizeof(status),0);
  if(n==sizeof(status)&&atv_status_valid(&status,control.nonce)){
   if(status.rc==ATV_RC_UNSUPPORTED_FIRMWARE)return unsupported_firmware(&status);
   if(status.stage>=5&&!memory_logged){log_memory();memory_logged=1;}
   if(status.stage>=6&&!kexec_logged){log_kexec_prepared();kexec_logged=1;}
   if(status.rc&&status.stage<8)return fail_hold(ATV_OS_NAME " preparation reported an error",status.rc);
   if(status.stage>=2&&!console_logged){
    snprintf(line,sizeof(line),"Console firmware=%u base=%u southbridge=%s (0x%x)\n",status.firmware,status.firmware_base,southbridge_name(status.southbridge),(unsigned)status.southbridge);marker(line);
    console_logged=1;
   }
   /* b328 (user "fix the app itself"): tear the launcher's display + 8 MiB framebuffer
    * down NOW — at stage 2, BEFORE the payload reserves — so the low pool is at our
    * lightest resident footprint when the pre-reserve probes it, and ack via
    * control.reserved so the payload proceeds. Setting display_closed makes the stage-9
    * display block below a no-op (the release is already done); a pre-ARM failure
    * re-inits the display in fail_with_detail to paint the reason, so "HDMI shows why"
    * is preserved. The handoff authorization (released=1) is independent of this. */
   if(status.stage>=2&&!display_closed){
    marker("b328: releasing display at stage 2 to minimise resident footprint before reserve\n");
    release_display_best_effort();
    display_closed=1;
    (void)flag_at(offsetof(struct atv_launch_control,reserved));
   }
   if(status.stage>last_stage){
    snprintf(line,sizeof(line),"Startup stage=%d elapsed_us=%llu prepare_us=%llu\n",status.stage,now-started,status.elapsed);marker(line);
    last_stage=status.stage;
   }
   if(last_stage>=7&&!handoff_authorized){
    int countdown=handoff_countdown_seconds();
    char line_note[160];
    snprintf(line_note,sizeof(line_note),ATV_OS_NAME " stage 7: handoff in %d s (HDMI+HDD log BEFORE authorize)\n",countdown);
    marker(line_note);
    write_pre_jump_summary(NULL);
    for(;countdown>0;countdown--){
     char row[200];
     snprintf(row,sizeof(row),"handoff in %d s | %s | logs saved to HDD first",
      countdown,g_kexec_row[0]?g_kexec_row:"kexec report pending");
     boot_screen(7,NULL,row);
     for(int i=0;i<20;i++){sceKernelUsleep(50000);installer_ui_boot_refresh();}
    }
    /* b217: b215 raced — payload jumped before stage-9 UI/HDD. Commit evidence first. */
    {
     char armed[640];
     int an=snprintf(armed,sizeof(armed),
      "build=%s\napp_ver=%s\nphase=pre-authorize\norbis_stage=%d\n"
      "kexec=%s\n"
      "note=HDMI held; handoff-armed written BEFORE released=1 "
      "(b215 died after authorize with no this file)\n"
      "next=payload pauses ~2.5s after stage 9 for Orbis UI; then black HDMI\n",
      ATV_BUILD_ID,ATV_APP_VER,last_stage,
      g_kexec_screen[0]?g_kexec_screen:"(none)");
     if(an>0){
      (void)atv_hdd_ensure_logs_dir();
      /* b239: wipe prior Linux logs so a hang before /init cannot leave
       * stale bootstrap/kernel from the previous PKG (b238 looked like b237). */
      {
       char clr[320];
       int cn=snprintf(clr,sizeof(clr),
        "build=%s\nphase=orbis-pre-jump-cleared\n"
        "note=awaiting " ATV_OS_NAME " /init rewrite; if this remains after hard power, "
        "/init never remounted HDD logs\n",
        ATV_BUILD_ID);
       if(cn>0){
        (void)atv_hdd_write_file(ROOT "/logs/bootstrap.log",clr,(size_t)cn);
        (void)atv_hdd_write_file(ROOT "/logs/kernel.log",clr,(size_t)cn);
        (void)atv_hdd_write_file(ROOT "/logs/kernel-tail.log",clr,(size_t)cn);
        (void)atv_hdd_write_text(ROOT "/logs/progress.log","phase=orbis-pre-jump-cleared");
        marker("Cleared " ATV_OS_NAME " bootstrap/kernel/progress markers before authorize\n");
       }
      }
      if(!atv_hdd_write_file(ROOT "/logs/handoff-armed.log",armed,(size_t)an))
       marker("Wrote logs/handoff-armed.log (pre-authorize HDMI snapshot)\n");
      else
       marker("handoff-armed.log write failed before authorize\n");
     }
#if ATV_L1_PREJUMP_DRY_RUN
     {
      char l1[512];
      int ln=snprintf(l1,sizeof(l1),
       "build=%s\napp_ver=%s\nphase=l1-dry-run-armed\n"
       "note=loader skips lretq after ATV4; expect Orbis return or hlt (no " ATV_OS_NAME ")\n"
       "look_for=white LED vs soft-recoverable Orbis; scratch may stay garbage\n",
       ATV_BUILD_ID,ATV_APP_VER);
      if(ln>0&&!atv_hdd_write_file(ROOT "/logs/l1-dry-run-armed.log",l1,(size_t)ln))
       marker("Wrote logs/l1-dry-run-armed.log (L1 pre-jump dry-run)\n");
     }
#endif
     write_pre_jump_summary(NULL);
    }
    {
     boot_screen(7,NULL,"authorizing the handoff in 2 s | logs saved to HDD (handoff-armed.log)");
     for(int i=0;i<40;i++){sceKernelUsleep(50000);installer_ui_boot_refresh();}
    }
    marker("Authorizing handoff after HDMI+HDD snapshot; VideoOut stays open\n");
    rc=acknowledge_handoff_release();
    if(rc){
     marker("released flag write failed; payload may force kexec ARM after timeout\n");
     (void)flag_at(offsetof(struct atv_launch_control,released));
    }
    handoff_authorized=1;
    /* b218: refresh now — loop-top `now` is stale after 12s countdown+2s paint.
     * Unsigned (stale_now - fresh_auth_at) wrapped and fired the 10s close immediately (b217). */
    handoff_auth_at=sceKernelGetProcessTime();
    now=handoff_auth_at;
    n=pread(resultfd,&status,sizeof(status),0);
   }
  }
  /* After authorize: catch stages 8–9 if Orbis still alive (payload pauses after stage 9). */
  if(handoff_authorized&&n==sizeof(status)&&atv_status_valid(&status,control.nonce)){
   if(status.stage>last_stage){
    snprintf(line,sizeof(line),"Startup stage=%d (display held) elapsed_us=%llu\n",status.stage,now-started);
    marker(line);
    last_stage=status.stage;
   }
   if(status.cancel_rc==ATV_RC_FORCED_HANDOFF_DISPLAY&&status.stage>=8)
    marker("Payload forced kexec ARM: display release timed out (cancel_rc=-113)\n");
   if(status.cancel_rc==ATV_RC_CRC_WARN_BAIKAL&&status.stage>=7)
    marker("Payload continuing handoff: Baikal kernel CRC mismatch on final query (logged, not fatal)\n");
   if(status.rc==ATV_RC_LAYOUT_INVALID)
    marker("Payload aborted handoff: kexec layout_ok=0 (kernel/initrd staging overlap)\n");
   if(status.rc==ATV_RC_INITRD_ABOVE_MAX)
    marker("Payload aborted handoff: initrd_pa above initrd_addr_max (kernel would drop rdinit)\n");
   if(status.stage>=8&&status.rc){
    snprintf(line,sizeof(line),"Payload error after handoff: rc=%d stage=%d (kexec may not have run)\n",status.rc,status.stage);
    marker(line);
   }
   /* Even if VideoOut already closed, record stage9-seen on HDD when we finally poll it. */
   if(display_closed&&status.stage>=9){
    static int stage9_hdd_logged;
    if(!stage9_hdd_logged){
     char armed[640];
     int an=snprintf(armed,sizeof(armed),
      "build=%s\napp_ver=%s\nphase=stage9-seen-late\norbis_stage=%d\nrc=%d\ncancel_rc=%d\n"
      "kexec=%s\nnote=stage 9 polled after display close; " ATV_OS_NAME " still needs /init for HDMI\n",
      ATV_BUILD_ID,ATV_APP_VER,status.stage,status.rc,status.cancel_rc,
      g_kexec_screen[0]?g_kexec_screen:"(none)");
     if(an>0){
      (void)atv_hdd_ensure_logs_dir();
      if(!atv_hdd_write_file(ROOT "/logs/handoff-armed.log",armed,(size_t)an))
       marker("Updated logs/handoff-armed.log (stage 9 late)\n");
     }
     stage9_hdd_logged=1;
    }
   }
   if(!display_closed){
    char rc_note[24]="";
    int stage_now=status.stage;
    if(status.rc)snprintf(rc_note,sizeof(rc_note)," | payload rc %d",status.rc);
    if(stage_now>=9){
     char row[200];
     snprintf(row,sizeof(row),"display closes now | black until " ATV_OS_NAME " draws its first frame%s",rc_note);
     boot_screen(9,NULL,row);
     installer_ui_boot_refresh();
     {
      char armed[640];
      int an=snprintf(armed,sizeof(armed),
       "build=%s\napp_ver=%s\nphase=stage9-seen\norbis_stage=%d\nrc=%d\ncancel_rc=%d\n"
       "kexec=%s\nnote=Orbis saw payload stage 9; closing VideoOut; " ATV_OS_NAME " tty0 needs /init\n",
       ATV_BUILD_ID,ATV_APP_VER,stage_now,status.rc,status.cancel_rc,
       g_kexec_screen[0]?g_kexec_screen:"(none)");
      if(an>0){
       (void)atv_hdd_ensure_logs_dir();
       if(!atv_hdd_write_file(ROOT "/logs/handoff-armed.log",armed,(size_t)an))
        marker("Updated logs/handoff-armed.log (stage 9 seen on HDMI)\n");
      }
      write_pre_jump_summary(NULL);
     }
     sceKernelUsleep(750000);
     release_display_best_effort();
     display_closed=1;
     marker("Display released after stage 9 — stages 10–11 / jump next (black HDMI expected)\n");
    }else if(handoff_auth_at&&now>=handoff_auth_at&&now-handoff_auth_at>12000000ULL){
     char row[200];
     snprintf(row,sizeof(row),"no stage 9 after 12 s | closing the display | see handoff-armed.log%s",rc_note);
     boot_screen(stage_now,"Handoff timeout",row);
     installer_ui_boot_refresh();
     sceKernelUsleep(500000);
     release_display_best_effort();
     display_closed=1;
     marker("Display released after 12s wait without stage 9\n");
    }else if(last_draw==0||now-last_draw>=250000){
     char row[200];
     snprintf(row,sizeof(row),"waiting for stage 9 | %s%s",g_kexec_row[0]?g_kexec_row:"kexec report pending",rc_note);
     boot_screen(stage_now>=8?8:stage_now,stage_now>=8?NULL:"Waiting for the handoff",row);
     last_draw=now;
    }
   }
  }
  if(!handoff_authorized&&(last_draw==0||now-last_draw>=1000000)){
   snprintf(line,sizeof(line),"%llu s | %s",((now-started)+500000)/1000000,g_screen_row);
   boot_screen(last_stage,NULL,line);
   last_draw=now;
  }
#if !(defined(ATV_MINIMAL_BOOT) && ATV_MINIMAL_BOOT)
  if(!autoreboot_done&&handoff_authorized&&now-started>=ATV_AUTOREBOOT_AFTER_PAYLOAD_US){
   autoreboot_done=1;
   marker("Auto-reboot: 20s after payload start (only if Orbis still alive; after kexec jump use soft power)\n");
   log_payload_post_release();
   int rrc=atv_orbis_request_reboot();
   snprintf(line,sizeof(line),"atv_orbis_request_reboot rc=%d\n",rrc);
   marker(line);
  }
#endif
  if(now-started>ATV_LAUNCH_HARD_TIMEOUT_US){log_payload_post_release();return fail("Android TV startup did not complete",ETIMEDOUT);}
  sceKernelUsleep(50000);
 }
}
