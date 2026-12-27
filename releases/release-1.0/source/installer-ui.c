/* Native Orbis display; installation remains on the PS4's internal disk. */
#include "installer-ui.h"
#include <orbis/libkernel.h>
#include <orbis/VideoOut.h>
#include <orbis/SystemService.h>
#include <sys/time.h>
#include "installer-font.h"
#include <stdio.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include "installer-artwork.h"
#include "installer-slide.h"
#include "build-id.h"
#define WIDTH 1280
/* PS4 internal HDD: ignore verify-skip spikes; need real written bytes per sample. */
#define ATV_UI_MAX_RATE_BYTES_SEC ((double)(40 * 1048576))
#define ATV_UI_MIN_RATE_BYTES ((uint64_t)(256 * 1024))
#define ATV_UI_RATE_BLEND 0.80
#define ATV_UI_RATE_STALE_SEC 3.0
#define HEIGHT 720
#define FRAME_BYTES (WIDTH*HEIGHT*4)
#define MEMORY_BYTES (8*1024*1024)
/* Keep all glyphs inside the visible HDMI frame (overscan-safe margins). */
#define PANEL_X 64
#define PANEL_W 1152
#define BOOT_FOOT_Y 680
/* Boot panel (stage 1 on): fixed slots, so the on-screen log box never moves or
 * shrinks between stages. Status 1 line, detail 2 lines, then the log box: 9
 * lines 26 px apart (the small font's ink is 25 px), enough for the longest
 * stage 7-9 text (8 lines). */
#define BOOT_PANEL_Y 240
#define BOOT_DETAIL_Y (BOOT_PANEL_Y+66)
#define BOOT_LOG_Y (BOOT_DETAIL_Y+64)
#define BOOT_LOG_DY 26
#define BOOT_LOG_LINES 9
#define BOOT_LOG_MAX_Y (BOOT_LOG_Y+(BOOT_LOG_LINES-1)*BOOT_LOG_DY)
#define BOOT_BAR_Y 612
#ifndef ATV_ARTWORK_ROOT
#define ATV_ARTWORK_ROOT "/app0/artwork"
#endif
static int video=-1, buffer_index, frame_id, displayed_percent=-1;
static off_t memory_offset;
static void *memory;
static uint32_t *buffers[2];
static int slide_fds[INSTALLER_SLIDE_COUNT]={-1,-1,-1,-1};
static char status[384]="Checking installation and free space";
static uint64_t done_bytes,total_bytes;
static int boot_mode;
/* Set once startup has stopped: the bar stops moving and the detail wraps. */
static int failed;
static char boot_detail[320];
static char boot_extra[720];
static void rectangle(int x,int y,int w,int h,uint32_t color){
 for(int row=y;row<y+h&&row<HEIGHT;row++){
  if(row<0)continue;
  for(int col=x;col<x+w&&col<WIDTH;col++)if(col>=0)buffers[buffer_index][row*WIDTH+col]=color;
 }
}
static void log_result(const char *op,int rc){
 char message[160];snprintf(message,sizeof(message),"[PS4ATV UI] %s: 0x%x\n",op,(unsigned)rc);sceKernelDebugOutText(0,message);
}
static void text(int x,int y,int scale,const char *message,uint32_t color){
 const unsigned char *atlas=scale==3?font34:font22;
 const unsigned char *advance=scale==3?advance34:advance22;
 for(const unsigned char *p=(const unsigned char*)message;*p;p++){
  unsigned ch=*p>=32&&*p<=126?*p-32:'?'-32;
  for(int yy=0;yy<48&&y+yy<HEIGHT;yy++)for(int xx=0;xx<40&&x+xx<WIDTH;xx++){
   if(x+xx<0||y+yy<0)continue;
   unsigned alpha=atlas[yy*3800+ch*40+xx];if(!alpha)continue;
   uint32_t *dst=&buffers[buffer_index][(y+yy)*WIDTH+x+xx],bg=*dst;
   unsigned r=(((color>>16)&255)*alpha+((bg>>16)&255)*(255-alpha))/255;
   unsigned g=(((color>>8)&255)*alpha+((bg>>8)&255)*(255-alpha))/255;
   unsigned b=((color&255)*alpha+(bg&255)*(255-alpha))/255;
   *dst=0xff000000|(r<<16)|(g<<8)|b;
  }
  x+=advance[ch];
 }
}
/* Pixel width of a string in the given font, for wrapping to the screen. */
static int text_width(int scale,const char *s,size_t n){
 const unsigned char *advance=scale==3?advance34:advance22;int w=0;
 for(size_t i=0;i<n&&s[i];i++){unsigned char c=(unsigned char)s[i];w+=advance[c>=32&&c<=126?c-32:'?'-32];}
 return w;
}
/* Longest prefix of s that fits in width pixels, preferring word / path breaks.
 * Stops at a hard newline. Break priority: space → / - _ = → character clip. */
static size_t fit_words(int scale,const char *s,int width,size_t limit){
 size_t len=0;
 while(s[len]&&s[len]!='\n'&&len<limit)len++;
 if(!len)return 0;
 if(text_width(scale,s,len)<=width)return len;
 size_t best_space=0,best_token=0;
 for(size_t i=1;i<=len;i++){
  if(text_width(scale,s,i)>width)break;
  unsigned char c=(unsigned char)s[i];
  if(c==' '||c==0||c=='\n')best_space=i;
  else if(c=='/'||c=='-'||c=='_'||c=='='||c==':'||c=='.')best_token=i;
 }
 if(best_space)return best_space;
 if(best_token)return best_token;
 while(len>1&&text_width(scale,s,len)>width)len--;
 return len?len:1;
}
/* Draw s as wrapped lines inside [x,x+max_w] and y..max_y. Returns next y. */
static int draw_wrapped(int x,int y,int scale,uint32_t color,const char *s,
                        int max_w,int max_y,int line_dy,int max_lines){
 char line[256];
 int lines=0;
 if(max_w<40)max_w=40;
 if(x<0)x=0;
 if(x+max_w>WIDTH)max_w=WIDTH-x;
 while(s&&*s&&y<=max_y&&lines<max_lines){
  while(*s=='\n')s++;
  if(!*s)break;
  size_t n=fit_words(scale,s,max_w,sizeof(line)-1);
  if(!n)break;
  memcpy(line,s,n);line[n]=0;
  while(n>0&&(line[n-1]==' '||line[n-1]=='\n'))line[--n]=0;
  if(n)text(x,y,scale,line,color);
  s+=n;
  while(*s==' ')s++;
  if(*s=='\n')s++;
  y+=line_dy;
  lines++;
 }
 if(s&&*s&&lines>=max_lines&&y-line_dy<=max_y){
  /* Last line already drawn; mark truncation if content remains. */
  int ell_x=x+max_w-text_width(scale,"...",3);
  if(ell_x<x)ell_x=x;
  text(ell_x,y-line_dy,scale,"...",color);
 }
 return y;
}
static double seconds(void){struct timeval tv;gettimeofday(&tv,NULL);return tv.tv_sec+tv.tv_usec/1000000.;}
static double started,last_draw,opened;
static double ema_rate,rate_sample_at,last_progress_at;
static uint64_t initial_bytes,rate_sample_bytes;
static void ui_reset_rate_estimate(void)
{
	ema_rate = 0;
	rate_sample_at = 0;
	rate_sample_bytes = done_bytes;
	last_progress_at = 0;
	started = 0;
}
static int splash_hidden;
static void render(void){
 if(video<0)return;
 if(boot_mode){
  /* Boot status is drawn on the app's last slide, which installer_ui_boot_status
   * copied into both buffers. Only this bottom panel is redrawn each frame, so
   * no artwork is read or allocated during Linux preparation. */
  rectangle(0,BOOT_PANEL_Y,WIDTH,HEIGHT-BOOT_PANEL_Y,0xff080f1d);
  rectangle(0,BOOT_PANEL_Y,WIDTH,1,0xff3a5274);
  draw_wrapped(PANEL_X,BOOT_PANEL_Y+14,3,0xffffffff,status,PANEL_W,BOOT_PANEL_Y+14,52,1);
  draw_wrapped(PANEL_X,BOOT_DETAIL_Y,2,0xffe8f4ff,boot_detail,PANEL_W,BOOT_DETAIL_Y+30,30,2);
  if(boot_extra[0])draw_wrapped(PANEL_X,BOOT_LOG_Y,2,0xffa6c8e8,boot_extra,PANEL_W,BOOT_LOG_MAX_Y,BOOT_LOG_DY,BOOT_LOG_LINES);
  rectangle(PANEL_X,BOOT_BAR_Y,PANEL_W,7,0xff253951);
  if(!failed){int pos=(int)((seconds()-opened)*45)%1032;rectangle(PANEL_X+pos,BOOT_BAR_Y,120,7,0xff75bdff);}
  draw_wrapped(PANEL_X,BOOT_BAR_Y+20,2,0xffffcc88,
   "Black screen + white LED after this = Linux never started.",PANEL_W,BOOT_FOOT_Y,30,1);
  goto flip;
 }
 int slide=(int)((seconds()-opened)/12)%INSTALLER_SLIDE_COUNT;if(slide<0)slide=0;
 if(!boot_mode){
  if(atv_read_slide(slide_fds[slide],buffers[buffer_index],FRAME_BYTES)){
   rectangle(0,0,WIDTH,HEIGHT,0xff071327);
   text(PANEL_X,180,3,"Android TV for PS4 Pro",0xfff4f8fa);
  }
  for(int i=0;i<INSTALLER_SLIDE_COUNT;i++)rectangle(PANEL_X+i*30,480,18,4,i==slide?0xffe2f2ff:0xff4d6c91);
 }
 /* Keep the preview already in VideoOut memory during preparation. No image
  * allocations, file reads or mapped artwork remain in the boot phase. */
 rectangle(0,538,WIDTH,182,0xff080f1d);
 rectangle(0,538,WIDTH,1,0xff3a5274);
 int y=550;
 y=draw_wrapped(PANEL_X,y,2,0xfff4f8fa,status,PANEL_W-140,606,28,2);
 int percent=total_bytes?(int)(done_bytes*100/total_bytes):0;if(percent>100)percent=100;
 char detail[180];
 if(total_bytes){snprintf(detail,sizeof(detail),"%d%%",percent);text(1100,552,3,detail,0xfff4f8fa);}
 rectangle(PANEL_X,620,PANEL_W,7,0xff253951);
 if(failed){
  /* A stopped start shows no activity, and its instruction gets the full width. */
  draw_wrapped(PANEL_X,648,2,0xffd8e6f5,boot_detail,PANEL_W,BOOT_FOOT_Y,28,2);
  goto flip;
 }
 if(total_bytes)rectangle(PANEL_X,620,PANEL_W*percent/100,7,0xff75bdff);
 else {int pos=(int)((seconds()-opened)*45)%1032;rectangle(PANEL_X+pos,620,120,7,0xff75bdff);}
 if(total_bytes)snprintf(detail,sizeof(detail),"%.2f / %.2f GiB processed",(double)done_bytes/1073741824.,(double)total_bytes/1073741824.);
 else snprintf(detail,sizeof(detail),"%s",boot_mode?boot_detail:"Keep your PS4 switched on during setup.");
 /* Bottom row: left status, optional ETA, right-aligned build id — no overlap. */
 {
  char left[180],mid[64],right[64];
  snprintf(left,sizeof(left),"%s",detail);
  mid[0]=0;
  snprintf(right,sizeof(right),"%d GiB | %s",EDITION_GIB,ATV_BUILD_ID);
  double now=seconds();
  if(started&&total_bytes&&done_bytes<total_bytes&&ema_rate>0&&
     now-last_progress_at<ATV_UI_RATE_STALE_SEC){
   double rem=(double)(total_bytes-done_bytes)/ema_rate;
   const char *eta;
   char eta_buf[32];
   if(rem<75.)eta="< 1 min left";
   else if(rem<7200.){snprintf(eta_buf,sizeof(eta_buf),"~%.0f min left",rem/60.);eta=eta_buf;}
   else eta="> 2 hr left";
   snprintf(mid,sizeof(mid),"%.1f MiB/s | %s",ema_rate/1048576.,eta);
  }
  int rw=text_width(2,right,strlen(right));
  int rx=PANEL_X+PANEL_W-rw;
  if(rx<PANEL_X)rx=PANEL_X;
  int left_max=rx-PANEL_X-16;
  if(mid[0]){
   int mw=text_width(2,mid,strlen(mid));
   int mx=(WIDTH-mw)/2;
   if(mx+mw+8>rx)mx=rx-mw-8;
   if(mx<PANEL_X)mx=PANEL_X;
   if(left_max>mx-PANEL_X-16)left_max=mx-PANEL_X-16;
   if(left_max<80){
    /* Prefer left+right; drop ETA when the strip is too crowded. */
    mid[0]=0;
    left_max=rx-PANEL_X-16;
   }else text(mx,648,2,mid,0xffa6bed9);
  }
  if(left_max<40)left_max=40;
  {
   size_t n=fit_words(2,left,left_max,sizeof(left)-1);
   char clipped[180];
   memcpy(clipped,left,n);clipped[n]=0;
   text(PANEL_X,648,2,clipped,0xffa6bed9);
  }
  text(rx,648,2,right,0xffa6bed9);
 }
 flip:;
 int id=++frame_id;
 int rc=sceVideoOutSubmitFlip(video,buffer_index,ORBIS_VIDEO_OUT_FLIP_VSYNC,id);
 if(rc<0){log_result("submit flip",rc);return;}
 for(int i=0;i<200;i++){OrbisVideoOutFlipStatus flip;
  if(sceVideoOutGetFlipStatus(video,&flip)<0||flip.flipArg==id)break;
  sceKernelUsleep(5000);
 }
 if(!splash_hidden){int rc=sceSystemServiceHideSplashScreen();log_result("hide splash",rc);if(rc>=0)splash_hidden=1;}
 buffer_index^=1;
}
int installer_ui_init(void){
 if(video>=0)return 0;
 buffer_index=frame_id=boot_mode=splash_hidden=failed=0;
 done_bytes=total_bytes=initial_bytes=0;started=last_draw=0;displayed_percent=-1;
 ui_reset_rate_estimate();
 opened=seconds();
 video=sceVideoOutOpen(ORBIS_VIDEO_USER_MAIN,ORBIS_VIDEO_OUT_BUS_MAIN,0,NULL);
 log_result("open VideoOut",video);if(video<0)return -1;
 if(sceKernelAllocateDirectMemory(0,sceKernelGetDirectMemorySize(),MEMORY_BYTES,0x200000,3,&memory_offset)<0)goto failed;
 if(sceKernelMapDirectMemory(&memory,MEMORY_BYTES,0x33,0,memory_offset,0x200000)<0){sceKernelReleaseDirectMemory(memory_offset,MEMORY_BYTES);goto failed;}
 buffers[0]=memory;buffers[1]=(uint32_t*)((char*)memory+FRAME_BYTES);
 /* Open while the app still has its normal sandbox. Installer elevation
  * changes filesystem visibility; descriptors remain usable during copying. */
 for(int i=0;i<INSTALLER_SLIDE_COUNT;i++){
  char path[512];snprintf(path,sizeof(path),ATV_ARTWORK_ROOT "/slide-%d.rgba",i);
  slide_fds[i]=open(path,O_RDONLY);
 }
 OrbisVideoOutBufferAttribute attr;
 sceVideoOutSetBufferAttribute(&attr,0x80000000,1,0,WIDTH,HEIGHT,WIDTH);
 int rc=sceVideoOutRegisterBuffers(video,0,(void**)buffers,2,&attr);log_result("register buffers",rc);if(rc<0){installer_ui_close();return -1;}
 render();return 0;
failed:sceVideoOutClose(video);video=-1;return -1;
}
void installer_ui_status(const char *message)
{
	snprintf(status,sizeof(status),"%s",message);
	ui_reset_rate_estimate();
	render();
}
void installer_ui_progress(uint64_t written,uint64_t total)
{
	double now=seconds();
	last_progress_at=now;
	if(!started){
		started=now;
		initial_bytes=written;
		rate_sample_at=now;
		rate_sample_bytes=written;
	}
	if(total_bytes&&written>done_bytes&&written-done_bytes>total/50u){
		/* Whole-file verify callbacks jump progress in one frame. */
		ema_rate=0;
		rate_sample_at=now;
		rate_sample_bytes=written;
	}
	if(rate_sample_at>0&&written>rate_sample_bytes){
		double dt=now-rate_sample_at;
		uint64_t dbytes=written-rate_sample_bytes;
		if(dt>=0.5&&dt<=8.&&dbytes>=ATV_UI_MIN_RATE_BYTES){
			double inst=(double)dbytes/dt;
			if(inst>0&&inst<=ATV_UI_MAX_RATE_BYTES_SEC){
				if(ema_rate<=0)ema_rate=inst;
				else ema_rate=ATV_UI_RATE_BLEND*ema_rate+(1.-ATV_UI_RATE_BLEND)*inst;
			}
			rate_sample_at=now;
			rate_sample_bytes=written;
		}
	}
	done_bytes=written;
	total_bytes=total;
	int percent=total?(int)(written*100/total):0;
	if(percent!=displayed_percent||now-last_draw>=1){
		displayed_percent=percent;
		last_draw=now;
		render();
	}
}
void installer_ui_boot_status(const char *message,const char *detail){
 if(!boot_mode){
  /* buffer_index names the next draw target; preserve the displayed preview
   * in both buffers before closing every artwork descriptor. */
  if(memory)memcpy(buffers[buffer_index],buffers[buffer_index^1],FRAME_BYTES);
  for(int i=0;i<INSTALLER_SLIDE_COUNT;i++)if(slide_fds[i]>=0){close(slide_fds[i]);slide_fds[i]=-1;}
 }
 boot_mode=1;total_bytes=done_bytes=0;
 snprintf(status,sizeof(status),"%s",message);
 snprintf(boot_detail,sizeof(boot_detail),"%s",detail);
 render();
}
void installer_ui_boot_extras(const char *extras){
 if(!extras)extras="";
 snprintf(boot_extra,sizeof(boot_extra),"%s",extras);
 if(boot_mode)render();
}
void installer_ui_boot_refresh(void){if(video>=0)render();}
void installer_ui_boot_error(const char *message,const char *detail){
 failed=1;installer_ui_boot_status(message,detail);
}
void installer_ui_failed(const char *detail){
 failed=1;snprintf(boot_detail,sizeof(boot_detail),"%s",detail);render();
}
int installer_ui_close(void){
 if(video>=0){int rc=sceVideoOutClose(video);if(rc<0){log_result("close VideoOut",rc);return rc;}video=-1;}
 for(int i=0;i<INSTALLER_SLIDE_COUNT;i++)if(slide_fds[i]>=0){close(slide_fds[i]);slide_fds[i]=-1;}
 if(memory){
  int rc=sceKernelMunmap(memory,MEMORY_BYTES);if(rc<0){log_result("unmap display",rc);return rc;}
  memory=NULL;
  rc=sceKernelReleaseDirectMemory(memory_offset,MEMORY_BYTES);if(rc<0){log_result("release display",rc);return rc;}
 }
 return 0;
}
