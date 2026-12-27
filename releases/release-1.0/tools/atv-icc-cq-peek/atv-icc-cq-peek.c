// SPDX-License-Identifier: GPL-2.0
/*
 * atv-icc-cq-peek — READ-ONLY peek at MN864729 HDMI-bridge registers through
 * the ICC command queue (/dev/icc, ICC major 0x10), the same 16-bit page:offset
 * path amdgpu ps4_bridge.c uses. Frame format = linux-pro
 * scripts/linux-postinstall/ps4-cec-cq-ro-probe.py (proven 2026-12-18).
 *
 * CMD_READ only: no WRITE / MASK / WAIT. One ICC command per register.
 * NEVER-AGAIN (linux-pro 2026-12-22): ~120 registers every 2 s hung the PS4.
 * This tool caps a run at 32 registers and repeats at most 120 times, >= 500 ms apart.
 *
 *   atv-icc-cq-peek ADDR...                one snapshot (hex addresses, e.g. 8062 10f7)
 *   atv-icc-cq-peek -n 30 -i 1000 ADDR...  30 snapshots, 1000 ms apart, changes only
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <time.h>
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
#define ICC_DEV "/dev/icc"
#define MAXREG 32

/* Guardrail: mark this boot session as experimented-on (tmpfs, cleared each boot);
 * scripts/ps4-android-reboot.sh then refuses a soft reboot. */
static void mark_dirty(const char *why)
{
	FILE *f = fopen("/dev/atv-dirty", "a");

	if (f) {
		fprintf(f, "%s; ", why);
		fclose(f);
	}
}

static int read_one(int fd, uint16_t addr, int *val)
{
	uint8_t req[12] = { 4, 12, 0, 1, /* code, len LE, count */
			    1, 8, 1, 1,  /* READ major=1 len=8 minor=1 count=1 */
			    1, (uint8_t)(addr >> 8), (uint8_t)addr, 0 };
	uint8_t reply[0x800];
	struct icc_cmd c;
	int rc;

	memset(&c, 0, sizeof(c));
	memset(reply, 0, sizeof(reply));
	c.major = 0x10;
	c.minor = 0;
	c.data = req;
	c.length = sizeof(req);
	c.reply = reply;
	c.reply_length = sizeof(reply);
	rc = ioctl(fd, ICC_IOCTL_CMD, &c);
	if (rc <= 8 || reply[0] || reply[1])
		return -1;
	*val = reply[8];
	return 0;
}

static void stamp(char *b, size_t n)
{
	struct timespec ts;
	struct tm tm;

	clock_gettime(CLOCK_REALTIME, &ts);
	localtime_r(&ts.tv_sec, &tm);
	snprintf(b, n, "%02d:%02d:%02d.%03ld", tm.tm_hour, tm.tm_min, tm.tm_sec, ts.tv_nsec / 1000000);
}

int main(int argc, char **argv)
{
	uint16_t addr[MAXREG];
	int last[MAXREG], n = 0, reps = 1, gap = 1000, i, r, fd, opt;

	while ((opt = getopt(argc, argv, "n:i:")) != -1) {
		if (opt == 'n')
			reps = atoi(optarg);
		else if (opt == 'i')
			gap = atoi(optarg);
	}
	if (reps < 1 || reps > 120 || gap < 500) {
		fprintf(stderr, "limits: -n 1..120, -i >= 500 ms\n");
		return 2;
	}
	for (i = optind; i < argc && n < MAXREG; i++)
		addr[n++] = (uint16_t)strtoul(argv[i], NULL, 16);
	if (!n) {
		fprintf(stderr, "usage: %s [-n reps] [-i ms] ADDR...\n", argv[0]);
		return 2;
	}
	if (access(ICC_DEV, F_OK) && mknod(ICC_DEV, S_IFCHR | 0600, makedev(73, 0))) {
		perror("mknod " ICC_DEV);
		return 1;
	}
	mark_dirty("ICC bridge registers were read (atv-icc-cq-peek)");
	fd = open(ICC_DEV, O_RDWR);
	if (fd < 0) {
		perror("open " ICC_DEV);
		return 1;
	}
	for (i = 0; i < n; i++)
		last[i] = -2;
	for (r = 0; r < reps; r++) {
		char ts[40];
		char line[MAXREG * 14 + 32];
		size_t off = 0;
		int changed = 0;

		stamp(ts, sizeof(ts));
		off += snprintf(line + off, sizeof(line) - off, "%s", ts);
		for (i = 0; i < n; i++) {
			int v = -1;

			if (read_one(fd, addr[i], &v))
				v = -1;
			if (v != last[i])
				changed = 1;
			last[i] = v;
			off += snprintf(line + off, sizeof(line) - off,
					v < 0 ? " %04x=ERR" : " %04x=%02x", addr[i], v);
			usleep(5000);
		}
		if (r == 0 || changed)
			puts(line);
		fflush(stdout);
		if (r + 1 < reps)
			usleep((useconds_t)gap * 1000);
	}
	close(fd);
	return 0;
}
