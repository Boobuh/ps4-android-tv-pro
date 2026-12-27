// SPDX-License-Identifier: GPL-2.0
/*
 * atv-wlanbt-power — power the Marvell 88W8897 Wi-Fi/Bluetooth chip off/on
 * through the EMC (ICC major 5, minor 0; /dev/icc), the same command the
 * kernel's ps4-bpcie-icc.c resetBtWlan() sends at boot (ON = 3) and the
 * stock loader's kern.wlanbt(2) sends before the jump (OFF = 2). Without the
 * OFF, Linux inherits Orbis's running firmware and btmrvl fails with
 * "module_cfg_cmd(f1) failed". Minor 1 reads the status.
 *
 *   atv-wlanbt-power status | off | on | cycle      (cycle = off, 1 s, on)
 *
 * Marks the boot session dirty (/dev/atv-dirty): the next boot test needs a
 * full power-off (scripts/ps4-android-reboot.sh refuses a soft reboot).
 */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

struct icc_cmd {
	uint8_t major;
	uint16_t minor;
	void *data;
	uint16_t length;
	void *reply;
	uint16_t reply_length;
};
#define ICC_IOCTL_CMD _IOWR('I', 1, struct icc_cmd)

static void mark_dirty(const char *why)
{
	FILE *f = fopen("/dev/atv-dirty", "a");

	if (f) {
		fprintf(f, "%s; ", why);
		fclose(f);
	}
}

static int icc(int fd, uint16_t minor, const uint8_t *arg, const char *what)
{
	uint8_t data[4] = { 0 }, reply[20] = { 0 };
	struct icc_cmd c = { 5, minor, data, (uint16_t)(arg ? 1 : 0), reply, sizeof(reply) };
	int rc;

	if (arg)
		data[0] = *arg;
	rc = ioctl(fd, ICC_IOCTL_CMD, &c);
	printf("%s: ret=%d reply %02x %02x %02x %02x\n", what, rc, reply[0], reply[1], reply[2], reply[3]);
	return rc;
}

int main(int argc, char **argv)
{
	static const uint8_t off = 2, on = 3;
	const char *op = argc == 2 ? argv[1] : "";
	int fd, rc = 0;

	if (strcmp(op, "status") && strcmp(op, "off") && strcmp(op, "on") && strcmp(op, "cycle")) {
		fprintf(stderr, "usage: %s status|off|on|cycle\n", argv[0]);
		return 2;
	}
	fd = open("/dev/icc", O_RDWR);
	if (fd < 0) {
		perror("/dev/icc");
		return 1;
	}
	if (!strcmp(op, "status")) {
		rc = icc(fd, 1, NULL, "BT/WLAN status");
	} else {
		mark_dirty("atv-wlanbt-power");
		if (!strcmp(op, "off") || !strcmp(op, "cycle"))
			rc = icc(fd, 0, &off, "Turn OFF BT/WLAN");
		if (!strcmp(op, "cycle"))
			sleep(1);
		if (rc >= 0 && (!strcmp(op, "on") || !strcmp(op, "cycle")))
			rc = icc(fd, 0, &on, "Turn ON BT/WLAN");
	}
	close(fd);
	return rc < 0 ? 1 : 0;
}
