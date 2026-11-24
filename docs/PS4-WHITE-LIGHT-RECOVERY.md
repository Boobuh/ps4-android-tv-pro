# PS4 frozen (black HDMI, white power LED) after Android TV

## What happened

GoldHEN handed off to Linux successfully (launcher **stage 7**, payload **OK**), but **no** files under `app/ps4-android/logs/` except `launcher.log`. That means Linux died **before** initramfs wrote `bootstrap.log` — usually an early **6.15 Baikal kernel** hang or panic.

With **`panic=0`** (old builds), a kernel panic or `WARN_ON` on the emergency-reboot path **does not reboot** the console. The system looks **frozen** with the **white** power LED.

## Recover the console (no unplug required)

1. **Hold the power button ~7 seconds** until you hear a second beep (hard power off).
2. Press power once to boot back into **orbis** (PS4 OS).
3. Turn on GoldHEN FTP again if you need logs: `PS4_HOST=<ip> swift tools/ps4-android-tv-console.swift pull`.

## Fix track in this repo (prevents repeat)

| Change | Purpose |
| --- | --- |
| Kernel **`panic=20`** + `oops=panic` | Auto-reboot after panic instead of indefinite white LED |
| Patch **`0002j`**: `icc_reboot` uses **Baikal bpcie** + `native_machine_emergency_restart` | Old path used Aeolia-only ICC and returned without reboot on Baikal Pro |
| Initramfs: **sync `early_hdd_logs`** (15×2s) | Writes `bootstrap.log` / `kernel.log` if Linux reaches `/init` |
| Baikal v60 display + ACPI SCI patches (`0002a`, `0002e`, …) | Addresses black HDMI when kernel gets far enough for amdgpu |

Rebuild and install a **new PKG** after these changes:

```bash
./scripts/android-tv-docker-release.sh
# or kernel-only then repack: android-tv-kernel-baikal-build.sh + android-tv-repack-initramfs.sh + pkg-only
```

## After one test launch

```bash
export PS4_HOST=10.0.1.23
swift tools/ps4-android-tv-console.swift pull
```

If `bootstrap.log` or `kernel-tail.log` appears, attach them to [`PS4-ANDROID-TV-BAIKAL-PRO-FIX.md`](PS4-ANDROID-TV-BAIKAL-PRO-FIX.md) / upstream console report.