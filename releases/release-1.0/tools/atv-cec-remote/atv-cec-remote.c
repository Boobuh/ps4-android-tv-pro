// SPDX-License-Identifier: GPL-2.0
/*
 * atv-cec-remote — TV remote (HDMI-CEC) -> Android key events, receive only.
 *
 * Opens /dev/cec0 (ps4-cec.ko, tx_mode=0: transmits are soft-NACKed and never
 * touch the MN864729 TX registers), claims a Playback logical address, watches
 * every message (monitor mode) and turns <User Control Pressed/Released> into
 * key presses on a uinput device. Android maps the keys with Generic.kl.
 *
 * Every line goes through log_line(): "[YYYY-MM-DD HH:MM:SS] >>> atv-cec: ...".
 * Static binary (scripts/atv-cec-remote-build.sh); started by
 * system/etc/init/atv-cec-remote.rc from the HDD overlay.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <time.h>
#include <unistd.h>
#include <linux/cec.h>
#include <linux/uinput.h>

#define CEC_DEV "/dev/cec0"
#define CEC_SYS "/sys/class/cec/cec0/dev"
#define RELEASE_MS 550 /* no repeat/release within this -> release the key */

static void log_line(const char *fmt, ...)
{
	char ts[32];
	time_t t = time(NULL);
	struct tm tm;
	va_list ap;

	localtime_r(&t, &tm);
	strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tm);
	printf("[%s] >>> atv-cec: ", ts);
	va_start(ap, fmt);
	vprintf(fmt, ap);
	va_end(ap);
	putchar('\n');
	fflush(stdout);
}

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

/* CEC UI command -> Linux key code (0 = ignore). */
static int ui_to_key(unsigned char ui)
{
	switch (ui) {
	case 0x00: return KEY_SELECT;      /* DPAD_CENTER */
	case 0x01: return KEY_UP;
	case 0x02: return KEY_DOWN;
	case 0x03: return KEY_LEFT;
	case 0x04: return KEY_RIGHT;
	case 0x09: return KEY_HOMEPAGE;    /* Root Menu -> HOME */
	case 0x0a: return KEY_MENU;        /* Setup Menu */
	case 0x0b: return KEY_MENU;        /* Contents Menu */
	case 0x0d: return KEY_BACK;        /* Back / Exit */
	case 0x10: return KEY_HOMEPAGE;    /* Media Top Menu */
	case 0x11: return KEY_MENU;        /* Media Context Menu */
	case 0x20: return KEY_0;
	case 0x21: return KEY_1;
	case 0x22: return KEY_2;
	case 0x23: return KEY_3;
	case 0x24: return KEY_4;
	case 0x25: return KEY_5;
	case 0x26: return KEY_6;
	case 0x27: return KEY_7;
	case 0x28: return KEY_8;
	case 0x29: return KEY_9;
	case 0x2b: return KEY_ENTER;
	case 0x30: return KEY_CHANNELUP;
	case 0x31: return KEY_CHANNELDOWN;
	case 0x35: return KEY_INFO;
	case 0x41: return KEY_VOLUMEUP;
	case 0x42: return KEY_VOLUMEDOWN;
	case 0x43: return KEY_MUTE;
	case 0x44: return KEY_PLAY;
	case 0x45: return KEY_STOPCD;
	case 0x46: return KEY_PAUSECD;
	case 0x48: return KEY_REWIND;
	case 0x49: return KEY_FASTFORWARD;
	case 0x4b: return KEY_NEXTSONG;
	case 0x4c: return KEY_PREVIOUSSONG;
	case 0x53: return KEY_EPG;
	case 0x60: return KEY_PLAY;        /* Play Function */
	case 0x61: return KEY_PLAYPAUSE;   /* Pause-Play Function */
	case 0x71: return KEY_BLUE;
	case 0x72: return KEY_RED;
	case 0x73: return KEY_GREEN;
	case 0x74: return KEY_YELLOW;
	default:   return 0;
	}
}

static int uinput_open(void)
{
	struct uinput_setup us;
	int fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
	int ui;

	if (fd < 0)
		return -1;
	ioctl(fd, UI_SET_EVBIT, EV_KEY);
	ioctl(fd, UI_SET_EVBIT, EV_SYN);
	for (ui = 0; ui < 0x80; ui++)
		if (ui_to_key((unsigned char)ui))
			ioctl(fd, UI_SET_KEYBIT, ui_to_key((unsigned char)ui));
	memset(&us, 0, sizeof(us));
	us.id.bustype = BUS_VIRTUAL;
	snprintf(us.name, sizeof(us.name), "PS4 HDMI-CEC TV Remote");
	if (ioctl(fd, UI_DEV_SETUP, &us) < 0 || ioctl(fd, UI_DEV_CREATE) < 0) {
		close(fd);
		return -1;
	}
	return fd;
}

static void emit(int fd, int code, int value)
{
	struct input_event ev[2];

	memset(ev, 0, sizeof(ev));
	ev[0].type = EV_KEY;
	ev[0].code = (unsigned short)code;
	ev[0].value = value;
	ev[1].type = EV_SYN;
	ev[1].code = SYN_REPORT;
	if (write(fd, ev, sizeof(ev)) != (ssize_t)sizeof(ev))
		log_line("uinput write failed: %s", strerror(errno));
}

static int cec_open(void)
{
	int i, fd;

	/* ps4-cec registers /dev/cec0 when loaded; Android's ueventd may not
	 * create the node, so make it from sysfs if needed. */
	for (i = 0; i < 60; i++) {
		if (access(CEC_DEV, F_OK) == 0)
			break;
		FILE *f = fopen(CEC_SYS, "r");
		unsigned int ma, mi;

		if (f && fscanf(f, "%u:%u", &ma, &mi) == 2) {
			fclose(f);
			if (mknod(CEC_DEV, S_IFCHR | 0600, makedev(ma, mi)) == 0)
				log_line("created %s (%u:%u)", CEC_DEV, ma, mi);
			break;
		}
		if (f)
			fclose(f);
		sleep(1);
	}
	fd = open(CEC_DEV, O_RDWR);
	if (fd < 0)
		log_line("cannot open %s: %s (is ps4-cec.ko loaded?)", CEC_DEV, strerror(errno));
	return fd;
}

static int cec_setup(int fd)
{
	struct cec_caps caps;
	struct cec_log_addrs la;
	__u16 pa = 0x1000;
	__u32 mode = CEC_MODE_INITIATOR | CEC_MODE_MONITOR;

	memset(&caps, 0, sizeof(caps));
	if (ioctl(fd, CEC_ADAP_G_CAPS, &caps) == 0)
		log_line("adapter %s driver %s caps 0x%x", caps.name, caps.driver, caps.capabilities);
	/* Not seen on the wire (receive only); the core needs a valid address
	 * before it enables the adapter and claims a logical address. */
	if (caps.capabilities & CEC_CAP_PHYS_ADDR) {
		if (ioctl(fd, CEC_ADAP_S_PHYS_ADDR, &pa) < 0)
			log_line("set physical address failed: %s", strerror(errno));
	}
	memset(&la, 0, sizeof(la));
	la.cec_version = CEC_OP_CEC_VERSION_1_4;
	la.num_log_addrs = 1;
	la.vendor_id = CEC_VENDOR_ID_NONE;
	snprintf(la.osd_name, sizeof(la.osd_name), "PS4");
	la.primary_device_type[0] = CEC_OP_PRIM_DEVTYPE_PLAYBACK;
	la.log_addr_type[0] = CEC_LOG_ADDR_TYPE_PLAYBACK;
	la.all_device_types[0] = CEC_OP_ALL_DEVTYPE_PLAYBACK;
	if (ioctl(fd, CEC_ADAP_S_LOG_ADDRS, &la) < 0) {
		log_line("claim logical address failed: %s", strerror(errno));
		return -1;
	}
	log_line("logical address mask 0x%x (playback)", la.log_addr_mask);
	if (ioctl(fd, CEC_S_MODE, &mode) < 0) {
		mode = CEC_MODE_INITIATOR | CEC_MODE_FOLLOWER;
		if (ioctl(fd, CEC_S_MODE, &mode) < 0) {
			log_line("set mode failed: %s", strerror(errno));
			return -1;
		}
		log_line("monitor mode refused; following directed/broadcast messages only");
	}
	return 0;
}

int main(void)
{
	int cec, uin, held = 0;
	unsigned long nmsg = 0;

	setvbuf(stdout, NULL, _IOLBF, 0);
	log_line("starting (receive only; transmit is never attempted)");
	mark_dirty("CEC adapter was used (atv-cec-remote)");
	cec = cec_open();
	if (cec < 0)
		return 0; /* oneshot: nothing to do without the adapter */
	if (cec_setup(cec) < 0)
		return 0;
	uin = uinput_open();
	if (uin < 0) {
		log_line("cannot create uinput device: %s", strerror(errno));
		return 0;
	}
	log_line("ready: press arrows/OK/Back on the TV remote with the TV input on the PS4");
	for (;;) {
		struct cec_msg m;
		char hex[3 * CEC_MAX_MSG_SIZE + 1];
		unsigned int i;

		memset(&m, 0, sizeof(m));
		m.timeout = held ? RELEASE_MS : 0;
		if (ioctl(cec, CEC_RECEIVE, &m) < 0) {
			if (errno == ETIMEDOUT && held) {
				emit(uin, held, 0);
				held = 0;
				continue;
			}
			if (errno == EINTR || errno == ETIMEDOUT)
				continue;
			log_line("receive failed: %s; stopping", strerror(errno));
			break;
		}
		for (i = 0; i < m.len && i < CEC_MAX_MSG_SIZE; i++)
			snprintf(hex + 3 * i, 4, "%02x ", m.msg[i]);
		hex[3 * (m.len ? m.len : 0)] = '\0';
		if (++nmsg <= 200 || nmsg % 100 == 0)
			log_line("rx #%lu len %u: %s", nmsg, m.len, hex);
		if (m.len >= 3 && m.msg[1] == CEC_MSG_USER_CONTROL_PRESSED) {
			int key = ui_to_key(m.msg[2]);

			if (key && key != held) {
				if (held)
					emit(uin, held, 0);
				emit(uin, key, 1);
				held = key;
			} else if (!key) {
				log_line("unmapped remote button 0x%02x", m.msg[2]);
			}
		} else if (m.len >= 2 && m.msg[1] == CEC_MSG_USER_CONTROL_RELEASED && held) {
			emit(uin, held, 0);
			held = 0;
		}
	}
	if (held)
		emit(uin, held, 0);
	ioctl(uin, UI_DEV_DESTROY);
	return 0;
}
