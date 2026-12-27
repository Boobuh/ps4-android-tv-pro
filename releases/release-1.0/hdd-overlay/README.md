# HDD overlay (Android /system additions without touching the initramfs)

The boot initramfs is frozen (`scripts/atv-boot-limits.env`). Put new Android-side
files under `system/` here, using Android `/system` paths, for example
`system/etc/init/<name>.rc` and `system/bin/<name>.sh`.

`scripts/atv-hdd-overlay.py` appends them to `ndk-translation.tar.gz`. The PKG
installs that archive on the HDD (also in MINIMAL mode), and the frozen start script
unpacks it into Android's `/system` after the HDD unlocks.

Rules:
- Never use a file name the start script copies afterwards (a test checks this).
- Never duplicate something the frozen start script already does (one source of truth).
- Empty is fine: with no files the archive ships unchanged.
- Nothing experimental: no CEC/ICC drivers or test tools here until proven on the console (a test checks this).
  Proven tools ship as static binaries built only by `scripts/atv-runtime-tools-build.sh` (its SHIPPED list):
  `atv-wlanbt-power` and `atv-hci` (Bluetooth, proven on b299).
- Boot order is strict: steps that must finish before the next one, or before the framework starts, run
  with `exec_start` from one ordered list (`atv-bt-power.rc`). No heal or fallback services.
- Nothing before the first frame may cost more boot time than it must: the frozen start script reboots
  when Android shows no frame 45 s after graphics start (b301). `scripts/atv-boot-timing.sh LOGDIR` shows
  the margin; `atv-console` keeps slow HDMI console drawing out of it.
- Every script logs through `system/bin/atv-log` (the one format; single messages also reach the kernel
  log, so they survive a failed boot; `stdio_to_kmsg` goes to /dev/null on this build), never fails, is bounded, and has a `persist.atv.*` kill switch; candidates wait in `../hdd-overlay-staging/` (its README says when they move here).
