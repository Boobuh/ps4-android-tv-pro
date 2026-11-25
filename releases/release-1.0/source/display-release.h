#ifndef ATV_DISPLAY_RELEASE_H
#define ATV_DISPLAY_RELEASE_H
#include "launch-protocol.h"
/* Wait for the launcher's explicit release. Elapsed time returns -113 so the
 * runner can still force kexec ARM if the app hung after stage 7. */
#ifndef ATV_DISPLAY_RELEASE_TIMEOUT_US
#define ATV_DISPLAY_RELEASE_TIMEOUT_US 180000000ULL
#endif
#define ATV_RC_DISPLAY_WAIT_TIMEOUT (-113)
static int atv_wait_display_release(unsigned long long nonce,
 int (*read_control)(struct atv_launch_control *),
 unsigned long long (*clock_us)(void),int (*sleep_us)(unsigned)){
 unsigned long long start=clock_us();
 while(clock_us()-start<ATV_DISPLAY_RELEASE_TIMEOUT_US){
  struct atv_launch_control c;
  if(read_control(&c)||!atv_control_valid(&c,nonce))return -111;
  if(c.cancelled)return -112;
  if(c.released==1)return 0;
  sleep_us(10000);
 }
 return ATV_RC_DISPLAY_WAIT_TIMEOUT;
}
#endif