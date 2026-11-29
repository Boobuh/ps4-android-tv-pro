/* Warm-reboot the console when the launcher outlives kexec (frozen HDMI). */
#include <sys/reboot.h>
#include <unistd.h>
#include <errno.h>

extern int ps4_as_root(void (*fn)(void *), void *arg);

static void orbis_reboot_body(void *unused)
{
	(void)unused;
	(void)reboot(RB_AUTOBOOT);
}

int atv_orbis_request_reboot(void)
{
	int rc = ps4_as_root(orbis_reboot_body, NULL);

	if (rc)
		return rc;
	errno = ENOSYS;
	return -1;
}