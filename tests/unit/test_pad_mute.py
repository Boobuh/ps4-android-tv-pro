"""T24: DualSense mic mute button and light, PS5 style (atv-pad-audio pad, ds-pad.h).
Proven live 2026-12-28: a press lit the light and the mic went silent, the next press
turned both back; D-pad presses reached Android through the pad's own event node.
The C test drives the real ds-pad.h with full input reports (Bluetooth 0x31) as the
pad sent them on the console."""
import pathlib
import shutil
import subprocess
import tempfile

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[2]
TOOL = ROOT / "releases" / "release-1.0" / "tools" / "atv-pad-audio"
HDR = TOOL / "ds-pad.h"
SRC = TOOL / "atv-pad-audio.c"

HARNESS = r'''
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "ds-pad.h"

/* A state report as the pad sent it at rest (hidraw capture 2026-12-28 03:41). */
static unsigned char rest[78] = {0x31, 0x51, 0x7f, 0x85, 0x86, 0x81, 0x00, 0x00, 0x01, 0x08, 0x00, 0x00};

static struct ds_ev ev[DS_MAX_EVENTS];
static int find(int k, int type, int code, int *value)
{
	for (int i = 0; i < k; i++)
		if (ev[i].type == type && ev[i].code == code) {
			*value = ev[i].value;
			return 1;
		}
	return 0;
}

static int one(struct ds_in *last, const unsigned char *r, int *pressed)
{
	return ds_translate(r, 78, last, ev, pressed);
}

int main(void)
{
	struct ds_in last = {0};
	int pressed, v, k;
	unsigned char r[78];

	/* first report: the whole state, so Android starts from the truth */
	k = one(&last, rest, &pressed);
	assert(k == DS_MAX_EVENTS && !pressed);
	assert(ev[k - 1].type == DS_EV_SYN);
	for (int b = 0; b < DS_BUTTONS; b++)
		assert(find(k, DS_EV_KEY, DS_BTN_FIRST + b, &v) && v == 0);
	assert(find(k, DS_EV_ABS, 0, &v) && v == 0x7f);   /* X: left x */
	assert(find(k, DS_EV_ABS, 1, &v) && v == 0x85);   /* Y: left y */
	assert(find(k, DS_EV_ABS, 2, &v) && v == 0x86);   /* Z: right x */
	assert(find(k, DS_EV_ABS, 5, &v) && v == 0x81);   /* RZ: right y */
	assert(find(k, DS_EV_ABS, DS_HAT_X, &v) && v == 0);
	/* nothing changed: nothing written */
	assert(one(&last, rest, &pressed) == 0 && !pressed);

	/* triggers: L2 -> RX, R2 -> RY (hid-generic's codes; the key layout maps them) */
	memcpy(r, rest, 78);
	r[6] = 200; r[7] = 17;
	k = one(&last, r, &pressed);
	assert(k == 3 && find(k, DS_EV_ABS, 3, &v) && v == 200 && find(k, DS_EV_ABS, 4, &v) && v == 17);
	assert(one(&last, rest, &pressed) == 3);  /* released */

	/* each of the 14 buttons is BTN_GAMEPAD + its index in the basic report */
	struct { int byte, bit, index; } btn[] = {
		{9, 4, 0}, {9, 5, 1}, {9, 6, 2}, {9, 7, 3},          /* square cross circle triangle */
		{10, 0, 4}, {10, 1, 5}, {10, 2, 6}, {10, 3, 7},      /* L1 R1 L2 R2 */
		{10, 4, 8}, {10, 5, 9}, {10, 6, 10}, {10, 7, 11},    /* create options L3 R3 */
		{11, 0, 12}, {11, 1, 13},                            /* PS touchpad */
	};
	for (unsigned i = 0; i < sizeof btn / sizeof btn[0]; i++) {
		memcpy(r, rest, 78);
		r[btn[i].byte] |= (unsigned char)(1 << btn[i].bit);
		k = one(&last, r, &pressed);
		assert(k == 2 && find(k, DS_EV_KEY, DS_BTN_FIRST + btn[i].index, &v) && v == 1 && !pressed);
		k = one(&last, rest, &pressed);
		assert(k >= 2 && find(k, DS_EV_KEY, DS_BTN_FIRST + btn[i].index, &v) && v == 0);
	}

	/* hat: 0 = up, clockwise; 8 and anything above = centred */
	int hx[] = {0, 1, 1, 1, 0, -1, -1, -1, 0}, hy[] = {-1, -1, 0, 1, 1, 1, 0, -1, 0};
	for (int h = 0; h <= 15; h++) {
		struct ds_in s = {0};
		memcpy(r, rest, 78);
		r[9] = (unsigned char)h;
		k = one(&s, r, &pressed);
		int e = h > 8 ? 8 : h;
		assert(find(k, DS_EV_ABS, DS_HAT_X, &v) && v == hx[e]);
		assert(find(k, DS_EV_ABS, DS_HAT_Y, &v) && v == hy[e]);
	}

	/* mute: toggles on the press only, never on hold or release, and is no key for Android */
	memcpy(r, rest, 78);
	r[11] |= 0x04;
	k = one(&last, r, &pressed);
	assert(k == 0 && pressed == 1);
	assert(one(&last, r, &pressed) == 0 && pressed == 0);          /* held */
	assert(one(&last, rest, &pressed) == 0 && pressed == 0);       /* released */
	r[11] |= 0x01;                                                 /* mute with PS */
	k = one(&last, r, &pressed);
	assert(pressed == 1 && k == 2 && find(k, DS_EV_KEY, DS_BTN_FIRST + 12, &v) && v == 1);
	/* held at the very first report (daemon started mid-press): no toggle */
	struct ds_in fresh = {0};
	assert(one(&fresh, r, &pressed) > 0 && pressed == 0);

	/* not a pad-state report: mic audio (type 2), the basic report, short reads */
	unsigned char mic[78] = {0x31, 0x42, 0xbf, 0xd4};
	unsigned char basic[10] = {0x01, 0x7f, 0x85, 0x86, 0x81, 0x08, 0x00, 0x38, 0x00, 0x00};
	struct ds_in s2 = last;
	assert(ds_translate(mic, 78, &s2, ev, &pressed) == 0 && !pressed);
	assert(ds_translate(basic, 10, &s2, ev, &pressed) == 0 && !pressed);
	assert(ds_translate(rest, 11, &s2, ev, &pressed) == 0 && !pressed);
	assert(memcmp(&s2, &last, sizeof s2) == 0);

	/* the light report: only the mute light and mic power, nothing else touched */
	unsigned char out[78];
	ds_mute_report(out, 0x1B, 1);
	assert(out[0] == 0x31 && out[1] == 0xB0 && out[2] == 0x10);
	assert(out[3] == 0x00 && out[4] == 0x03 && out[11] == 1 && out[12] == 0x10);
	for (int i = 0; i < 78; i++)
		if (i != 0 && i != 1 && i != 2 && i != 4 && i != 11 && i != 12)
			assert(out[i] == 0);
	ds_mute_report(out, 2, 0);
	assert(out[1] == 0x20 && out[4] == 0x03 && out[11] == 0 && out[12] == 0x00);

	/* the speaker stream's state (sniffed snapshot: byte 1 0xE3, byte 9 0x10) */
	unsigned char st[63] = {0};
	st[1] = 0xE3; st[9] = 0x10 | 0x01;
	ds_mute_state(st, 0, 1);
	assert(st[1] == 0xE3 && st[8] == 0 && st[9] == 0x01);           /* mic on, other bits kept */
	ds_mute_state(st, 1, 1);
	assert(st[8] == 1 && st[9] == 0x11);                           /* muted: light on, mic off */
	ds_mute_state(st, 0, 0);
	assert(st[8] == 0 && st[9] == 0x11);                           /* speaker only: mic stays off */
	puts("ok");
	return 0;
}
'''


@pytest.fixture(scope="module")
def harness():
    cc = shutil.which("cc") or shutil.which("gcc")
    if not cc:
        pytest.skip("no C compiler")
    d = pathlib.Path(tempfile.mkdtemp())
    (d / "t.c").write_text(HARNESS)
    subprocess.run([cc, "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror", "-I", str(TOOL),
                    "-o", str(d / "t"), str(d / "t.c")], check=True)
    yield d / "t"
    shutil.rmtree(d)


def test_full_report_becomes_the_events_android_already_knows(harness):
    r = subprocess.run([str(harness)], capture_output=True, text=True, timeout=20, check=False)
    assert r.returncode == 0 and r.stdout.strip() == "ok", r.stdout + r.stderr


def test_pad_mode_hands_input_back_and_never_grabs_it():
    # The full report silences hid-generic: the pad mode must write into the pad's own
    # event node (one device for Android) and must not take it (EVIOCGRAB would hide
    # those very events from Android). No event node: the pad is not switched at all.
    c = SRC.read_text()
    pad = c[c.index("static int cmd_pad("):c.index("int main(")]
    assert "open_input(p->node, 0)" in pad and "EVIOCGRAB" not in pad
    assert pad.index("if (ev_fd < 0)") < pad.index("ds_send_mute(p);")
    assert "not switching to the full report (no input)" in pad
    assert "write(ev_fd, ie," in pad
    assert '_Static_assert(DS_EV_KEY == EV_KEY' in c and "DS_BTN_FIRST == BTN_GAMEPAD" in c


def test_mute_drives_the_light_the_mic_power_and_the_audio():
    c = SRC.read_text()
    send = c[c.index("static void ds_send("):c.index("static OpusEncoder *ds_encoder(")]
    assert "ds_mute_state(r + 13, p->muted, mic);" in send  # every 0x36 carries the light
    frame = c[c.index("static void mic_frame("):c.index("static void mic_line(")]
    assert "if (p->muted)\n\t\tmemset(pcm, 0, sizeof(pcm));" in frame  # silence even if the pad sent sound
    h = HDR.read_text()
    assert "state[1] |= 0x03;" in h and "muted || !mic_on ? 0x10 : 0" in h
