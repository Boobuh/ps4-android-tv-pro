#!/system/bin/sh
# Universal PlayStation-pad driver policy (roadmap T28), the one place that sets it.
# Proven live 2026-12-28 on b308.
#
# This kernel (5.4) has the in-tree hid-sony driver built in (CONFIG_HID_SONY=y).
# Over Bluetooth hid-sony claims the DualShock 4 (054C:09CC / 05C4), then tries to
# read its calibration feature report through Android's Bluetooth-HID-to-uhid
# bridge, which returns all zeros; hid-sony fails the CRC check and tears the
# device down ("failed to claim input"), so the DS4 gets NO input device and NO
# /dev/hidraw node -- no buttons and no speaker. The DualSense (054C:0CE6) is
# unaffected only because hid-sony does not claim it and plain hid-generic drives
# it (kernel 5.4 has no hid-playstation).
#
# Fix, with no boot-file change: the HID core's runtime switch
# /sys/module/hid/parameters/ignore_special_drivers makes EVERY HID device use
# hid-generic and skip the in-kernel special drivers. The DS4 then enumerates like
# the DualSense: a real gamepad input device with the stock keylayout
# (Vendor_054c_Product_09cc.kl) plus a /dev/hidraw node for the speaker. The user's
# generic USB mouse/keyboard are hid-generic already, so nothing in use changes.
# The DualShock 3 (054C:0268) also needs this to get a node; a userspace enabler
# then starts its reporting (roadmap T30).
#
# It is set once at post-fs-data, long before any pad connects (pads connect after
# boot on a PS button). Writing it is not a heal or a fallback: it is a one-shot
# boot policy, like the writeback and read-ahead knobs in atv-storage.
#
# Trade-off: in-kernel special HID handling (hid-sony rumble/calibration, wiimote,
# logitech-hidpp, ...) is off; our userspace pad daemon drives rumble and audio
# over the raw node instead. Universal for every Baikal console and every pad.
#
# Kill switch (same-build A/B): setprop persist.atv.hidgeneric 0  leaves the
# kernel default (special drivers on). Never fails the boot.
L() { sh /system/bin/atv-log atv-hid-policy "$@"; }
W() { sh /system/bin/atv-log -w atv-hid-policy "$@"; }
P=${ATV_HID_PARAM:-/sys/module/hid/parameters/ignore_special_drivers}

if [ ! -w "$P" ]; then
	W "no HID driver switch at $P: leaving driver binding as the kernel set it"
	exit 0
fi
was=$(cat "$P" 2>/dev/null)
if [ "$(getprop persist.atv.hidgeneric)" = 0 ]; then
	L "HID special drivers left on (persist.atv.hidgeneric=0): ignore_special_drivers=$was"
	exit 0
fi
if [ "$was" = 1 ]; then
	L "every HID device already uses hid-generic (ignore_special_drivers=1)"
	exit 0
fi
if echo 1 > "$P" 2>/dev/null; then
	L "every HID device now uses hid-generic (ignore_special_drivers 1, was ${was:-0}): DualShock 4 and DualShock 3 enumerate like the DualSense"
else
	W "could not set ignore_special_drivers (now $(cat "$P" 2>/dev/null)): the DualShock 4 may not enumerate"
fi
exit 0
