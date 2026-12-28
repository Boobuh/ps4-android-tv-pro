/* ds-pad.h: DualSense full input report (Bluetooth 0x31) to the events Android
 * already gets from the pad, plus the PS5-style mic mute light. Shared by
 * atv-pad-audio and its unit test (tests/unit/test_pad_mute.py); no libc.
 *
 * Why: over Bluetooth the pad starts in its basic report 0x01, the only one
 * Android's kernel (5.4, hid-generic, no hid-playstation) turns into input. That
 * report has no mic mute bit. The pad switches to its full report 0x31 once it
 * gets an output report 0x31, and from then on hid-generic reports nothing (the
 * descriptor calls 0x31 vendor data), so whoever switches it must hand the
 * buttons and sticks back to Android: written into the pad's own event node,
 * same codes as hid-generic produced (one device, same key layout, same player
 * number), as Linux's hid-playstation does in the kernel.
 *
 * Full report, byte i of the hidraw read (in[0] = 0x31, in[1] = sequence << 4 |
 * type, type 1 = pad state, 2 = mic audio):
 *   in[2..5] left x, left y, right x, right y; in[6] L2; in[7] R2;
 *   in[9]  low nibble hat (0 = up, clockwise, 8 = none), bits 4..7 square,
 *          cross, circle, triangle; in[10] L1 R1 L2 R2 create options L3 R3;
 *   in[11] bit 0 PS, bit 1 touchpad, bit 2 mic mute.
 * The 14 buttons are the basic report's, in its order (hid-generic gave them
 * BTN_GAMEPAD 0x130 + i); its axes were X, Y, Z, RZ (sticks) and RX, RY
 * (triggers); the hat was HAT0X/HAT0Y. */
#ifndef DS_PAD_H
#define DS_PAD_H

#define DS_EV_SYN 0
#define DS_EV_KEY 1
#define DS_EV_ABS 3
#define DS_BTN_FIRST 0x130  /* BTN_GAMEPAD */
#define DS_BUTTONS 14
#define DS_HAT_X 0x10       /* ABS_HAT0X */
#define DS_HAT_Y 0x11
#define DS_STATE_LEN 12     /* in[0..11] must be there */
#define DS_MAX_EVENTS (DS_BUTTONS + 6 + 2 + 1)

struct ds_ev {
	unsigned short type, code;
	int value;
};

struct ds_in {
	int valid;               /* 0 until the first full report */
	unsigned char axis[6];   /* by ABS code 0..5 */
	int hat_x, hat_y;
	unsigned keys;           /* bit i = BTN_GAMEPAD + i */
	int mute;                /* mute button held */
};

/* in[] byte for each ABS code 0..5: X, Y, Z (right x), RX (L2), RY (R2), RZ (right y) */
static const unsigned char ds_axis_byte[6] = {2, 3, 4, 6, 7, 5};
static const signed char ds_hat[9][2] = {
	{0, -1}, {1, -1}, {1, 0}, {1, 1}, {0, 1}, {-1, 1}, {-1, 0}, {-1, -1}, {0, 0},
};

/* One pad-state report: fills ev[] with what changed since *last (everything on
 * the first report), ending in SYN; returns the count, 0 for anything that is
 * not a full state report. *mute_pressed = 1 when the mute button went down. */
static int ds_translate(const unsigned char *in, long n, struct ds_in *last, struct ds_ev *ev, int *mute_pressed)
{
	*mute_pressed = 0;
	if (n < DS_STATE_LEN || in[0] != 0x31 || (in[1] & 0x0F) != 1)
		return 0;
	struct ds_in now;
	now.valid = 1;
	for (int a = 0; a < 6; a++)
		now.axis[a] = in[ds_axis_byte[a]];
	int h = in[9] & 0x0F;
	h = h > 8 ? 8 : h;
	now.hat_x = ds_hat[h][0];
	now.hat_y = ds_hat[h][1];
	now.keys = ((unsigned)in[9] >> 4) | ((unsigned)in[10] << 4) | (((unsigned)in[11] & 0x03) << 12);
	now.mute = (in[11] & 0x04) != 0;
	int k = 0, all = !last->valid;
	for (int b = 0; b < DS_BUTTONS; b++)
		if (all || ((now.keys ^ last->keys) >> b & 1))
			ev[k++] = (struct ds_ev){DS_EV_KEY, (unsigned short)(DS_BTN_FIRST + b), (int)(now.keys >> b & 1)};
	for (int a = 0; a < 6; a++)
		if (all || now.axis[a] != last->axis[a])
			ev[k++] = (struct ds_ev){DS_EV_ABS, (unsigned short)a, now.axis[a]};
	if (all || now.hat_x != last->hat_x)
		ev[k++] = (struct ds_ev){DS_EV_ABS, DS_HAT_X, now.hat_x};
	if (all || now.hat_y != last->hat_y)
		ev[k++] = (struct ds_ev){DS_EV_ABS, DS_HAT_Y, now.hat_y};
	if (k)
		ev[k++] = (struct ds_ev){DS_EV_SYN, 0, 0};
	*mute_pressed = last->valid && now.mute && !last->mute;
	*last = now;
	return k;
}

/* The mute bytes of the 63-byte common output state (hid-playstation's
 * dualsense_output_report_common): byte 1 bit 0 lets byte 8 set the mute light,
 * bit 1 lets byte 9 set power save, whose bit 4 switches the pad's mic off. */
static void ds_mute_state(unsigned char *state, int muted, int mic_on)
{
	state[1] |= 0x03;
	state[8] = muted ? 1 : 0;
	state[9] = (unsigned char)((state[9] & ~0x10) | (muted || !mic_on ? 0x10 : 0));
}

/* Output 0x31 (78 B, CRC added by the caller over bytes 0..73) that changes only
 * the mute light and the mic power; sending it also switches the pad to its full
 * input report. */
static void ds_mute_report(unsigned char *r, unsigned seq, int muted)
{
	for (int i = 0; i < 78; i++)
		r[i] = 0;
	r[0] = 0x31;
	r[1] = (unsigned char)((seq & 0x0F) << 4);
	r[2] = 0x10;
	ds_mute_state(r + 3, muted, !muted);
}

#endif
