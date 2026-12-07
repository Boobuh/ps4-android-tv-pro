# Internal HDD only (no USB for Android TV)

This Baikal Pro fork’s **app and Linux runtime never use a USB stick** for install, Android, boot assets, or logs.

| Task | Where it happens |
| --- | --- |
| **PKG file delivery** | Prefer FTP → `/data/pkg/` then GoldHEN Package Installer. Copying the PKG on a USB stick is *only* a way to feed Package Installer — our app never reads that stick. |
| **Android system** | `/user/app/ps4-android/` on the PS4 **internal** user partition (disk **partition 27**) |
| **Boot assets** | `/user/app/ps4-android/boot/` (kernels, initramfs, cmdline) |
| **All logs** | `/user/app/ps4-android/logs/` (+ `logs/previous/`) — pull with GoldHEN FTP |

### How Linux picks the drive

`androidtv-ps4-start` / probe `init` select **`/dev/sdX27` only**, and **skip** `sysfs …/removable=1` (USB mass-storage sticks). The internal HDD is found by Sony’s partition 27 + EAP key, not by “first USB disk”.

### Not USB storage

- DualShock / “USB CONTROLLER” onboarding slides = gamepad, not a stick  
- `hardware.txt` may list USB **controllers** for diag; that is not log export  
- Optional USB–UART is serial printk only (`docs/BAIKAL-BOOT-LOGGING.md`), never a filesystem for logs  

### Verify a build

```bash
bash scripts/android-tv-verify-hdd-only.sh
bash scripts/android-tv-console-check-all-logs.sh
```

### Full reinstall on HDD

```bash
bash scripts/android-tv-console-wipe-install.sh --yes
```

Then reinstall the PKG and open the app (expect long GiB copy, not a 2-second skip).

### Lineage / boot animation vs black screen

| What you see | Meaning |
| --- | --- |
| **Orbis app** (LINUX PREP / LINUX READY countdown) | PS4 still running; **not** Android yet |
| **Black after handoff** | Linux took HDMI — **Lineage only appears if the 6.15 kernel actually boots** |
| **White / blue LED, frozen** | Linux likely **never** started → no Lineage, no `progress.log` on HDD |

Each new PKG build forces refresh of `bzImage-baikal` + `initramfs.cpio.xz` on HDD when you open the app once (`package-build-id` stamp). Android **system** (`system.sfs` / `data.img`) is **not** wiped unless you run the wipe script.
