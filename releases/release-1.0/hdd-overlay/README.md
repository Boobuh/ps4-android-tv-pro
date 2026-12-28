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
  `atv-wlanbt-power` and `atv-hci` (Bluetooth, proven on b299). Shared libraries for Android processes
  (tools named `lib*`) go to `system/lib64/`, mode 0644: `libbt-vendor.so` (b309, the Bluetooth HAL's
  vendor library with the pairing gate and sniff off; proven live 2026-12-28). A library here must never
  replace a base file: the linker searches `/system/lib64` before `/vendor/lib64`, so the same name
  there wins over the base file (the base library stays at `/vendor/lib64`).
- Boot order is strict: steps that must finish before the next one, or before the framework starts, run
  with `exec_start` from one ordered list (`atv-bt-power.rc`). No heal or fallback services.
- Nothing before the first frame may cost more boot time than it must: the frozen start script reboots
  when Android shows no frame 45 s after graphics start (b301). `scripts/atv-boot-timing.sh LOGDIR` shows
  the margin (`scripts/atv-pull-boot-logs.sh` pulls the logs first); `atv-console` keeps slow HDMI
  console drawing out of it. `atv-boot-times` logs service start times on every boot; `atv-logbuf`
  keeps 4 MiB log buffers so boot-time errors survive.
- Every script logs through `system/bin/atv-log`, the one emitter (ported from ps4-linux-pro: `[date time]`
  or `[T+Ns]` stamp, `-w`/`-e` levels, no empty lines; kernel log + logcat + per-boot
  `/data/misc/atv/boot.log`, so lines survive a failed boot; `stdio_to_kmsg` goes to /dev/null on this
  build). Every service runs as `/system/bin/sh /system/bin/atv-run NAME`: stray output becomes
  warnings and the step's result line (ok / failed / signal, seconds) is logged. From atv-console until the
  boot animation, `atv-kmsg` keeps the raw console quiet and draws the error-level kernel lines through the
  same emitter (`atv-log -k`); warning- and error-level lines, the earlier ones still in the kernel buffer
  first, also go to boot.log (b308). Overlay scripts are tested under dash, which, like Android's mksh, ends a
  script at a special builtin's error (b306/b307's relay died at a bare `shift`). Before post-fs-data the kernel and the frozen start script still draw raw
  (boot files: a separate boot experiment). Each script never fails, is bounded, and has a `persist.atv.*` kill switch; candidates wait in `../hdd-overlay-staging/` (its README says when they move here).
- `system/vendor/brtdtv/` (b307) holds PS4 copies of the base image's `tweaks.sh`, `tweaks2.sh` and `mount.sh`,
  which `/system/etc/init.sh bootcomplete` sources as root while init waits. They are sourced, not run:
  no `exit`, no shebang, one line each through `atv-log` (tag `atv-vendor`). Each file's header lists what was
  removed and why (the Bluetooth disable/enable, writeback ratios 80/50, cache drop, MTU, IGMP, thermal and MAC
  changes, USB mounting, read-ahead 512 KB); everything else stays as the image had it. `atv-storage` is the
  one place that sets writeback limits, read-ahead (128 KB on every block layer, b308) and the /data
  loop device's write cache (`write through`, b309: fsync no longer waits for the HDD, so Bluetooth's 5 s stack stop
  fits; `setprop persist.atv.dataflush 1` keeps the flushes).
