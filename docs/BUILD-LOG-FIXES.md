# Build log errors → fixes (this fork)

| Log symptom | Cause | Fix |
|-------------|--------|-----|
| `debconf: delaying package configuration, since apt-utils is not installed` | Plain `ubuntu:24.04` container | `bash scripts/macos-docker-ubuntu-build-image.sh` → `android-tv-build:24.04-v4` |
| `AssertionError: PS4_13_52` | Strict kexec SHA pin vs gcc 13 blobs | Updated pin in `build-kexec.py` / `build-payload.py`; warnings only unless `ATV_KEXEC_STRICT_CONFIRMED=1` |
| `No usable version of libssl was found` / PkgTool `SIGABRT` | .NET PkgTool needs **libssl 1.1** on Ubuntu 24.04 | Baked into **v4** image + `android-tv-install-libssl11-docker.sh` fallback |
| `mkdir /work/build: file exists` (Docker) | `build/` was a **symlink** to ps4-linux-pro | `android-tv-link-linux-pro-shared.sh` now links only `build/android-tv-*` subdirs |
| `fatal: detected dubious ownership` | `/Users/Shared` ownership | `export PATH="$REPO/tools/bin:$PATH"` then `git status` |
| `apic.h:341 struct msi_msg` / `calibrate.c` parens | Kernel gaps on crashniels | Patch `0002f` (auto on fast path if missing) |
| `bpcie_init_usb` / `icc_reboot` / `sc_devfn` unused | WIP crashniels southbridge | Patch `0002h` (`drivers/ps4` ccflags) |
| `ps4_bridge` missing prototypes | v60 helpers without header | Patch `0002h` (`CFLAGS_ps4_bridge.o`) |
| `.config: override: reassigning to symbol CMDLINE_BOOL` | Fragment duplicated kconfig keys | Merge in `android-tv-kernel-baikal-build.sh` (no duplicate BOOL) |
| `ld: linux_thunk.o: missing .note.GNU-stack` | Assembly note missing | `linux_thunk.S` + `-Wa,--noexecstack` / `-Wl,--no-warn-rwx-segments` for kexec |
| `ld: RWX permissions` on kexec/boot-payload | Intentional PIE loaders | Harmless; linker warned suppressed where supported |

Re-run after image rebuild:

```bash
cd /Users/Shared/dev/ps4-android-tv-pro
bash scripts/android-tv-link-linux-pro-shared.sh
bash scripts/macos-docker-ubuntu-build-image.sh
ATV_KEXEC_FORCE=1 bash scripts/android-tv-build-live.sh release   # once, refresh kexec headers
```