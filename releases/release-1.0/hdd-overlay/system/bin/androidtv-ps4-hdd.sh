#!/system/bin/sh
# PS4 additions that run as root once Android has booted. They come from the
# HDD, so changing them never changes the frozen boot initramfs.
# Every step is logged: logcat -s androidtv-ps4-hdd
note() { log -p i -t androidtv-ps4-hdd "$*"; }

# Which console is this? Read from PCI IDs, so every model names itself:
# PS4 Pro has the Gladius GPU (1002:9924); the Sony southbridge names the
# board generation (Aeolia, Belize, Baikal).
pro=
sb=
for d in /sys/bus/pci/devices/*; do
    vendor=$(cat "$d/vendor" 2>/dev/null)
    device=$(cat "$d/device" 2>/dev/null)
    [ "$vendor" = 0x1002 ] && [ "$device" = 0x9924 ] && pro=1
    if [ "$vendor" = 0x104d ]; then
        case "$device" in
            0x908f) sb=Aeolia ;;
            0x90c8) sb=Belize ;;
            0x90d7) sb=Baikal ;;
        esac
    fi
done
model=PS4
[ -n "$pro" ] && model='PS4 Pro'
[ -n "$sb" ] && model="$model $sb"
note "console: $model"

# Device name (Settings > Device name, casting, Bluetooth). Wait until the
# older default script has finished, then rename once from the old defaults.
# A name chosen later in Settings is kept.
waited=0
while [ "$(getprop init.svc.androidtv-device-name)" = running ] && [ "$waited" -lt 330 ]; do
    sleep 5
    waited=$((waited + 5))
done
name_now() { settings get global device_name 2>&1; }
is_default() { case "$1" in ''|null|'PlayStation 4'|Pixel*) return 0 ;; esac; return 1; }
if [ "$(getprop persist.vendor.androidtv.named)" != 2 ]; then
    attempt=1
    while is_default "$(name_now)" && [ "$attempt" -le 60 ]; do
        settings put global device_name "$model" >/dev/null 2>&1 || note "device name: write failed (attempt $attempt)"
        is_default "$(name_now)" && { attempt=$((attempt + 1)); sleep 5; }
    done
    if is_default "$(name_now)"; then
        note "device name: gave up, still $(name_now)"
    else
        setprop persist.vendor.androidtv.named 2
        note "device name: $(name_now)"
    fi
fi

# 1 GiB of compressed swap in RAM. If it fails, Android runs without swap.
zdev=/dev/block/zram0
[ -e "$zdev" ] || zdev=/dev/zram0
if grep -q zram0 /proc/swaps 2>/dev/null; then
    note "zram swap already on"
elif [ -e /sys/block/zram0/disksize ] && echo 1073741824 > /sys/block/zram0/disksize \
        && mkswap "$zdev" >/dev/null 2>&1 && swapon "$zdev"; then
    note "zram swap on (1 GiB)"
else
    note "zram swap unavailable; continuing without swap"
fi
note "done"
