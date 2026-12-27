#!/system/bin/sh
# Boot-time Android defaults for the PS4. Runs on every boot once Android
# reports boot completion. On a fresh install, Android TV setup is still
# starting at that point and an early write can fail, so each setting is
# retried and read back for up to five minutes. Every step is logged:
# logcat -s androidtv-defaults
note() { log -p i -t androidtv-defaults "$*"; }

# ensure TABLE KEY VALUE: write the setting until reading it back matches.
ensure() {
    attempt=1
    while [ "$attempt" -le 60 ]; do
        if [ "$(settings get "$1" "$2" 2>&1)" = "$3" ]; then
            note "$1 $2=$3 (attempt $attempt)"
            return 0
        fi
        result=$(settings put "$1" "$2" "$3" 2>&1) || note "$1 $2: write failed: $result"
        if [ "$(settings get "$1" "$2" 2>&1)" = "$3" ]; then
            note "$1 $2=$3 (attempt $attempt)"
            return 0
        fi
        attempt=$((attempt + 1))
        sleep 5
    done
    note "$1 $2: gave up, still $(settings get "$1" "$2" 2>&1)"
    return 1
}

note "applying PS4 defaults"

# Android sleep locks up PS4 Linux, so idle time runs the screensaver instead
# and never goes to sleep. The screensaver itself is the build default
# (screensaver-overlay); these settings back it up on installs from 1.0.
ensure secure screensaver_enabled 1
ensure secure screensaver_activate_on_sleep 1
ensure secure sleep_timeout -1

# Name the device after the console the start script detected (Build.MODEL,
# for example "PS4 Pro Baikal"). Older builds named it "PlayStation 4" or
# left the Pixel name; those are renamed once. A name chosen later in Settings
# is kept.
model=$(getprop ro.product.model)
case "$model" in PS4*) name="$model";; *) name='PlayStation 4';; esac
if [ "$(getprop persist.vendor.androidtv.named)" != 2 ]; then
    case "$(settings get global device_name 2>&1)" in
        ''|null|'PlayStation 4'|Pixel*)
            ensure global device_name "$name" && setprop persist.vendor.androidtv.named 2 || note "could not record that the name was set" ;;
        *)
            setprop persist.vendor.androidtv.named 2 || note "could not record that the name was kept" ;;
    esac
fi
note "done"
