/* GoldHEN payload runner, retained from the externally verified Linux boot.
 * Bundled in the PKG and delivered over loopback, not executed by the app. */
#include "kernel.h"
#include "module.h"
#include "file.h"
#undef errno
#include "local-payload-image.h"
#include "kexec-images.h"
#include "boot-inputs.h"
#include "boot-control.h"
#include "launch-protocol.h"
#include "display-release.h"
#include "build-id.h"
#include "boot-profile-payload.h"
#define FN(name,type) ((type)((char*)memory+PAYLOAD_##name))
#define VAR(name,type) (*(type*)((char*)memory+PAYLOAD_##name))
struct result { unsigned int magic; int stage,rc,cancel_rc; unsigned long long elapsed,nonce; unsigned short firmware,firmware_base; int southbridge; struct atv_boot_report report; };
_Static_assert(__builtin_offsetof(struct result,report)==sizeof(struct atv_launch_status),"result begins with launch status");
static struct result out;
/* Same notification ABI as OpenOrbis's OrbisNotificationRequest. Kept local
 * because this freestanding runner does not link the native app's SDK libc. */
struct startup_notification { int type,req_id,priority,msg_id,target_id,user_id,unk1,unk2,app_id,error_num,unk3; unsigned char use_icon; char message[1024],icon[1024],extra[1024]; };
_Static_assert(sizeof(struct startup_notification)==3120,"notification ABI");
/* Orbis warm reboot when kexec/handoff did not complete; never after stage-11 kill OK. */
static void payload_warm_reboot_orbis(void){
 int (*reboot_sys)(void)=0;

 if(!out.rc)
  return;
 if(getFunctionAddressByName(libKernelHandle,"sceKernelReboot",&reboot_sys)||!reboot_sys)
  return;
 (void)reboot_sys();
 if(sceKernelSleep)
  (void)sceKernelSleep(60);
}
static void notice_failure(void){
 int (*notify)(int,void*,size_t,int)=0;
 if(!out.rc||getFunctionAddressByName(libKernelHandle,"sceKernelSendNotificationRequest",&notify)||!notify)return;
 struct startup_notification note={0};note.target_id=-1;
 const char *message=out.rc==12?"Android TV could not reserve Linux memory; startup stopped, install preserved.":"Android TV startup stopped; see the saved boot log.";
 unsigned i=0;while(message[i]&&i<sizeof(note.message)-1){note.message[i]=message[i];i++;}
 notify(0,&note,sizeof(note),0);
}
static int save(void){int f=open(ATV_RESULT_PATH,O_WRONLY|O_TRUNC,0600);if(f<0)return -1;int ok=write(f,&out,sizeof(out))==sizeof(out);close(f);return ok?0:-1;}
static int control_fd=-1;
static int read_control(struct atv_launch_control *c){
 return lseek(control_fd,0,0)==0&&read(control_fd,c,sizeof(*c))==sizeof(*c)?0:-1;
}
static unsigned long long clock_us(void){return sceKernelGetProcessTime();}
static int (*mapmem)(void*,size_t,int,int,int,off_t,void**);
static int (*unmapmem)(void*,size_t);
static void copybytes(void*d,const void*s,size_t n){for(size_t i=0;i<n;i++)((unsigned char*)d)[i]=((const unsigned char*)s)[i];}
static void u32_hex(char *d, size_t cap, unsigned v)
{
	static const char *h = "0123456789abcdef";
	unsigned i;

	if (cap < 11)
		return;
	for (i = 0; i < 8; i++)
		d[7 - i] = h[v & 15], v >>= 4;
	d[8] = 0;
}
static void u64_hex(char *d, size_t cap, unsigned long long v)
{
	static const char *h = "0123456789abcdef";
	unsigned i;

	if (cap < 19)
		return;
	for (i = 0; i < 16; i++)
		d[15 - i] = h[v & 15], v >>= 4;
	d[16] = 0;
}
static void dec_append(char *buf, size_t cap, size_t *pos, int v)
{
	char tmp[16];
	unsigned u = v < 0 ? (unsigned)(-v) : (unsigned)v;
	int i = 0;

	if (v < 0 && *pos + 1 < cap)
		buf[(*pos)++] = '-';
	do {
		tmp[i++] = (char)('0' + (u % 10));
		u /= 10;
	} while (u && i < (int)sizeof(tmp));
	while (i > 0 && *pos + 1 < cap)
		buf[(*pos)++] = tmp[--i];
}
static void str_append(char *buf,size_t cap,size_t *pos,const char *s){
 while(*s&&*pos+1<cap)buf[(*pos)++]=*s++;
}
static void write_kexec_e820_log(void *mem){
 char buf[2048];size_t n=0;
 int fd;
#define FN_MEM(name,type) ((type)((char*)mem+PAYLOAD_##name))
 if(FN_MEM(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(
   0,ATV_BOOT_E820_DUMP,buf,sizeof(buf),0,0))return;
#undef FN_MEM
 while(n<sizeof(buf)&&buf[n])n++;
 fd=open(ATV_KEXEC_E820_LOG,O_WRONLY|O_CREAT|O_TRUNC,0644);
 if(fd<0)return;
 if(n)(void)write(fd,buf,n);
 close(fd);
}
/* b192: read prior-boot early scratch (survives soft reboot, not power cycle). */
static void write_early_scratch_log(void *mem){
 char buf[256];size_t n=0;int fd;
#define FN_MEM(name,type) ((type)((char*)mem+PAYLOAD_##name))
 if(FN_MEM(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(
   0,ATV_BOOT_SCRATCH_DUMP,buf,sizeof(buf),0,0))return;
#undef FN_MEM
 while(n<sizeof(buf)&&buf[n])n++;
 fd=open(ATV_EARLY_SCRATCH_LOG,O_WRONLY|O_CREAT|O_TRUNC,0644);
 if(fd<0)return;
 if(n)(void)write(fd,buf,n);
 close(fd);
}
 static void write_kexec_prep_log(int profile,int packed_vram){
 struct atv_boot_report *r=&out.report;char buf[2048],hx[20];size_t pos=0;
 str_append(buf,sizeof(buf),&pos,"build=" ATV_BUILD_ID "\nprofile=");
 dec_append(buf,sizeof(buf),&pos,profile);
 str_append(buf,sizeof(buf),&pos," stage=");dec_append(buf,sizeof(buf),&pos,out.stage);
 str_append(buf,sizeof(buf),&pos," rc=");dec_append(buf,sizeof(buf),&pos,out.rc);
 str_append(buf,sizeof(buf),&pos,"\nstate=");dec_append(buf,sizeof(buf),&pos,(int)r->state);
 str_append(buf,sizeof(buf),&pos," vram_mb=");dec_append(buf,sizeof(buf),&pos,(int)r->vram_mb);
 str_append(buf,sizeof(buf),&pos," layout_ok=");dec_append(buf,sizeof(buf),&pos,(int)r->layout_ok);
 str_append(buf,sizeof(buf),&pos," gladius=");dec_append(buf,sizeof(buf),&pos,(int)r->gpu_gladius);
 u32_hex(hx,sizeof(hx),r->initrd_addr_max);
 str_append(buf,sizeof(buf),&pos,"\ninitrd_addr_max=0x");str_append(buf,sizeof(buf),&pos,hx);
 str_append(buf,sizeof(buf),&pos," packed_vram=0x");u32_hex(hx,sizeof(hx),(unsigned)packed_vram);
 str_append(buf,sizeof(buf),&pos,hx);
 u64_hex(hx,sizeof(hx),r->initrd_pa);
 str_append(buf,sizeof(buf),&pos,"\ninitrd_pa=0x");str_append(buf,sizeof(buf),&pos,hx);
 u64_hex(hx,sizeof(hx),r->dest_end);
 str_append(buf,sizeof(buf),&pos," dest_end=0x");str_append(buf,sizeof(buf),&pos,hx);
 str_append(buf,sizeof(buf),&pos,"\ne820_kernel_ram=");
 dec_append(buf,sizeof(buf),&pos,(int)r->reserved_diag[0]);
 str_append(buf,sizeof(buf),&pos," e820_initrd_ram=");
 dec_append(buf,sizeof(buf),&pos,(int)r->reserved_diag[1]);
 if(r->initrd_pa>0ULL&&r->initrd_pa<0x04000000ULL)
  str_append(buf,sizeof(buf),&pos,"\ninitrd_staging=low\n");
 str_append(buf,sizeof(buf),&pos,"\nNo bootstrap.log: Linux died pre-/init.\n");
 int fd=open(ATV_KEXEC_PREP_LOG,O_WRONLY|O_CREAT|O_TRUNC,0644);
 if(fd<0)return;
 (void)write(fd,buf,pos);
 close(fd);
}
static void write_boot_path_note(const char *path,const char *what,int rc,size_t want){
 /* b208: append entries so kernel + initrd both survive in the HDD log. */
 char buf[512];size_t pos=0;int fd;
 static int header_done;
 if(!header_done){
  str_append(buf,sizeof(buf),&pos,"build=" ATV_BUILD_ID "\n");
  str_append(buf,sizeof(buf),&pos,"boot_dir=" ATV_BOOT_DIR "\n");
  fd=open(ATV_BOOT_PATH_CHECK_LOG,O_WRONLY|O_CREAT|O_TRUNC,0644);
  if(fd>=0){(void)write(fd,buf,pos);close(fd);}
  header_done=1;pos=0;
 }
 str_append(buf,sizeof(buf),&pos,"---\nselected=");str_append(buf,sizeof(buf),&pos,path);
 str_append(buf,sizeof(buf),&pos,"\ncheck=");str_append(buf,sizeof(buf),&pos,what);
 str_append(buf,sizeof(buf),&pos,"\nrc=");dec_append(buf,sizeof(buf),&pos,rc);
 str_append(buf,sizeof(buf),&pos," want_bytes=");dec_append(buf,sizeof(buf),&pos,(int)want);
 str_append(buf,sizeof(buf),&pos,"\n");
 fd=open(ATV_BOOT_PATH_CHECK_LOG,O_WRONLY|O_CREAT|O_APPEND,0644);
 if(fd<0)return;
 (void)write(fd,buf,pos);
 close(fd);
}
static int image(const char*path,void**data,size_t n){
 int f=open(path,O_RDONLY,0);
 if(f<0){write_boot_path_note(path,"open_failed",ATV_RC_KERNEL_MISSING,n);return ATV_RC_KERNEL_MISSING;}
 off_t got=lseek(f,0,2);
 if(got!=(off_t)n||lseek(f,0,0)<0){
  close(f);
  write_boot_path_note(path,"size_mismatch",ATV_RC_BOOT_SIZE_MISMATCH,n);
  return ATV_RC_BOOT_SIZE_MISMATCH;
 }
 int r=mapmem(0,(n+16383)&~(size_t)16383,3,0x1002,-1,0,data);if(r){close(f);return r;}
 size_t pos=0;while(pos<n){ssize_t rd=read(f,(char*)*data+pos,n-pos);if(rd<=0){close(f);write_boot_path_note(path,"read_failed",-3,n);return -3;}pos+=(size_t)rd;}
 close(f);write_boot_path_note(path,"loaded_ok",0,n);return 0;
}
static void append_tag(char *args,size_t cap,const char *tag){
 size_t used=0;while(args[used])used++;
 int tlen=atv_strlen_local(tag);
 if(used+tlen>=cap)return;
 copybytes(args+used,tag,tlen+1);
}
/* b322 DMEM-destination (the live dirty-boot fix): b321b proved the FreeBSD kernel
 * page pool has a 0 MiB contiguous 2 MiB-aligned hole on a dirty console, so EVERY
 * kmem_alloc_contig reservation of the kernel/initrd fails (code 12). Orbis direct
 * memory still hands out >=8 MiB contiguous 2 MiB-aligned (the 8 MiB framebuffer
 * proves it). So we allocate two DMEM blocks (owned pages Orbis cannot reissue),
 * copy the protected-mode kernel and the initramfs into them from userland, and
 * register their PHYSICAL offsets with the loader (ATV_BOOT_DMEM_SET). The staging
 * call then points Linux's e820 + ramdisk fields at those physicals and skips the
 * kernel-pool reserve, the gather and the CRC. The blocks are kept mapped AND
 * allocated through the jump (they hold the live kernel/initrd); on an abort that
 * returns to Orbis, dmem_release() unmaps and frees them so a failed attempt never
 * leaks into the long-lived host process. */
/* b323: DMEM-destination is a CONFIRMED DEAD END (field 2026-12-31): the owned Orbis
 * direct memory sits at a high physical (~8.4 GiB) that is NOT usable as flat CPU RAM
 * for the kernel — dmem4 (run in place high) and dmem5 (copy high->low at jump) both
 * FROZE deterministically pre-/init, 2-for-2 from a CLEAN cold boot, and dmem5 could
 * not even boot clean (the proven reserve-image-only path boots clean 100%). Default
 * OFF; kept behind this flag for A/B (functions stay referenced below). The active
 * Baikal path is now reserve-image-only matched byte-for-byte to the ps4-linux-pro
 * stock loader (page-granular align + M_WAITOK reclaim), which boots a same-size
 * neocine kernel 100% first-try even on a dirty console. */
#ifndef ATV_BOOT_DMEM
#define ATV_BOOT_DMEM 0
#endif
static unsigned long long g_dmem_k, g_dmem_i, g_dmem_ispan;
static int g_dmem_ok;
/* b322: the mapped VAs + kernel-block size, kept so a return to Orbis can unmap and
 * free them (the initrd block size is g_dmem_ispan). See dmem_release(). */
static void *g_dmem_kva, *g_dmem_iva;
static unsigned long g_dmem_ksz;
/* Register (or re-register, after an ATV_BOOT_CANCEL clears the loader statics in the
 * vram-retry loop) the DMEM physical offsets with the loader. */
static int dmem_register(void *mem){
#define FN_MEM(name,type) ((type)((char*)mem+PAYLOAD_##name))
 if(!g_dmem_ok)return -1;
 return FN_MEM(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(
   0,ATV_BOOT_DMEM_SET,(void*)(unsigned long)g_dmem_i,g_dmem_ispan,(void*)(unsigned long)g_dmem_k,0);
#undef FN_MEM
}
/* Place the protected-mode kernel and the initramfs in Orbis direct memory and
 * register the offsets. Returns 0 on success (loader statics armed), nonzero on any
 * DMEM allocate/map failure (caller treats it as a boot failure — code 12 class). */
static int dmem_place(void *mem,void *kernel,size_t kbytes,
                      void *initrd,size_t ibytes){
 int(*dalloc)(off_t,off_t,unsigned long,unsigned long,int,off_t*)=0;
 int(*dmapd)(void**,unsigned long,int,int,off_t,unsigned long)=0;
 unsigned long long(*dsz)(void)=0;
 if(getFunctionAddressByName(libKernelHandle,"sceKernelAllocateDirectMemory",&dalloc)||
    getFunctionAddressByName(libKernelHandle,"sceKernelMapDirectMemory",&dmapd)||
    !dalloc||!dmapd)return -120;
 unsigned long long dmsize=0;
 if(!getFunctionAddressByName(libKernelHandle,"sceKernelGetDirectMemorySize",&dsz)&&dsz)dmsize=dsz();
 off_t searchEnd=(off_t)(dmsize?dmsize:0x280000000ULL);
 /* Single source: read the kernel boot header from the mapped image itself.
  * setup_sects @0x1f1, init_size @0x260 (x86 boot protocol). */
 size_t setup_bytes=((size_t)((const unsigned char*)kernel)[0x1f1]+1)*512;
 unsigned init_size=*(const unsigned*)((const char*)kernel+0x260);
 if(setup_bytes>=kbytes)return -121;
 size_t pm=kbytes-setup_bytes;                         /* protected-mode kernel */
 /* The kernel decompresses IN-PLACE into [image_pa, image_pa+init_size): the
  * block must cover the FULL workspace, not just the compressed image, or the
  * separately-allocated initrd (or any other DMEM) could land inside it and be
  * clobbered mid-decompress. Sizing the kernel block to init_size guarantees the
  * initrd — a distinct Orbis allocation — is disjoint from the workspace. */
 unsigned long ksz=(unsigned long)(((unsigned long long)init_size+0x1fffffULL)&~0x1fffffULL);
 unsigned long pmsz=(unsigned long)((pm+0x1fffffULL)&~0x1fffffULL);
 if(ksz<pmsz)ksz=pmsz;                                 /* workspace must hold the image */
 unsigned long isz=(unsigned long)((ibytes+0x1fffffULL)&~0x1fffffULL);
 off_t koff=0,ioff=0;void *kva=0,*iva=0;
 /* memtype 0 (WB_ONION) is CPU-coherent — proven mappable by the b322 probe. */
 if(dalloc(0,searchEnd,ksz,0x200000,0,&koff)<0||!koff)return -122;
 if(dmapd(&kva,ksz,0x33,0,koff,0x200000)<0||!kva)return -123;
 copybytes(kva,(char*)kernel+setup_bytes,pm);
 if(dalloc(0,searchEnd,isz,0x200000,0,&ioff)<0||!ioff)return -124;
 if(dmapd(&iva,isz,0x33,0,ioff,0x200000)<0||!iva)return -125;
 copybytes(iva,initrd,ibytes);
 g_dmem_k=(unsigned long long)koff;
 g_dmem_i=(unsigned long long)ioff;
 g_dmem_ispan=isz;
 g_dmem_kva=kva;
 g_dmem_iva=iva;
 g_dmem_ksz=ksz;
 g_dmem_ok=1;
 return dmem_register(mem);
}
/* b322: release the DMEM blocks when the payload returns to Orbis WITHOUT jumping to
 * Linux. On the success path the kill() jump never returns, so reaching done means the
 * boot aborted and the kernel/initrd DMEM is no longer needed. Leaving it mapped in the
 * long-lived host process that GoldHEN hijacks leaked ~40 MiB of owned, mapped direct
 * memory per failed attempt and corrupted the NEXT launch at its entry (the field
 * test-2 pre-stage-1 crash). Unmapping the VAs and freeing the physicals lets a failed
 * attempt leave the console clean, so it can be relaunched from the menu with no power
 * cycle. Idempotent: clears g_dmem_ok so a second call is a no-op. */
static void dmem_release(void){
 int(*drel)(off_t,size_t)=0;
 if(!g_dmem_ok)return;
 if(g_dmem_kva)(void)unmapmem(g_dmem_kva,g_dmem_ksz);
 if(g_dmem_iva)(void)unmapmem(g_dmem_iva,(size_t)g_dmem_ispan);
 if(!getFunctionAddressByName(libKernelHandle,"sceKernelReleaseDirectMemory",&drel)&&drel){
  if(g_dmem_k)(void)drel((off_t)g_dmem_k,g_dmem_ksz);
  if(g_dmem_i)(void)drel((off_t)g_dmem_i,(size_t)g_dmem_ispan);
 }
 g_dmem_kva=g_dmem_iva=0;g_dmem_k=g_dmem_i=0;g_dmem_ispan=0;g_dmem_ksz=0;g_dmem_ok=0;
}
int _main(void){
 initKernel();struct atv_launch_control control;
 control_fd=open(ATV_CONTROL_PATH,O_RDONLY,0);
 if(control_fd<0)return -110;
 if(read_control(&control)||!atv_control_valid(&control,control.nonce)||control.released||control.cancelled){close(control_fd);return -111;}
 out.magic=ATV_LAUNCH_MAGIC;out.nonce=control.nonce;out.stage=1;
 if(save()){close(control_fd);return -114;}
 out.rc=getFunctionAddressByName(libKernelHandle,"sceKernelMmap",&mapmem);
 out.rc|=getFunctionAddressByName(libKernelHandle,"sceKernelMunmap",&unmapmem);
 if(out.rc||!mapmem||!unmapmem){save();close(control_fd);return -1;}
 size_t first=(sizeof(local_payload_image)+16383)&~(size_t)16383;
 size_t bytes=first+((ATV_KEXEC_MAX_BYTES+16383)&~(size_t)16383);
 void *memory=0,*kernel=0,*initrd=0;
 /* Baikal consoles boot their own kernel; the others keep the tested one. */
 const char *kernel_path=ATV_BOOT_DIR "/bzImage";
 size_t kernel_bytes=ATV_KERNEL_BYTES;unsigned kernel_crc=ATV_KERNEL_CRC32;
 out.rc=mapmem(0,bytes,7,0x1002,-1,0,&memory);if(out.rc){save();close(control_fd);return -1;}
 copybytes(memory,local_payload_image,sizeof(local_payload_image));
 /* One loader per firmware, built from the same source. Firmware without
  * kernel offsets cannot run Linux and stops here, before anything is loaded.
  * The console model is recorded but not restricted: the kernel carries the
  * Slim/Pro southbridge drivers, and the launcher asks those users to report. */
 unsigned short fwver=FN(get_firmware,unsigned short(*)(void))();
 unsigned short norm=FN(normalize_fw_ver,unsigned short(*)(unsigned short))(fwver);
 out.firmware=fwver;out.firmware_base=norm;out.southbridge=FN(get_sb_id,int(*)(void))();
 const struct atv_kexec_image *loader=0;
 for(unsigned i=0;i<sizeof(atv_kexec_images)/sizeof(atv_kexec_images[0]);i++)if(atv_kexec_images[i].firmware==norm)loader=&atv_kexec_images[i];
 if(!loader){out.rc=ATV_RC_UNSUPPORTED_FIRMWARE;goto done;}
 copybytes((char*)memory+first,atv_kexec_data+loader->offset,loader->bytes);
 VAR(g_fw,void*)=FN(find_offsets_by_fw,void*(*)(unsigned short))(norm);
 VAR(g_kexec_s,char*)=(char*)memory+first;VAR(g_kexec_e,char*)=(char*)memory+first+loader->bytes;
 int sb=out.southbridge;
 int is_baikal=((sb>>16)==ATV_SB_FAMILY_BAIKAL);  /* b322: one source of truth */
 if(!VAR(g_fw,void*)){out.rc=ATV_RC_UNSUPPORTED_FIRMWARE;goto done;}
 if(sb<0){out.rc=-103;goto done;}
 out.stage=2;
 if(save()){out.rc=-114;goto done;}
 /* The small foreground app has already released its file-backed artwork.
  * Prepare Linux now; ARM still requires an explicit display release below. */
 if(is_baikal){kernel_path=ATV_BOOT_DIR "/bzImage-baikal";kernel_bytes=ATV_KERNEL_BAIKAL_BYTES;kernel_crc=ATV_KERNEL_BAIKAL_CRC32;}
 /* b207: resolve + load only after logging the exact HDD path Baikal/non-Baikal expects. */
 write_boot_path_note(kernel_path,"preflight_selected",0,kernel_bytes);
 /* b321 cut-footprint: read ONLY the kernel setup header (first page) now, so the
  * loader can reserve the two contiguous blocks BEFORE the ~20 MiB kernel+initrd
  * source is mapped (the hole is then sought when low RAM is least fragmented).
  * The full kernel+initrd are mapped only after the reservation succeeds. */
 static unsigned char hdrbuf[4096];
 {int hf=open(kernel_path,O_RDONLY,0);
  if(hf<0){out.rc=ATV_RC_KERNEL_MISSING;write_boot_path_note(kernel_path,"open_failed",ATV_RC_KERNEL_MISSING,kernel_bytes);goto done;}
  ssize_t hr=read(hf,hdrbuf,sizeof(hdrbuf));close(hf);
  if(hr<(ssize_t)sizeof(hdrbuf)){out.rc=ATV_RC_BOOT_SIZE_MISMATCH;write_boot_path_note(kernel_path,"hdr_short",ATV_RC_BOOT_SIZE_MISMATCH,kernel_bytes);goto done;}}
 int profile=atv_boot_profile_read();
 char args[1024]={0};
 out.rc=atv_boot_profile_load_cmdline(profile,args,sizeof(args));
 if(out.rc){
  out.rc=atv_boot_profile_fallback_cmdline(profile,args,sizeof(args));
  if(!out.rc)profile=(profile+1)%ATV_BOOT_PROFILE_COUNT;
 }
 if(out.rc)goto done;
 append_tag(args,sizeof(args)," androidtv.boot_id=" ATV_BUILD_ID);
 append_tag(args,sizeof(args),ATV_BOOT_PROFILE_TAG);
 if(profile>=0&&profile<10){
  char digit[2]={(char)('0'+profile),0};
  append_tag(args,sizeof(args),digit);
 }
 if(atv_strlen_local(args)>=(int)sizeof(args)-1){out.rc=-108;goto done;}
 out.stage=3;save();VAR(errno,int)=0;
 FN(kexec,void(*)(void*,void*))((char*)memory+PAYLOAD_kernel_main,0);
 out.rc=VAR(errno,int);if(out.rc)goto done;
 /* Capture prior hang locus before this launch overwrites the scratch PA. */
 write_early_scratch_log(memory);
 int vrams[4],nv=atv_boot_profile_vram_list(profile,atv_vram_mb_from_file(),vrams,4);
 /* b321 cut-footprint: reserve ro_k/ro_i from the header ALONE (cmd_line sentinel
  * ATV_BOOT_RESERVE) BEFORE mapping the 20 MiB source, so the contiguous hole is
  * sought with nothing of ours resident — then the staging call reuses the held
  * blocks (loader atv_ro_held path).
  * b327 (2026-12-31): ENABLE this for Baikal too. It was gated off for Baikal because
  * Baikal used the b322 DMEM path — now a confirmed dead end and default OFF — so
  * Baikal fell through to map-then-reserve: it mapped our own ~20 MiB kernel+initrd
  * source into low RAM FIRST, which ate the ~9 MiB hole, then code-12'd at staging
  * (field b326). Reserving BEFORE the source is mapped seeks the hole when low RAM is
  * least fragmented. The old "b321b proved a 0 MiB hole" reason no longer applies: that
  * was 2 MiB alignment measured AFTER the source map; we are page-aligned now and
  * reserve pre-map. For Baikal a failed pre-reserve is NON-fatal — fall through to the
  * old map+stage path (zero regression): the loader's staging call reserves itself when
  * nothing was pre-held. Non-Baikal keeps its fatal-on-failure behaviour. When DMEM is
  * re-enabled for an A/B, Baikal skips the pre-reserve (the DMEM path arms instead). */
 int reserve_packed=FN(pack_kexec_args,int(*)(int,unsigned short,int))(nv>0?vrams[0]:1024,fwver,sb);
 /* b328 (user "fix the app itself"): wait (bounded ~1.2 s) for the launcher to tear its
  * display + 8 MiB framebuffer down and ack via control.reserved, so the PRE-RESERVE
  * below probes the low pool with our app at its LIGHTEST resident footprint. This is the
  * test of whether our app's footprint is what shuts the ~9.6 MiB hole. Best-effort:
  * proceed after the timeout regardless (teardown is not required for correctness). */
 for(int w=0;w<24;w++){struct atv_launch_control c;
  if(!read_control(&c)&&c.reserved)break;
  sceKernelUsleep(50000);}
 if(!is_baikal || !ATV_BOOT_DMEM){
  int rr=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(hdrbuf,kernel_bytes,hdrbuf,ATV_INITRD_BYTES,(void*)ATV_BOOT_RESERVE,reserve_packed);
  /* b328 measurement: record the PRE-MAP free-block verdict (post-teardown, before the
   * ~20 MiB source is mapped) to boot-path-check.log. old_method 1/3 = a low ~9.6 MiB
   * block is free (teardown opened the hole) → should boot; 2 = none even at our lightest
   * footprint → the app is NOT the wall, pivot to the stock loader. rc stored as want. */
  (void)FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_QUERY,&out.report,sizeof(out.report),0,0);
  write_boot_path_note("premap",rr?"premap_reserve_fail":"premap_reserve_ok",(int)out.report.old_method,(size_t)rr);
  if(rr && !is_baikal){out.rc=rr;out.stage=5;save();goto done;}
 }
 out.rc=image(kernel_path,&kernel,kernel_bytes);
 if(out.rc==ATV_RC_KERNEL_MISSING||out.rc==ATV_RC_BOOT_SIZE_MISMATCH)goto done;
 if(out.rc)goto done;
 out.rc=image(ATV_BOOT_DIR "/initramfs.cpio.xz",&initrd,ATV_INITRD_BYTES);
 if(out.rc==ATV_RC_KERNEL_MISSING){out.rc=ATV_RC_INITRD_MISSING;write_boot_path_note(ATV_BOOT_DIR "/initramfs.cpio.xz","open_failed",ATV_RC_INITRD_MISSING,ATV_INITRD_BYTES);}
 if(out.rc)goto done;
 /* b322 DMEM-destination (Baikal) — DEAD END, default OFF (see ATV_BOOT_DMEM note above).
  * When enabled it copies the protected-mode kernel + initramfs into two owned Orbis
  * direct-memory blocks and registers their physical offsets; dmem_place sizes the
  * kernel block to the full decompression workspace. Left here, gated, for A/B. With
  * ATV_BOOT_DMEM 0 the loader never sees ATV_BOOT_DMEM_SET, so it uses the stock-matched
  * reserve-image-only path instead. */
 if(is_baikal && ATV_BOOT_DMEM){
  out.rc=dmem_place(memory,kernel,kernel_bytes,initrd,ATV_INITRD_BYTES);
  if(out.rc){(void)FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_QUERY,&out.report,sizeof(out.report),0,0);out.stage=5;save();goto done;}
 }
 out.stage=4;save();unsigned long long start=sceKernelGetProcessTime();
 int packed_vram_used=0;
 out.rc=-1;
 for(int vi=0;vi<nv;vi++){
  if(vi)(void)FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_CANCEL,0,0,0,0);
  int packed=FN(pack_kexec_args,int(*)(int,unsigned short,int))(vrams[vi],fwver,sb);
  /* b322: ATV_BOOT_CANCEL clears the loader's DMEM statics — re-arm before each try.
   * Gated with ATV_BOOT_DMEM (dead path, default off); reserve-image-only needs no re-arm. */
  if(is_baikal && ATV_BOOT_DMEM)(void)dmem_register(memory);
  out.rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(kernel,kernel_bytes,initrd,ATV_INITRD_BYTES,args,packed);
  if(!out.rc){packed_vram_used=packed;break;}
  (void)FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_QUERY,&out.report,sizeof(out.report),0,0);
 }
 out.elapsed=sceKernelGetProcessTime()-start;
 if(out.rc)(void)FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_QUERY,&out.report,sizeof(out.report),0,0);
 out.stage=5;save();
 if(out.rc)goto done;
 out.rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_QUERY,&out.report,sizeof(out.report),0,0);
 out.stage=6;save();
 /* b322 DMEM-destination: the loader never gathers the kernel body or the initrd
  * (they are already in DMEM, which the loader cannot read), so it cannot report
  * their CRCs — image_crc32 covers only the setup header and initrd_crc32 is 0.
  * The app loaded the frozen pinned files itself via image() (size-checked) and
  * copied them straight into DMEM, so the loader-report CRC gate does not apply.
  * Skip it for the DMEM path only; the known-good path keeps the full check. */
 if(!out.rc&&!g_dmem_ok&&(out.report.magic!=ATV_BOOT_REPORT_MAGIC||out.report.state!=1||out.report.image_crc32!=kernel_crc||out.report.initrd_crc32!=ATV_INITRD_CRC32)){
  int strict=-106;
  if(out.report.magic==ATV_BOOT_REPORT_MAGIC&&out.report.state==1&&out.report.initrd_crc32==ATV_INITRD_CRC32&&(sb>>16)==ATV_SB_FAMILY_BAIKAL){
   out.cancel_rc=ATV_RC_CRC_WARN_BAIKAL;
   strict=0;
  }
  out.rc=strict;
 }
 if(out.rc){out.cancel_rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_CANCEL,0,0,0,0);goto done;}
 if(out.report.report_version>=2){
  if(!out.report.layout_ok){
   out.rc=ATV_RC_LAYOUT_INVALID;
   out.cancel_rc=ATV_RC_LAYOUT_INVALID;
   (void)FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_CANCEL,0,0,0,0);
   goto done;
  }
  /* b322 DMEM-destination: the initrd sits at ~8 GiB BY DESIGN (Orbis DMEM); the
   * 64-bit source is in ext_ramdisk_image and the kernel relocates it down below
   * initrd_addr_max itself. So this "initrd must be below the cap" guard applies
   * only to the known-good low path, not the DMEM path. */
  if(!g_dmem_ok&&out.report.initrd_pa>(unsigned long long)out.report.initrd_addr_max){
   out.rc=ATV_RC_INITRD_ABOVE_MAX;
   out.cancel_rc=ATV_RC_INITRD_ABOVE_MAX;
   (void)FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_CANCEL,0,0,0,0);
   goto done;
  }
 }
 int event=FN(evf_open,int(*)(char*))("SceSysCoreReboot");
 if(event<0){out.rc=event;out.cancel_rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_CANCEL,0,0,0,0);goto done;}
 out.stage=7;save();
 out.rc=atv_wait_display_release(out.nonce,read_control,clock_us,sceKernelUsleep);
 if(out.rc==ATV_RC_DISPLAY_WAIT_TIMEOUT){
  out.cancel_rc=ATV_RC_FORCED_HANDOFF_DISPLAY;
  out.rc=0;
  save();
 }else if(out.rc){
  out.cancel_rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_CANCEL,0,0,0,0);
  goto done;
 }
 for(int arm_try=0;arm_try<4;arm_try++){
  out.rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_ARM,0,0,0,0);
  if(!out.rc)break;
  sceKernelUsleep(50000);
 }
 out.stage=8;save();
 if(out.rc){out.cancel_rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_CANCEL,0,0,0,0);goto done;}
 out.rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_QUERY,&out.report,sizeof(out.report),0,0);
 out.stage=9;save();
 if(out.rc||out.report.state!=2){
  (void)FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_ARM,0,0,0,0);
  sceKernelUsleep(100000);
  out.rc=FN(kexec_load,int(*)(void*,unsigned long long,void*,unsigned long long,void*,int))(0,ATV_BOOT_QUERY,&out.report,sizeof(out.report),0,0);
  if(out.rc||out.report.state!=2)out.rc=-107;
 }
 if(out.rc)goto done;
 write_kexec_e820_log(memory);
 write_kexec_prep_log(profile,packed_vram_used);
 /* b217/b218: give Orbis time after stage 9 to paint HDMI + refresh handoff-armed.log
  * before kill/jump. b218 also fixes Orbis unsigned timeout wrap that closed VideoOut early. */
 sceKernelUsleep(3500000);
 out.rc=FN(evf_cancel,int(*)(int,unsigned long long,unsigned long long))(event,0x4000,0);
 out.stage=10;save();if(out.rc<0)goto done;
 for(int kill_try=0;kill_try<4;kill_try++){
  out.rc=FN(kill,int(*)(int,int))(1,30);
  if(!out.rc)break;
  sceKernelUsleep(100000);
 }
 out.stage=11;save();
 done:save();notice_failure();
 /* b322: reaching done means no jump happened — release any DMEM so a failed Baikal
  * attempt does not leak into the host process and crash the next launch at entry. */
 dmem_release();
 /* b311: the payload only reboots after the ARM commit (stage >= 8), where Orbis is
  * already being torn down for the handoff and a black screen is the only alternative.
  * Before ARM — the never-freeze refuse (e.g. no free block -> ENOMEM at stage 4-5) and
  * every other pre-ARM stop — Orbis is still alive and still owns HDMI, so the launcher
  * paints the reason on the TV (code, attempt count, what to do), holds it, then reboots
  * itself. Rebooting here would cut that off, which is exactly what b310 did ("rebooted
  * to Orbis without showing why"). The launcher is the one place that drives the
  * pre-ARM reboot, so the HDMI "why" screen is shown 100% of the time Orbis survives. */
 if(out.rc&&out.stage>=8)
  payload_warm_reboot_orbis();
 if(kernel)unmapmem(kernel,(kernel_bytes+16383)&~(size_t)16383);
 if(initrd)unmapmem(initrd,(ATV_INITRD_BYTES+16383)&~(size_t)16383);
 unmapmem(memory,bytes);close(control_fd);return out.rc;
}
