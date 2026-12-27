"""Execute the real UI with host VideoOut stubs, including its image lifetime."""
import subprocess
import tempfile
from pathlib import Path

root=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
 d=Path(tmp);(d/'orbis').mkdir();(d/'images').mkdir()
 (d/'orbis/libkernel.h').write_text('''#include <stdint.h>
#include <sys/types.h>
int sceKernelDebugOutText(int,const char*); int sceKernelUsleep(unsigned);
size_t sceKernelGetDirectMemorySize(void);
int sceKernelAllocateDirectMemory(off_t,off_t,size_t,size_t,int,off_t*);
int sceKernelMapDirectMemory(void**,size_t,int,int,off_t,size_t);
int sceKernelReleaseDirectMemory(off_t,size_t);int sceKernelMunmap(void*,size_t);
''')
 (d/'orbis/SystemService.h').write_text('int sceSystemServiceHideSplashScreen(void);\n')
 (d/'orbis/VideoOut.h').write_text('''#define ORBIS_VIDEO_USER_MAIN 0
#define ORBIS_VIDEO_OUT_BUS_MAIN 0
#define ORBIS_VIDEO_OUT_FLIP_VSYNC 0
typedef struct {int unused;} OrbisVideoOutBufferAttribute;
typedef struct {int flipArg;} OrbisVideoOutFlipStatus;
int sceVideoOutOpen(int,int,int,void*);int sceVideoOutClose(int);
void sceVideoOutSetBufferAttribute(OrbisVideoOutBufferAttribute*,int,int,int,int,int,int);
int sceVideoOutRegisterBuffers(int,int,void**,int,OrbisVideoOutBufferAttribute*);
int sceVideoOutSubmitFlip(int,int,int,int);int sceVideoOutGetFlipStatus(int,OrbisVideoOutFlipStatus*);
''')
 for i in range(4):(d/f'images/slide-{i}.rgba').write_bytes(bytes([i+1,2,3,255])*(1280*720))
 (d/'test.c').write_text(r'''
#include "installer-ui.c"
#include <stdlib.h>
#include <assert.h>
static int flip,allocations,frees;
int sceKernelDebugOutText(int a,const char*b){(void)a;(void)b;return 0;}
int sceKernelUsleep(unsigned n){(void)n;return 0;}
size_t sceKernelGetDirectMemorySize(void){return 16*1024*1024;}
int sceKernelAllocateDirectMemory(off_t a,off_t b,size_t n,size_t align,int t,off_t*out){
 (void)a;(void)b;(void)align;(void)t;assert(n==MEMORY_BYTES);*out=0;allocations++;return 0;}
int sceKernelMapDirectMemory(void**out,size_t n,int p,int f,off_t o,size_t a){
 (void)p;(void)f;(void)o;(void)a;*out=calloc(1,n);return *out?0:-1;}
int sceKernelReleaseDirectMemory(off_t o,size_t n){(void)o;(void)n;frees++;return 0;}
int sceKernelMunmap(void*p,size_t n){(void)n;free(p);return 0;}
int sceVideoOutOpen(int a,int b,int c,void*d){(void)a;(void)b;(void)c;(void)d;return 8;}
int sceVideoOutClose(int v){assert(v==8);return 0;}
void sceVideoOutSetBufferAttribute(OrbisVideoOutBufferAttribute*a,int b,int c,int d,int e,int f,int g){
 (void)a;(void)b;(void)c;(void)d;(void)e;(void)f;(void)g;}
int sceVideoOutRegisterBuffers(int v,int a,void**p,int n,OrbisVideoOutBufferAttribute*b){
 (void)v;(void)a;(void)b;assert(n==2&&p[0]&&p[1]);return 0;}
int sceVideoOutSubmitFlip(int v,int b,int mode,int id){(void)v;(void)b;(void)mode;flip=id;return 0;}
int sceVideoOutGetFlipStatus(int v,OrbisVideoOutFlipStatus*s){(void)v;s->flipArg=flip;return 0;}
int sceSystemServiceHideSplashScreen(void){return 0;}
int main(void){
 assert(installer_ui_init()==0);assert(allocations==1);
 for(int i=0;i<4;i++)assert(slide_fds[i]>=0);
 /* Existing descriptors keep rendering after filesystem visibility changes. */
 assert(rename(ATV_ARTWORK_ROOT,ATV_ARTWORK_ROOT ".hidden")==0);
 installer_ui_progress(10,100);assert(buffers[buffer_index^1][0]==0xff030201);
 installer_ui_boot_status("Preparing Android TV memory","Checking memory");
 for(int i=0;i<4;i++)assert(slide_fds[i]==-1);
 for(int i=0;i<5;i++)installer_ui_boot_status("Preparing Android TV memory","Checking memory");
 assert(buffers[0][0]==0xff030201&&buffers[1][0]==0xff030201);
 /* b307: the boot panel is the bottom band (the TV picture above stays visible): title,
  * one row, bar, footer, all inside the setup panel's band and the overscan-safe area. */
 assert(BOOT_PANEL_Y>=538&&BOOT_TITLE_Y>BOOT_PANEL_Y&&BOOT_ROW_Y>=BOOT_TITLE_Y+40);
 assert(BOOT_ROW_Y+BOOT_ROW_DY+25<=BOOT_FOOT_ROW_Y&&BOOT_BAR_Y>=BOOT_ROW_Y+26&&BOOT_BAR_Y+7<=BOOT_FOOT_ROW_Y-6);
 assert(BOOT_FOOT_ROW_Y+25<=BOOT_FOOT_Y);
 /* Every normalized stage row is one line at full width; every title fits on one line. */
 const char *rows[]={
  "handoff in 12 s | layout ok, VRAM 1024 MB, initrd CRC 29f58260 | logs saved to HDD first",
  "authorizing the handoff in 2 s | logs saved to HDD (handoff-armed.log)",
  "waiting for stage 9 | layout ok, VRAM 1024 MB, initrd CRC 29f58260 | payload rc -113",
  "display closes now | black until Android TV draws its first frame | payload rc -113",
  "no stage 9 after 12 s | closing the display | see handoff-armed.log | payload rc -113",
  "120 s | SFO 02.16 | profile 0 | last launch reached stage 10",
  "0 s | SFO 02.16 | profile 0 | last launch: no Android TV logs"};
 for(unsigned i=0;i<sizeof(rows)/sizeof(rows[0]);i++)
  assert(text_width(2,rows[i],strlen(rows[i]))<=PANEL_W);
 const char *titles[]={"Stage 0: Sending the payload to GoldHEN","Stage 2: Reading the kernel and startup files",
  "Stage 3: Preparing the console for Android TV","Stage 5: Verifying Android TV is ready",
  "Stage 7: Android TV 13 ready","Stage 9: Jumping to Android TV 13","Stage 7: Handoff timeout",
  "Stage 8: Waiting for the handoff"};
 for(unsigned i=0;i<sizeof(titles)/sizeof(titles[0]);i++)
  assert(text_width(3,titles[i],strlen(titles[i]))<=PANEL_W);
 const char *warn="Black screen + white LED after this = Android TV never started.";
 assert(text_width(2,warn,strlen(warn))+16+text_width(2,ATV_BUILD_ID,strlen(ATV_BUILD_ID))<=PANEL_W);
 /* Nothing is drawn above the band once boot mode starts. */
 buffers[0][(BOOT_PANEL_Y-1)*WIDTH+PANEL_X]=0x12345678;buffers[1][(BOOT_PANEL_Y-1)*WIDTH+PANEL_X]=0x12345678;
 installer_ui_boot_status("Stage 7: Android TV 13 ready",rows[0]);installer_ui_boot_status("Stage 7: Android TV 13 ready",rows[0]);
 assert(buffers[0][(BOOT_PANEL_Y-1)*WIDTH+PANEL_X]==0x12345678&&buffers[1][(BOOT_PANEL_Y-1)*WIDTH+PANEL_X]==0x12345678);
 assert(allocations==1&&installer_ui_close()==0&&frees==1);
 /* Failure reporting can reopen the display; missing artwork is harmless. */
 assert(installer_ui_init()==0);assert(!boot_mode&&buffers[buffer_index^1][0]==0xff071327);
 installer_ui_boot_status("Startup stopped","Your installation is preserved");
 assert(installer_ui_close()==0&&allocations==frees);
 char path[512];snprintf(path,sizeof(path),ATV_ARTWORK_ROOT ".hidden/slide-0.rgba");
 int fd=open(path,O_RDWR);assert(fd>=0);unsigned char pixel[4];
 assert(atv_read_slide(fd,pixel,sizeof(pixel))==-1);assert(ftruncate(fd,4)==0);
 assert(atv_read_slide(fd,pixel,sizeof(pixel))==0&&pixel[0]==1);
 assert(atv_read_slide(-1,pixel,sizeof(pixel))==-1);close(fd);
 puts("PASS: compact boot panel in the bottom band, one row per stage, titles and rows fit; artwork uses existing display buffers; descriptors survive installer elevation and close before PREP; no further image reads or allocations; display reopens on failure; invalid image sizes rejected");
}
''')
 subprocess.run(['cc','-O2','-DEDITION_GIB=32','-DATV_ARTWORK_ROOT="'+str(d/'images')+'"',
 '-I'+str(d),'-I'+str(root/'source'),str(d/'test.c'),'-o',str(d/'test')],check=True)
 subprocess.run([str(d/'test')],check=True,timeout=10)
