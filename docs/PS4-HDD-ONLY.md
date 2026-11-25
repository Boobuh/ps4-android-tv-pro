# Internal HDD only (no USB for Android TV)

This Baikal Pro fork does **not** require a USB stick for:

| Task | Where it happens |
| --- | --- |
| **PKG install** | GoldHEN Package Installer from `/data/pkg/` (FTP upload) or USB — *optional* USB only to copy the PKG file |
| **Android system** | `/user/app/ps4-android/` on the PS4 **internal** user partition |
| **Boot assets** | `/user/app/ps4-android/boot/` (kernels, initramfs, cmdline) |
| **All logs** | `/user/app/ps4-android/logs/` and `logs/previous/` — pull with GoldHEN FTP |

Linux syncs logs to that folder every **10 s** while starting (`keep_logs` in `androidtv-ps4-start`). Orbis writes `launcher.log` before kexec.

**You do not need to plug in a USB stick for logs.** Optional USB–UART is only for serial kernel printk (see `docs/BAIKAL-BOOT-LOGGING.md`).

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

Each new PKG build (`1.1-b148-sync-ui`, …) **forces** refresh of `bzImage-baikal` + `initramfs.cpio.xz` on HDD when you open the app once (`package-build-id` stamp). Android **system** (`system.sfs` / `data.img`) is **not** wiped unless you run the wipe script.