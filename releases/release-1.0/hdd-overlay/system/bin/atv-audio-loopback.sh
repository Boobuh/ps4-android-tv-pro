#!/system/bin/sh
# ALSA loopback card for the DualSense speaker/mic bridge (roadmap T24, step 1).
# K1 has CONFIG_SND_ALOOP unset; snd-aloop.ko is upstream sound/drivers/aloop.c
# built for this exact kernel (scripts/atv-runtime-modules-build.sh). What an app
# plays on Loopback device 0 can be read on device 1 (and back), which is how the
# bridge will carry call audio between Android and the pad. Loaded after boot
# completes, so Android's own HDMI card keeps index 0 and nothing at boot changes.
# Kill switch: setprop persist.atv.audio_loopback 0. Universal, bounded, never fails.
L() { sh /system/bin/atv-log atv-audio "$@"; }
[ "$(getprop persist.atv.audio_loopback)" = 0 ] && { L 'loopback card disabled (persist.atv.audio_loopback=0)'; exit 0; }
# Loaded = its /sys/module folder (b306, as in atv-wifi-handoff).
if [ ! -d /sys/module/snd_aloop ]; then
 insmod /system/lib/modules/atv/snd-aloop.ko id=Loopback pcm_substreams=2 ||
  { L 'snd-aloop.ko failed to load; no loopback card (calls still use HDMI)'; exit 0; }
fi
L "loopback card: $(grep -m 1 'Loopback' /proc/asound/cards | sed 's/^ *//')"
exit 0
