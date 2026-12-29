#!/system/bin/sh
# Pass USB mass storage through to Android (roadmap "USB drives in Android"). Linux sees
# USB sticks but Android is never told, so they do not show up. One-shot at boot_completed:
# ask vold (the `sm` storage manager) to mount every public volume it already knows but
# has not mounted. No watcher: a stick plugged in after boot is still a manual `sm mount`
# (a connect hook or poller would be a heal, as for the audio picker). Kill switch:
# setprop persist.atv.usbmount 0. Universal, never fails.
L() { sh /system/bin/atv-log atv-usb-storage "$@"; }
W() { sh /system/bin/atv-log -w atv-usb-storage "$@"; }
[ "$(getprop persist.atv.usbmount)" = 0 ] && { L 'USB passthrough disabled (persist.atv.usbmount=0)'; exit 0; }
command -v sm >/dev/null 2>&1 || { L 'no storage manager (sm) on this build; nothing to do'; exit 0; }
vols=$(sm list-volumes all 2>/dev/null)
[ -n "$vols" ] || { L 'no storage volumes reported by vold'; exit 0; }
total=0; mounted=0
printf '%s\n' "$vols" | while read -r id state _; do
	case "$id" in public:*) ;; *) continue ;; esac
	total=$((total+1))
	[ "$state" = unmounted ] || continue
	if sm mount "$id" 2>/dev/null; then L "mounted $id"; mounted=$((mounted+1)); else W "could not mount $id"; fi
done
L "USB passthrough: $(printf '%s\n' "$vols" | grep -c '^public:') public volume(s) checked"
exit 0
