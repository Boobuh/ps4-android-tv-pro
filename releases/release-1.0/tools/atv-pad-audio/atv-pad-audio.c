/* atv-pad-audio: PlayStation pad speaker (DualSense, DualShock 4) and DualSense
 * microphone over Bluetooth on Android (roadmap T24). A port of the protocol that
 * ps4-linux-pro proved on this console's kernel (docs/PS4-DUALSENSE-AUDIO.md
 * there, 2026-12-22: speaker heard, mic 30 s continuous): same report bytes, same
 * Opus/SBC settings, same 512-frame pacing and preroll.
 *
 * Bluetooth has no A2DP or HFP on these pads. Audio travels inside vendor HID
 * reports on the pad's hidraw node, which Android's Bluetooth stack creates
 * through uhid; every Bluetooth output report ends in a CRC32 (LE) over 0xA2 +
 * the report.
 *   DualSense (054C:0CE6, Edge 0DF2): speaker = output 0x36 (398 B) with one 10 ms
 *     stereo Opus frame (48 kHz, CBR 160 kbit/s = 200 B), one report per
 *     512/48000 s; setup = output 0x31 (78 B). Mic = input 0x31 whose byte 1 has
 *     low nibble 2: bytes 3..73 are one 10 ms mono Opus packet; it flows only
 *     while each 0x36 carries config mask 0xFF.
 *   DualShock 4 (054C:05C4, 09CC): speaker only = output 0x17 (462 B) with four
 *     SBC frames (32 kHz, dual channel, 16 blocks, 8 subbands, loudness,
 *     bitpool 25 = 112 B each) per 16 ms; armed and disarmed by output 0x11.
 *
 * Step 1 (this file): live proofs on the console, with nothing in the overlay
 * until they pass (guardrail).
 *   atv-pad-audio probe                        list Bluetooth PlayStation pads
 *   atv-pad-audio tone [SECONDS] [hidrawN]     beeps on the pad's speaker
 *   atv-pad-audio mic SECONDS OUT [hidrawN]    DualSense mic to OUT (s16le,
 *                                              48 kHz, mono) + level summary
 *   atv-pad-audio pad SECONDS [hidrawN] [OUT]  DualSense full report: mic mute
 *                                              button + light (PS5 style), the
 *                                              buttons and sticks handed back to
 *                                              Android (ds-pad.h); 0 = until the
 *                                              pad disconnects; with OUT the mic
 *                                              too (s16le 48 kHz mono, silence
 *                                              while muted) + a level line a second
 *   atv-pad-audio speaker [hidrawN]            stream s16le 48 kHz stereo from
 *                                              stdin to the DualSense speaker
 *   atv-pad-audio router [hidrawN] [pcmCxDyp]  drain the snd-aloop loopback
 *                                              capture to the DualSense speaker
 *                                              (the baked audio-picker output):
 *                                              Android -> HAL -> loopback -> pad.
 *                                              With an HDMI playback node it also
 *                                              writes HDMI, so TV + pad play at
 *                                              once (T32).
 * During "mic" the pad's input node is grabbed (EVIOCGRAB): mic frames reuse
 * report 0x31, which the kernel's generic HID driver would turn into phantom
 * button presses in Android (ps4-linux-pro NEVER-AGAIN 2026-12-22, Wine/WoW).
 * Plain lines on stdout; the overlay runs it through the one logger.
 * Protocol facts from GeorgLegato/LinuxAudio4Dualsense5, lorek123/
 * dualsense-linux-tools, eknowledger/padspeaker and theg4sh/dualshock-sound, as
 * documented in ps4-linux-pro; this is an independent implementation. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <math.h>
#include <opus/opus.h>
#include <poll.h>
#include <sbc/sbc.h>
#include <sound/asound.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

#include "ds-pad.h"

_Static_assert(DS_EV_KEY == EV_KEY && DS_EV_ABS == EV_ABS && DS_EV_SYN == EV_SYN, "event types");
_Static_assert(DS_BTN_FIRST == BTN_GAMEPAD && DS_HAT_X == ABS_HAT0X && DS_HAT_Y == ABS_HAT0Y, "event codes");

enum pad_kind { PAD_NONE, PAD_DUALSENSE, PAD_DS4 };

struct pad {
	enum pad_kind kind;
	char node[32];       /* hidrawN */
	char path[48];       /* /dev/hidrawN */
	int fd;
	unsigned seq, counter;
	long drops;
	int muted;           /* PS5-style mic mute: light on, pad mic off */
	int gone;            /* a write failed fatally: the pad went away, stop */
};

/* ------------------------------------------------------------------ CRC32 */
static uint32_t crc_table[256];

static void crc_init(void)
{
	for (uint32_t i = 0; i < 256; i++) {
		uint32_t c = i;
		for (int k = 0; k < 8; k++)
			c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
		crc_table[i] = c;
	}
}

/* Bluetooth output reports end in CRC32 (LE) over 0xA2 + the report bytes. */
static void put_bt_crc(uint8_t *r, size_t len_before_crc)
{
	uint32_t c = 0xFFFFFFFFu;
	c = crc_table[(c ^ 0xA2) & 0xFF] ^ (c >> 8);
	for (size_t i = 0; i < len_before_crc; i++)
		c = crc_table[(c ^ r[i]) & 0xFF] ^ (c >> 8);
	c ^= 0xFFFFFFFFu;
	for (int i = 0; i < 4; i++)
		r[len_before_crc + i] = (uint8_t)(c >> (8 * i));
}

/* ------------------------------------------------------------------ pads */
static enum pad_kind kind_of(const char *node)
{
	char p[128], line[160];
	snprintf(p, sizeof(p), "/sys/class/hidraw/%s/device/uevent", node);
	FILE *f = fopen(p, "r");
	if (!f)
		return PAD_NONE;
	enum pad_kind k = PAD_NONE;
	while (fgets(line, sizeof(line), f)) {
		if (strncmp(line, "HID_ID=0005:", 12))  /* Bluetooth only: USB pads are audio cards */
			continue;
		for (char *c = line; *c; c++)
			if (*c >= 'a' && *c <= 'f')
				*c -= 32;
		if (strstr(line, ":0000054C:00000CE6") || strstr(line, ":0000054C:00000DF2"))
			k = PAD_DUALSENSE;
		else if (strstr(line, ":0000054C:000005C4") || strstr(line, ":0000054C:000009CC"))
			k = PAD_DS4;
	}
	fclose(f);
	return k;
}

static const char *kind_name(enum pad_kind k)
{
	return k == PAD_DUALSENSE ? "DualSense" : k == PAD_DS4 ? "DualShock 4" : "none";
}

/* The given hidrawN, or the first Bluetooth PlayStation pad. */
static int find_pad(struct pad *p, const char *want)
{
	memset(p, 0, sizeof(*p));
	p->fd = -1;
	DIR *d = opendir("/sys/class/hidraw");
	if (!d)
		return -1;
	struct dirent *e;
	while ((e = readdir(d))) {
		if (strncmp(e->d_name, "hidraw", 6) || (want && strcmp(want, e->d_name)))
			continue;
		enum pad_kind k = kind_of(e->d_name);
		if (k == PAD_NONE)
			continue;
		p->kind = k;
		snprintf(p->node, sizeof(p->node), "%.31s", e->d_name);
		snprintf(p->path, sizeof(p->path), "/dev/%s", p->node);
		break;
	}
	closedir(d);
	return p->kind == PAD_NONE ? -1 : 0;
}

static void pad_write(struct pad *p, const uint8_t *r, size_t n)
{
	if (write(p->fd, r, n) != (ssize_t)n) {
		p->drops++;  /* Bluetooth queue full for a moment: drop this report */
		if (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR)
			p->gone = 1;  /* ENODEV/ENXIO: the pad disconnected, not backpressure */
	}
}

/* ------------------------------------------------------------------ DualSense */
#define DS_REPORT 398
#define OPUS_FRAMES 480   /* 10 ms at 48 kHz */
#define OPUS_BYTES 200    /* CBR 160 kbit/s */
#define BLOCK 512         /* stereo frames per report: sets the pace */
#define DS_PREROLL 24     /* silent reports before audio (no start pop) */
#define DS_MIC_VOLUME 40  /* 64 clipped normal speech at full scale (linux-pro) */

/* DualSense common output state (63 B) carried in every 0x36, as sniffed. */
static const uint8_t ds_snapshot_set[][2] = {
	{0, 0xFD}, {1, 0xE3}, {4, 0x7F}, {5, 0x64}, {7, 0x09}, {9, 0x10},
	{37, 0x0A}, {38, 0x04}, {42, 0x01}, {46, 0xFF},
};

static void ds_setup(struct pad *p)
{
	uint8_t r[78] = {0};
	r[0] = 0x31;
	r[1] = (uint8_t)((p->seq++ & 0x0F) << 4);
	r[2] = 0x10;
	r[3] = 0xA0;  /* valid: audio_control + speaker_volume */
	r[4] = 0x80;  /* valid: audio_control2 */
	r[8] = 0x64;  /* speaker volume */
	r[10] = 0x30; /* path: speaker */
	r[40] = 0x02; /* preamp (the speaker is quiet without it) */
	put_bt_crc(r, 74);
	pad_write(p, r, sizeof(r));
}

static void ds_send(struct pad *p, const uint8_t *opus, int n, int mic)
{
	uint8_t r[DS_REPORT] = {0};
	r[0] = 0x36;
	r[1] = (uint8_t)((p->seq++ & 0x0F) << 4);
	r[2] = 0x91; r[3] = 7;                     /* config sub-packet */
	r[4] = mic ? 0xFF : 0xFE;                  /* 0xFF: speaker + mic */
	memset(r + 5, 0x40, 5);
	r[10] = (uint8_t)p->counter++;
	r[11] = 0x90; r[12] = 63;                  /* state sub-packet */
	for (size_t i = 0; i < sizeof(ds_snapshot_set) / sizeof(ds_snapshot_set[0]); i++)
		r[13 + ds_snapshot_set[i][0]] = ds_snapshot_set[i][1];
	if (mic)
		r[13 + 6] = DS_MIC_VOLUME;
	ds_mute_state(r + 13, p->muted, mic);      /* the light and mic power follow the mute button */
	r[76] = 0x92; r[77] = 64;                  /* haptics sub-packet: silent */
	r[142] = 0x93; r[143] = OPUS_BYTES;        /* speaker sub-packet (0x96: headphone jack) */
	if (n > 0)
		memcpy(r + 144, opus, (size_t)(n > OPUS_BYTES ? OPUS_BYTES : n));
	put_bt_crc(r, DS_REPORT - 4);
	pad_write(p, r, sizeof(r));
}

static OpusEncoder *ds_encoder(void)
{
	int err = 0;
	OpusEncoder *e = opus_encoder_create(48000, 2, OPUS_APPLICATION_AUDIO, &err);
	if (!e || err != OPUS_OK)
		return NULL;
	opus_encoder_ctl(e, OPUS_SET_BITRATE(OPUS_BYTES * 8 * 100));
	opus_encoder_ctl(e, OPUS_SET_VBR(0));
	opus_encoder_ctl(e, OPUS_SET_COMPLEXITY(0));
	opus_encoder_ctl(e, OPUS_SET_EXPERT_FRAME_DURATION(OPUS_FRAMESIZE_10_MS));
	return e;
}

/* 512 stereo frames -> 480, downmixed to mono on both channels (one speaker). */
static void ds_resample(const int16_t *in, int16_t *out)
{
	for (int i = 0; i < OPUS_FRAMES; i++) {
		double x = i * 511.0 / 479.0;
		int j = (int)x, k = j < 511 ? j + 1 : j;
		double f = x - j;
		double a = (in[2 * j] + in[2 * j + 1]) * 0.5, b = (in[2 * k] + in[2 * k + 1]) * 0.5;
		out[2 * i] = out[2 * i + 1] = (int16_t)(a + (b - a) * f);
	}
}

/* ------------------------------------------------------------------ DualShock 4 */
#define DS4_REPORT 462
#define DS4_RATE 32000
#define DS4_PREROLL 4
#define DS4_VOLUME 0x4F   /* hardware maximum */

static void ds4_control(struct pad *p, int armed)
{
	uint8_t r[78] = {0};
	r[0] = 0x11; r[1] = 0xC0;                  /* HID + CRC */
	if (armed) {
		r[2] = 0xA0; r[3] = 0xB0;          /* audio on; valid: headset L/R + speaker volume */
		r[21] = r[22] = DS4_VOLUME;        /* headphone L/R */
		r[24] = DS4_VOLUME;                /* speaker */
	}
	put_bt_crc(r, 74);
	pad_write(p, r, sizeof(r));
}

static int ds4_send(struct pad *p, sbc_t *sbc, const int16_t *block)
{
	uint8_t r[DS4_REPORT] = {0};
	r[0] = 0x17; r[1] = 0x40; r[2] = 0xA0;
	r[3] = (uint8_t)p->counter; r[4] = (uint8_t)(p->counter >> 8);
	r[5] = 0x02;                               /* speaker (0x24: headphone jack) */
	size_t off = 6;
	for (int f = 0; f < 4; f++) {
		ssize_t written = 0;
		ssize_t used = sbc_encode(sbc, block + f * 128 * 2, 128 * 2 * 2, r + off, sizeof(r) - off - 4, &written);
		if (used <= 0 || written != 112)
			return -1;
		off += (size_t)written;
	}
	p->counter += 4;
	put_bt_crc(r, DS4_REPORT - 4);
	pad_write(p, r, sizeof(r));
	return 0;
}

static void ds4_sbc(sbc_t *s)
{
	sbc_init(s, 0);
	s->frequency = SBC_FREQ_32000;
	s->blocks = SBC_BLK_16;
	s->subbands = SBC_SB_8;
	s->mode = SBC_MODE_DUAL_CHANNEL;
	s->allocation = SBC_AM_LOUDNESS;
	s->bitpool = 25;
	s->endian = SBC_LE;
}

/* ------------------------------------------------------------------ pacing */
static void add_ns(struct timespec *t, long ns)
{
	t->tv_nsec += ns;
	while (t->tv_nsec >= 1000000000L) {
		t->tv_nsec -= 1000000000L;
		t->tv_sec++;
	}
}

static long ms_until(const struct timespec *t)
{
	struct timespec now;
	clock_gettime(CLOCK_MONOTONIC, &now);
	long ms = (t->tv_sec - now.tv_sec) * 1000 + (t->tv_nsec - now.tv_nsec) / 1000000;
	return ms < 0 ? 0 : ms;
}

/* Beeps: 0.4 s of 660 Hz, 0.6 s of silence, at a modest level. */
static void tone_block(int16_t *b, int rate, long *phase)
{
	for (int i = 0; i < BLOCK; i++, (*phase)++) {
		long in_second = *phase % rate;
		double v = in_second < rate * 4 / 10 ? 9000.0 * sin(2 * M_PI * 660.0 * (double)*phase / rate) : 0;
		b[2 * i] = b[2 * i + 1] = (int16_t)v;
	}
}

/* ------------------------------------------------------------------ commands */
static int cmd_probe(void)
{
	DIR *d = opendir("/sys/class/hidraw");
	int n = 0;
	struct dirent *e;
	while (d && (e = readdir(d))) {
		if (strncmp(e->d_name, "hidraw", 6))
			continue;
		enum pad_kind k = kind_of(e->d_name);
		if (k != PAD_NONE) {
			printf("pad %s: %s over Bluetooth (speaker%s)\n", e->d_name, kind_name(k),
			       k == PAD_DUALSENSE ? " + mic" : " only");
			n++;
		}
	}
	if (d)
		closedir(d);
	if (!n)
		printf("no Bluetooth DualSense or DualShock 4 connected\n");
	return n ? 0 : 1;
}

static int cmd_tone(struct pad *p, int seconds)
{
	int rate = p->kind == PAD_DUALSENSE ? 48000 : DS4_RATE;
	long period = (long)(1e9 * BLOCK / rate);
	long reports = (long)seconds * rate / BLOCK, phase = 0;
	int16_t block[BLOCK * 2], frame[OPUS_FRAMES * 2] = {0};
	uint8_t opus[OPUS_BYTES], silence[OPUS_BYTES];
	OpusEncoder *enc = NULL;
	sbc_t sbc;
	int ns = 0;
	if (p->kind == PAD_DUALSENSE) {
		if (!(enc = ds_encoder()))
			return printf("opus encoder failed\n"), 1;
		ns = opus_encode(enc, frame, OPUS_FRAMES, silence, OPUS_BYTES);
		ds_setup(p);
	} else {
		ds4_sbc(&sbc);
		ds4_control(p, 1);
	}
	struct timespec next;
	clock_gettime(CLOCK_MONOTONIC, &next);
	int preroll = p->kind == PAD_DUALSENSE ? DS_PREROLL : DS4_PREROLL;
	for (long i = 0; i < preroll + reports; i++) {
		add_ns(&next, period);
		if (p->kind == PAD_DUALSENSE) {
			if (i < preroll) {
				ds_send(p, silence, ns, 0);
			} else {
				tone_block(block, rate, &phase);
				ds_resample(block, frame);
				int n = opus_encode(enc, frame, OPUS_FRAMES, opus, OPUS_BYTES);
				ds_send(p, n > 0 ? opus : silence, n > 0 ? n : ns, 0);
			}
		} else {
			if (i < preroll)
				memset(block, 0, sizeof(block));
			else
				tone_block(block, rate, &phase);
			if (ds4_send(p, &sbc, block))
				return printf("sbc encoder failed\n"), 1;
		}
		clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
	}
	if (p->kind == PAD_DS4) {
		ds4_control(p, 0);
		sbc_finish(&sbc);
	} else {
		opus_encoder_destroy(enc);
	}
	printf("tone: %s %s, %d s, %ld reports, %ld dropped\n", kind_name(p->kind), p->node, seconds,
	       preroll + reports, p->drops);
	return p->drops * 10 > reports ? 1 : 0;
}

/* Read exactly n bytes from fd (handles short reads); returns bytes read, < n at EOF. */
static size_t read_full(int fd, void *buf, size_t n)
{
	size_t got = 0;
	while (got < n) {
		ssize_t r = read(fd, (char *)buf + got, n - got);
		if (r <= 0)
			break;
		got += (size_t)r;
	}
	return got;
}

/* Stream s16le 48 kHz stereo from stdin to the pad speaker, until end of input.
 * This is the bridge target: Android plays to the snd-aloop loopback, tinycap (or
 * the daemon) reads the mirror PCM and pipes it here. The blocking read paces it
 * (the loopback delivers at real time). DualSense only for now; the DS4 needs a
 * 48 k -> 32 k step (roadmap T29). */
static int cmd_speaker(struct pad *p)
{
	if (p->kind != PAD_DUALSENSE)
		return printf("speaker: streaming to the %s is not wired yet (needs 48 k->32 k); use tone\n",
			      kind_name(p->kind)), 1;
	OpusEncoder *enc = ds_encoder();
	if (!enc)
		return printf("opus encoder failed\n"), 1;
	int16_t block[BLOCK * 2], frame[OPUS_FRAMES * 2] = {0};
	uint8_t opus[OPUS_BYTES], silence[OPUS_BYTES];
	int ns = opus_encode(enc, frame, OPUS_FRAMES, silence, OPUS_BYTES);
	long period = (long)(1e9 * BLOCK / 48000), blocks = 0, under = 0;
	ds_setup(p);
	struct timespec next;
	clock_gettime(CLOCK_MONOTONIC, &next);
	for (int i = 0; i < DS_PREROLL; i++) {
		add_ns(&next, period);
		ds_send(p, silence, ns, 0);
		clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
	}
	for (;;) {
		size_t got = read_full(0, block, sizeof(block));
		if (got < sizeof(block)) {  /* EOF: pad the last partial block with silence */
			memset((char *)block + got, 0, sizeof(block) - got);
			if (got == 0)
				break;
			under++;
		}
		add_ns(&next, period);
		ds_resample(block, frame);
		int n = opus_encode(enc, frame, OPUS_FRAMES, opus, OPUS_BYTES);
		ds_send(p, n > 0 ? opus : silence, n > 0 ? n : ns, 0);
		clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
		if (got == 0)
			break;
		blocks++;
	}
	opus_encoder_destroy(enc);
	printf("speaker: %s %s, %ld blocks (%.1f s), %ld short, %ld reports dropped\n", kind_name(p->kind),
	       p->node, blocks, blocks * (double)BLOCK / 48000, under, p->drops);
	return 0;
}

/* ---------------------------------------------------------------- ALSA (hw)
 * A small, self-contained ALSA PCM hw layer: open a /dev/snd/pcmC*D* node, set
 * S16_LE at a rate/channels with the SNDRV_PCM ioctls, and read interleaved
 * frames. The hw_params mask/interval helpers and the ioctl order are the ones
 * tinyalsa uses (github.com/tinyalsa/tinyalsa, BSD), reimplemented here so the
 * router is one shipped binary with no extra library. Reads block, so they pace
 * the router at real time while Android feeds the loopback, and simply wait when
 * it is idle. The SNDRV structs come from the kernel's <sound/asound.h>. */
static int param_is_mask(int n)
{
	return n >= SNDRV_PCM_HW_PARAM_FIRST_MASK && n <= SNDRV_PCM_HW_PARAM_LAST_MASK;
}

static int param_is_interval(int n)
{
	return n >= SNDRV_PCM_HW_PARAM_FIRST_INTERVAL && n <= SNDRV_PCM_HW_PARAM_LAST_INTERVAL;
}

static struct snd_mask *param_to_mask(struct snd_pcm_hw_params *p, int n)
{
	return &p->masks[n - SNDRV_PCM_HW_PARAM_FIRST_MASK];
}

static struct snd_interval *param_to_interval(struct snd_pcm_hw_params *p, int n)
{
	return &p->intervals[n - SNDRV_PCM_HW_PARAM_FIRST_INTERVAL];
}

static void param_set_mask(struct snd_pcm_hw_params *p, int n, unsigned int bit)
{
	if (bit < SNDRV_MASK_MAX && param_is_mask(n)) {
		struct snd_mask *m = param_to_mask(p, n);
		m->bits[0] = 0;
		m->bits[1] = 0;
		m->bits[bit >> 5] |= (1u << (bit & 31));
	}
}

static void param_set_min(struct snd_pcm_hw_params *p, int n, unsigned int val)
{
	if (param_is_interval(n))
		param_to_interval(p, n)->min = val;
}

static void param_set_int(struct snd_pcm_hw_params *p, int n, unsigned int val)
{
	if (param_is_interval(n)) {
		struct snd_interval *i = param_to_interval(p, n);
		i->min = i->max = val;
		i->integer = 1;
	}
}

static void param_init(struct snd_pcm_hw_params *p)
{
	memset(p, 0, sizeof(*p));
	for (int n = SNDRV_PCM_HW_PARAM_FIRST_MASK; n <= SNDRV_PCM_HW_PARAM_LAST_MASK; n++) {
		struct snd_mask *m = param_to_mask(p, n);
		m->bits[0] = ~0u;
		m->bits[1] = ~0u;
	}
	for (int n = SNDRV_PCM_HW_PARAM_FIRST_INTERVAL; n <= SNDRV_PCM_HW_PARAM_LAST_INTERVAL; n++) {
		struct snd_interval *i = param_to_interval(p, n);
		i->min = 0;
		i->max = ~0u;
	}
	p->rmask = ~0u;
	p->cmask = 0;
	p->info = ~0u;
}

struct alsa {
	int fd;
};

/* Open pcmC<card>D<device>{c|p} for blocking S16_LE rate/chans transfer. */
static int alsa_open(struct alsa *a, int card, int device, int capture,
		     unsigned int rate, unsigned int chans, unsigned int period, unsigned int periods)
{
	char path[48];
	snprintf(path, sizeof(path), "/dev/snd/pcmC%dD%d%c", card, device, capture ? 'c' : 'p');
	int fd = open(path, O_RDWR | O_CLOEXEC);
	if (fd < 0)
		return -1;
	struct snd_pcm_hw_params hw;
	param_init(&hw);
	param_set_mask(&hw, SNDRV_PCM_HW_PARAM_ACCESS, SNDRV_PCM_ACCESS_RW_INTERLEAVED);
	param_set_mask(&hw, SNDRV_PCM_HW_PARAM_FORMAT, SNDRV_PCM_FORMAT_S16_LE);
	param_set_min(&hw, SNDRV_PCM_HW_PARAM_PERIOD_SIZE, period);
	param_set_int(&hw, SNDRV_PCM_HW_PARAM_CHANNELS, chans);
	param_set_int(&hw, SNDRV_PCM_HW_PARAM_PERIODS, periods);
	param_set_int(&hw, SNDRV_PCM_HW_PARAM_RATE, rate);
	if (ioctl(fd, SNDRV_PCM_IOCTL_HW_PARAMS, &hw)) {
		close(fd);
		return -1;
	}
	struct snd_pcm_sw_params sw;
	memset(&sw, 0, sizeof(sw));
	sw.tstamp_mode = SNDRV_PCM_TSTAMP_ENABLE;
	sw.period_step = 1;
	sw.avail_min = period;
	sw.start_threshold = capture ? 1 : (snd_pcm_uframes_t)period * periods / 2;
	sw.stop_threshold = (snd_pcm_uframes_t)period * periods * (capture ? 10u : 1u);
	sw.xfer_align = period / 2;
	if (ioctl(fd, SNDRV_PCM_IOCTL_SW_PARAMS, &sw) || ioctl(fd, SNDRV_PCM_IOCTL_PREPARE)) {
		close(fd);
		return -1;
	}
	a->fd = fd;
	return 0;
}

/* Read up to `frames` interleaved frames. Returns frames read, 0 after a
 * recovered overrun/interrupt, -1 on a fatal error. */
static int alsa_read(struct alsa *a, void *buf, unsigned int frames)
{
	struct snd_xferi x;
	x.buf = buf;
	x.frames = frames;
	x.result = 0;
	if (ioctl(a->fd, SNDRV_PCM_IOCTL_READI_FRAMES, &x) == 0)
		return (int)x.result;
	if (errno == EPIPE || errno == ESTRPIPE) {
		ioctl(a->fd, SNDRV_PCM_IOCTL_PREPARE);  /* overrun: re-arm, next read auto-starts */
		return 0;
	}
	if (errno == EINTR)
		return 0;
	return -1;
}

/* Write `frames` interleaved frames. Returns 0, or -1 on a fatal error; an
 * underrun is recovered (PREPARE) and the block is written once more. */
static int alsa_write(struct alsa *a, const void *buf, unsigned int frames)
{
	struct snd_xferi x;
	x.buf = (void *)buf;
	x.frames = frames;
	x.result = 0;
	if (ioctl(a->fd, SNDRV_PCM_IOCTL_WRITEI_FRAMES, &x) == 0)
		return 0;
	if (errno == EPIPE || errno == ESTRPIPE) {
		ioctl(a->fd, SNDRV_PCM_IOCTL_PREPARE);  /* underrun: re-arm and retry once */
		x.buf = (void *)buf;
		x.frames = frames;
		x.result = 0;
		return ioctl(a->fd, SNDRV_PCM_IOCTL_WRITEI_FRAMES, &x) == 0 ? 0 : -1;
	}
	return errno == EINTR ? 0 : -1;
}

static void alsa_close(struct alsa *a)
{
	if (a->fd >= 0) {
		ioctl(a->fd, SNDRV_PCM_IOCTL_DROP);
		close(a->fd);
		a->fd = -1;
	}
}

/* The number of the sound card named `id` (e.g. "Loopback"), or -1. */
static int find_card(const char *id)
{
	for (int c = 0; c < 32; c++) {
		char path[48], name[64] = {0};
		snprintf(path, sizeof(path), "/proc/asound/card%d/id", c);
		FILE *f = fopen(path, "r");
		if (!f)
			continue;
		char *got = fgets(name, sizeof(name), f);
		fclose(f);
		if (!got)
			continue;
		name[strcspn(name, "\r\n")] = 0;
		size_t len = strlen(name);
		while (len && name[len - 1] == ' ')
			name[--len] = 0;
		if (!strcmp(name, id))
			return c;
	}
	return -1;
}

/* router: drain the snd-aloop loopback capture -- what Android plays, once the
 * primary HAL is pointed at the loopback (hal.audio.out=pcmC<loop>D0p) -- and
 * stream it to the DualSense speaker in real time. This is the baked audio-picker
 * output path, 'tinycap | speaker' collapsed into one shipped binary. DualSense
 * only for now (the DS4 needs 48 k -> 32 k, roadmap T29).
 *
 * With hdmi_node ("pcmC<c>D<d>", the HDA HDMI playback node) the same block is
 * also written to HDMI, so the TV and the pad play at once (T32): the HAL feeds
 * the loopback and the router fans one stream out to both. The blocking loopback
 * read paces us; the blocking HDMI write keeps HDMI fed. The two cards run off
 * different clocks, so a slow drift eventually under/overruns one side -- each
 * recovers (PREPARE) with at most a tiny click, acceptable until an async
 * resampler (later). Runs until the pad disconnects or it is killed; with no HDMI
 * sink it keeps the speaker armed with silence while Android is idle. */
static int cmd_router(struct pad *p, const char *hdmi_node)
{
	if (p->kind != PAD_DUALSENSE)
		return printf("router: the %s needs 48 k -> 32 k (roadmap T29); DualSense only\n",
			      kind_name(p->kind)), 1;
	int card = find_card("Loopback");
	if (card < 0)
		return printf("router: no Loopback sound card (snd-aloop not loaded)\n"), 1;
	struct alsa cap = {.fd = -1}, hdmi = {.fd = -1};
	if (alsa_open(&cap, card, 1, 1, 48000, 2, BLOCK, 4))
		return printf("router: cannot open loopback capture card %d dev 1: %s\n",
			      card, strerror(errno)), 1;
	if (hdmi_node) {
		int hc = -1, hd = -1;
		if (sscanf(hdmi_node, "pcmC%dD%d", &hc, &hd) != 2 ||
		    alsa_open(&hdmi, hc, hd, 0, 48000, 2, BLOCK, 4)) {
			alsa_close(&cap);
			return printf("router: cannot open HDMI playback %s: %s\n", hdmi_node, strerror(errno)), 1;
		}
	}
	OpusEncoder *enc = ds_encoder();
	if (!enc) {
		alsa_close(&cap);
		alsa_close(&hdmi);
		return printf("opus encoder failed\n"), 1;
	}
	int16_t block[BLOCK * 2], frame[OPUS_FRAMES * 2] = {0};
	uint8_t opus[OPUS_BYTES], silence[OPUS_BYTES];
	int ns = opus_encode(enc, frame, OPUS_FRAMES, silence, OPUS_BYTES);
	long blocks = 0, gaps = 0, period_ns = (long)(1e9 * BLOCK / 48000.0);
	struct timespec next;
	clock_gettime(CLOCK_MONOTONIC, &next);
	printf("router: DualSense %s <- Loopback card %d dev 1%s (48 kHz stereo)\n",
	       p->node, card, hdmi_node ? " + HDMI" : "");
	ds_setup(p);
	for (int i = 0; i < DS_PREROLL; i++)
		ds_send(p, silence, ns, 0);
	while (!p->gone) {
		int got = alsa_read(&cap, block, BLOCK);
		if (got < 0)
			break;
		if (got == 0) {
			if (hdmi.fd < 0) {  /* no HDMI: pace a silent block, keep the speaker armed */
				add_ns(&next, period_ns);
				clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
				ds_send(p, silence, ns, 0);
				blocks++;
			}
			gaps++;  /* with HDMI the write paces us; a loopback overrun just skips a block */
			continue;
		}
		if (hdmi.fd < 0)
			clock_gettime(CLOCK_MONOTONIC, &next);  /* active: the blocking read paces us */
		if ((unsigned int)got < BLOCK)
			memset(block + got * 2, 0, (size_t)(BLOCK - (unsigned int)got) * 2 * sizeof(int16_t));
		if (hdmi.fd >= 0 && alsa_write(&hdmi, block, BLOCK) < 0)
			break;  /* HDMI went away */
		ds_resample(block, frame);
		int n = opus_encode(enc, frame, OPUS_FRAMES, opus, OPUS_BYTES);
		ds_send(p, n > 0 ? opus : silence, n > 0 ? n : ns, 0);
		blocks++;
	}
	opus_encoder_destroy(enc);
	alsa_close(&cap);
	alsa_close(&hdmi);
	printf("router: stopped -- %ld blocks (%.1f s), %ld gaps, %ld dropped%s\n",
	       blocks, blocks * (double)BLOCK / 48000, gaps, p->drops,
	       p->gone ? " (pad disconnected)" : "");
	return p->gone ? 1 : 0;
}

/* The pad's evdev node, grabbed while mic frames flow (no phantom presses). */
/* The pad's event node (hid-generic's input device for this hidraw node), opened
 * read-write; grab = 1 takes it from Android (EVIOCGRAB) while the mic is on. */
static int open_input(const char *node, int grab)
{
	char dir[128], path[512];
	snprintf(dir, sizeof(dir), "/sys/class/hidraw/%s/device/input", node);
	DIR *d = opendir(dir);
	struct dirent *e, *f;
	while (d && (e = readdir(d))) {
		if (strncmp(e->d_name, "input", 5))
			continue;
		snprintf(path, sizeof(path), "%s/%s", dir, e->d_name);
		DIR *d2 = opendir(path);
		while (d2 && (f = readdir(d2))) {
			if (strncmp(f->d_name, "event", 5))
				continue;
			snprintf(path, sizeof(path), "/dev/input/%s", f->d_name);
			int fd = open(path, O_RDWR | O_CLOEXEC);
			if (fd >= 0 && (!grab || ioctl(fd, EVIOCGRAB, 1) == 0)) {
				if (grab)
					printf("mic: %s grabbed while the mic is on (no phantom presses)\n", path);
				closedir(d2);
				closedir(d);
				return fd;
			}
			if (fd >= 0)
				close(fd);
		}
		if (d2)
			closedir(d2);
	}
	if (d)
		closedir(d);
	return -1;
}

static int cmd_mic(struct pad *p, int seconds, const char *out_path)
{
	if (p->kind != PAD_DUALSENSE)
		return printf("mic: %s has no built-in mic\n", kind_name(p->kind)), 1;
	int grab = open_input(p->node, 1);
	if (grab < 0)
		return printf("mic: could not grab the pad's input node; not starting (phantom presses)\n"), 1;
	FILE *out = fopen(out_path, "wb");
	if (!out)
		return printf("mic: cannot write %s: %s\n", out_path, strerror(errno)), close(grab), 1;
	int err = 0;
	OpusEncoder *enc = ds_encoder();
	OpusDecoder *dec = opus_decoder_create(48000, 1, &err);
	if (!enc || !dec || err != OPUS_OK)
		return printf("opus failed\n"), fclose(out), close(grab), 1;
	int16_t zero[OPUS_FRAMES * 2] = {0}, pcm[OPUS_FRAMES];
	uint8_t silence[OPUS_BYTES], in[600];
	int ns = opus_encode(enc, zero, OPUS_FRAMES, silence, OPUS_BYTES);
	long period = (long)(1e9 * BLOCK / 48000), reports = (long)seconds * 48000 / BLOCK;
	long frames = 0, bad = 0, samples = 0, gaps = 0, inputs = 0;
	double sum2 = 0, first_ms = 0;
	int peak = 0;
	unsigned last_seq = 0;
	ds_setup(p);
	struct timespec next, t0, now;
	clock_gettime(CLOCK_MONOTONIC, &next);
	t0 = next;
	for (long i = 0; i < reports; i++) {
		add_ns(&next, period);
		ds_send(p, silence, ns, 1);
		for (;;) {  /* read whatever arrives until the next report is due */
			struct pollfd pf = {.fd = p->fd, .events = POLLIN};
			if (poll(&pf, 1, (int)ms_until(&next)) <= 0)
				break;
			ssize_t n = read(p->fd, in, sizeof(in));
			if (n < 78 || in[0] != 0x31)
				continue;
			/* byte 1's high nibble counts every 0x31 input report (state and mic):
			 * a jump means reports lost on the air */
			unsigned seq = in[1] >> 4;
			if (inputs++)
				gaps += (seq - last_seq - 1) & 0x0F;
			last_seq = seq;
			if ((in[1] & 0x0F) != 2)
				continue;  /* gamepad state (type 1) */
			int got = opus_decode(dec, in + 3, 71, pcm, OPUS_FRAMES, 0);
			if (got <= 0) {
				bad++;
				continue;
			}
			if (!frames) {
				clock_gettime(CLOCK_MONOTONIC, &now);
				first_ms = (now.tv_sec - t0.tv_sec) * 1e3 + (now.tv_nsec - t0.tv_nsec) / 1e6;
			}
			frames++;
			for (int s = 0; s < got; s++) {
				int a = pcm[s] < 0 ? -pcm[s] : pcm[s];
				peak = a > peak ? a : peak;
				sum2 += (double)pcm[s] * pcm[s];
			}
			samples += got;
			fwrite(pcm, sizeof(int16_t), (size_t)got, out);
		}
	}
	for (int i = 0; i < 4; i++)  /* speaker only again: the pad stops sending mic frames */
		ds_send(p, silence, ns, 0);
	fclose(out);
	close(grab);
	opus_encoder_destroy(enc);
	opus_decoder_destroy(dec);
	double rms = samples ? sqrt(sum2 / samples) : 0;
	double flowing = seconds - first_ms / 1e3;
	printf("mic: %ld frames in %d s (%.0f/s, expected ~100); first after %.0f ms, then %.0f/s; %ld input reports, "
	       "%ld lost on the air (sequence); %ld undecodable, peak %d, rms %.0f (%.1f dBFS), %ld reports dropped; "
	       "audio in %s\n", frames, seconds, frames / (double)seconds, first_ms,
	       flowing > 0 ? frames / flowing : 0.0, inputs, gaps, bad, peak, rms,
	       rms > 0 ? 20 * log10(rms / 32768.0) : -99.0, p->drops, out_path);
	return frames ? 0 : 1;
}

static void ds_send_mute(struct pad *p)
{
	uint8_t r[78];
	ds_mute_report(r, p->seq++, p->muted);
	put_bt_crc(r, 74);
	pad_write(p, r, sizeof(r));
}

/* Mic mute button and light, PS5 style: a press toggles; muted = light on and the
 * pad's mic powered off. The full report this needs silences hid-generic, so every
 * button, stick and trigger change is written into the pad's event node with the
 * codes hid-generic used: Android keeps one device with the same key layout. */
struct mic_meter {
	OpusDecoder *dec;
	FILE *out;
	long frames, bad, samples;
	double sum2;
	int peak;
};

/* One mic report (input 0x31 type 2): decoded to OUT, silence while muted. */
static void mic_frame(struct pad *p, struct mic_meter *m, const uint8_t *in, ssize_t n)
{
	int16_t pcm[OPUS_FRAMES];
	if (n < 74)
		return;
	int got = opus_decode(m->dec, in + 3, 71, pcm, OPUS_FRAMES, 0);
	if (got <= 0) {
		m->bad++;
		return;
	}
	m->frames++;
	if (p->muted)
		memset(pcm, 0, sizeof(pcm));
	for (int s = 0; s < got; s++) {
		int a = pcm[s] < 0 ? -pcm[s] : pcm[s];
		m->peak = a > m->peak ? a : m->peak;
		m->sum2 += (double)pcm[s] * pcm[s];
	}
	m->samples += got;
	fwrite(pcm, sizeof(int16_t), (size_t)got, m->out);
}

static void mic_line(struct pad *p, struct mic_meter *m)
{
	double rms = m->samples ? sqrt(m->sum2 / (double)m->samples) : 0;
	printf("mic: %ld frames/s, peak %d, %.1f dBFS%s%s\n", m->frames, m->peak,
	       rms > 0 ? 20 * log10(rms / 32768.0) : -99.0, m->bad ? " (undecodable frames)" : "",
	       p->muted ? " (muted: silence)" : "");
	m->frames = m->bad = m->samples = 0;
	m->sum2 = 0;
	m->peak = 0;
}

static int cmd_pad(struct pad *p, int seconds, const char *mic_path)
{
	if (p->kind != PAD_DUALSENSE)
		return printf("pad: %s has no mic mute button\n", kind_name(p->kind)), 1;
	int ev_fd = open_input(p->node, 0);
	if (ev_fd < 0)
		return printf("pad: cannot open the pad's event node; not switching to the full report (no input)\n"), 1;
	struct mic_meter m = {0};
	int16_t zero[OPUS_FRAMES * 2] = {0};
	uint8_t silence[OPUS_BYTES];
	int ns = 0, err = 0;
	OpusEncoder *enc = NULL;
	if (mic_path) {
		m.out = fopen(mic_path, "wb");
		enc = ds_encoder();
		m.dec = opus_decoder_create(48000, 1, &err);
		if (!m.out || !enc || !m.dec || err != OPUS_OK)
			return printf("pad: mic setup failed (%s)\n", m.out ? "opus" : strerror(errno)), close(ev_fd), 1;
		ns = opus_encode(enc, zero, OPUS_FRAMES, silence, OPUS_BYTES);
	}
	long period = (long)(1e9 * BLOCK / 48000);
	struct timespec next, tick;
	uint8_t in[600];
	struct ds_in last = {0};
	struct ds_ev ev[DS_MAX_EVENTS];
	struct input_event ie[DS_MAX_EVENTS];
	long states = 0, written = 0, presses = 0, lost = 0;
	struct timespec end;
	clock_gettime(CLOCK_MONOTONIC, &end);
	end.tv_sec += seconds;
	ds_send_mute(p);  /* light off, mic on; the pad now sends its full report */
	printf("pad: full report on; mic mute button active (light off: mic on)%s\n", mic_path ? "; mic streaming" : "");
	clock_gettime(CLOCK_MONOTONIC, &next);
	tick = next;
	tick.tv_sec++;
	int rc = 0;
	while (!seconds || ms_until(&end) > 0) {
		long wait = seconds && ms_until(&end) < 1000 ? ms_until(&end) : 1000;
		if (mic_path) {
			if (!ms_until(&next)) {  /* the mic flows only while 0x36 asks for it, at this pace */
				ds_send(p, silence, ns, 1);
				add_ns(&next, period);
			}
			if (!ms_until(&tick)) {
				mic_line(p, &m);
				tick.tv_sec++;
			}
			wait = ms_until(&next) < wait ? ms_until(&next) : wait;
		}
		struct pollfd pf = {.fd = p->fd, .events = POLLIN};
		int pr = poll(&pf, 1, (int)wait);
		if (pr < 0 && errno != EINTR)
			break;
		if (pr > 0 && (pf.revents & (POLLHUP | POLLERR))) {
			printf("pad: disconnected\n");
			break;
		}
		if (pr <= 0)
			continue;
		ssize_t n = read(p->fd, in, sizeof(in));
		if (n < 0) {
			if (errno == EAGAIN || errno == EINTR)
				continue;
			printf("pad: disconnected (%s)\n", strerror(errno));
			break;
		}
		if (mic_path && n >= 2 && in[0] == 0x31 && (in[1] & 0x0F) == 2) {
			mic_frame(p, &m, in, n);
			continue;
		}
		int pressed = 0, k = ds_translate(in, n, &last, ev, &pressed);
		if (!k && !pressed)
			continue;
		states++;
		if (k) {
			memset(ie, 0, sizeof(ie));
			for (int i = 0; i < k; i++) {
				ie[i].type = ev[i].type;
				ie[i].code = ev[i].code;
				ie[i].value = ev[i].value;
			}
			if (write(ev_fd, ie, sizeof(ie[0]) * (size_t)k) == (ssize_t)(sizeof(ie[0]) * (size_t)k))
				written += k;
			else
				lost += k;
		}
		if (pressed) {
			presses++;
			p->muted = !p->muted;
			if (!mic_path)
				ds_send_mute(p);  /* while the mic streams, every 0x36 carries the light */
			printf("pad: mic %s\n", p->muted ? "muted (mute light on)" : "on (mute light off)");
		}
	}
	printf("pad: %ld state reports, %ld input events to Android, %ld not written, %ld mute presses; mic %s; "
	       "%ld output reports dropped\n", states, written, lost, presses, p->muted ? "muted" : "on", p->drops);
	if (lost)
		rc = 1;
	if (mic_path) {
		for (int i = 0; i < 4; i++)  /* speaker only again: the pad stops sending mic frames */
			ds_send(p, silence, ns, 0);
		fclose(m.out);
		opus_encoder_destroy(enc);
		opus_decoder_destroy(m.dec);
	}
	close(ev_fd);
	return rc;
}

int main(int argc, char **argv)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	crc_init();
	if (argc < 2) {
		fprintf(stderr, "usage: %s probe | tone [SECONDS] [hidrawN] | mic SECONDS OUT [hidrawN] | "
			"pad SECONDS [hidrawN] | speaker [hidrawN] | router [hidrawN] [pcmC0D3p]\n", argv[0]);
		return 2;
	}
	if (!strcmp(argv[1], "probe"))
		return cmd_probe();
	int is_tone = !strcmp(argv[1], "tone"), is_mic = !strcmp(argv[1], "mic"),
	    is_pad = !strcmp(argv[1], "pad"), is_speaker = !strcmp(argv[1], "speaker"),
	    is_router = !strcmp(argv[1], "router");
	if (is_speaker || is_router) {
		const char *want = NULL, *hdmi = NULL;  /* "pcmC..." is the HDMI node, else the pad */
		for (int i = 2; i < argc; i++) {
			if (!strncmp(argv[i], "pcmC", 4))
				hdmi = argv[i];
			else
				want = argv[i];
		}
		struct pad sp;
		if (find_pad(&sp, want))
			return printf("no Bluetooth DualSense or DualShock 4%s%s\n",
				      want ? " at " : "", want ? want : ""), 1;
		sp.fd = open(sp.path, O_WRONLY | O_NONBLOCK | O_CLOEXEC);
		if (sp.fd < 0)
			return printf("cannot open %s: %s\n", sp.path, strerror(errno)), 1;
		int rc = is_router ? cmd_router(&sp, hdmi) : cmd_speaker(&sp);
		close(sp.fd);
		return rc;
	}
	if (!is_tone && !is_mic && !is_pad) {
		fprintf(stderr, "unknown command %s\n", argv[1]);
		return 2;
	}
	int seconds = argc > 2 ? atoi(argv[2]) : 3;
	if (is_pad ? seconds < 0 || seconds > 86400 : seconds < 1 || seconds > 60) {
		fprintf(stderr, is_pad ? "SECONDS must be 0..86400 (0: until the pad disconnects)\n" : "SECONDS must be 1..60\n");
		return 2;
	}
	if (is_mic && argc < 4) {
		fprintf(stderr, "usage: %s mic SECONDS OUT [hidrawN]\n", argv[0]);
		return 2;
	}
	const char *want = is_mic ? (argc > 4 ? argv[4] : NULL) : (argc > 3 ? argv[3] : NULL);
	struct pad p;
	if (find_pad(&p, want)) {
		printf("no Bluetooth DualSense or DualShock 4%s%s\n", want ? " at " : "", want ? want : "");
		return 1;
	}
	p.fd = open(p.path, (is_tone ? O_WRONLY : O_RDWR) | O_NONBLOCK | O_CLOEXEC);
	if (p.fd < 0) {
		printf("cannot open %s: %s\n", p.path, strerror(errno));
		return 1;
	}
	int rc = is_tone ? cmd_tone(&p, seconds) : is_mic ? cmd_mic(&p, seconds, argv[3])
		: cmd_pad(&p, seconds, argc > 4 ? argv[4] : NULL);
	close(p.fd);
	return rc;
}
