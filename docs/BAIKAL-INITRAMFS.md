# Baikal Pro — the Android initramfs

The early-userspace image the kernel runs as `rdinit=/init`, before Android. It brings up
devices, loads the `xt_quota2` module, captures first-boot diagnostics, opens the
encrypted user partition, mounts the Android system, and launches Android. On the PS4 it
is the **~10 MiB `initrd` block** the loader reserves (since b318, separately from the
~38.5 MiB kernel block — see [BAIKAL-PRO-KERNEL-BLOCKER.md](BAIKAL-PRO-KERNEL-BLOCKER.md)).

Shipped asset: `build/android-tv-assets/initramfs.cpio.xz` (xz-compressed cpio).

## FROZEN — do not change the bytes without an announced experiment

The shipping initramfs is **byte-identical to b294** and is deliberately frozen. Boot is
extremely delicate here: a *smaller* changed initramfs still died (b292/b293), so a size
that fits is **necessary but not sufficient** — the exact bytes matter.

The freeze is enforced in [`scripts/atv-boot-limits.env`](../scripts/atv-boot-limits.env),
the single source of truth for these constants:

| Constant | Value | Meaning |
|----------|-------|---------|
| `ATV_FROZEN_INITRD_SHA256` | `4d51e2c4195be5950f4670a65d50a96cd2ca6232702057b3558dbf37dd03863f` | the frozen image's sha256 |
| `ATV_FROZEN_INITRD_BYTES` | `10191400` | frozen image size |
| `ATV_FROZEN_INITRD_REF` | `build/known-good/b294/initramfs.cpio.xz` | the known-good copy |
| `ATV_LIMIT_INITRD_BYTES` | `10204968` | hard ceiling (slightly above the frozen size) |

`build-release.py` asserts the asset's sha256 equals `runtime-inputs.json`
`initramfs_sha256` (the same `4d51e2c4…`) unless an explicit escape hatch is set:

- `ATV_SKIP_INITRAMFS_REPACK=1` — loader/payload-only builds (b317/b318) reuse the frozen
  initramfs untouched; no repack, no change.
- `ATV_SKIP_INITRAMFS_PIN=1` / `ATV_INITRAMFS_PROBE=1` — only for a deliberate,
  **announced** initramfs experiment that intends to change the bytes.

Feature builds change **only the HDD overlay**, never the initramfs; an initramfs change is
a separate, announced boot experiment.

## What's inside `/init`

[`releases/release-1.0/runtime/init`](../releases/release-1.0/runtime/init) (busybox sh,
217 lines). Boot order, in sequence:

1. **No udev** — `DM_DISABLE_UDEV=1` (b274 hung in cryptsetup waiting on a udev cookie).
   `busybox --install`, mount `proc`/`sysfs`/`devtmpfs`/`devpts`/`tmpfs`.
2. **pstore capture** — copy `console-ramoops`/`pmsg-ramoops` from the *previous* boot to
   `/run/androidtv-ps4/pstore-last-boot.txt`.
3. **Early markers** — shout `init entry` to `/dev/kmsg` and to `tty0`/`tty1`/`console`
   so HDMI fbcon shows progress if amdgpu binds (b197). This is the `early boot OK` line.
4. **`xt_quota2.ko`** — `insmod /lib/modules/$(uname -r)/extra/xt_quota2.ko` (Android's
   netfilter quota; must match the kernel — see below).
5. **Diagnostics** — dump `uname`/`cmdline`/`meminfo`/`partitions`/`network`/`dmesg`/`pci`
   to `/run/androidtv-ps4/*.txt` (the basis of `bootstrap.log`).
6. **HDMI failsafe gate** — read `androidtv.hdmi_failsafe=` from cmdline; wait for
   `display-ready` (budget is tight — see the HDMI failsafe note in the kernel docs).
7. **Open user partition** — `cryptsetup open --type plain --cipher aes-xts-plain64` over
   the device-mapper block, probing a skip order; mount the Android system.
8. **Launch Android**, gated on `/run/androidtv-ps4/android-launched`.

## Provenance (how the bytes are made)

The frozen image is the **accepted BRTDTV base initramfs** plus the port's adaptations:

- **Base** — `BASE_SHA = b191d815dbbb322b4cedba7ffee89f10a25a8d3e66d2601fb4151bd9d3d52ecb`
  (`prepare-runtime.py`). Not interchangeable with an already-patched final image.
- **Adaptations** — `prepare-runtime.py` patches the base init, swaps the mesa/grallo
  marker (`mesa_sha256`), keeps native APKs **out** of the initramfs (they live on internal
  storage, keeping the image small), recompresses xz, and records `initramfs_sha256` +
  `initramfs_bytes` in the manifest.
- `/vendor/brtdtv` base scripts are sourced as root by `init.sh`/`bootcomplete`; some of
  those caused the Bluetooth kill / writeback stalls and were tweaked (b307) — see
  [BAIKAL-WHAT-WORKS.md](BAIKAL-WHAT-WORKS.md). Keep that in mind when touching early
  userspace.

Pinned hashes live in `releases/release-1.0/runtime-inputs.json`:
`base_initramfs_sha256`, `parent_initramfs_sha256`, `initramfs_sha256` (shipped),
`initramfs_bytes` 10191400, `expanded_bytes` ~28142292.

## Rebuilding / editing (only for an announced experiment)

The inspectable text lives under `releases/release-1.0/runtime/` (`init`, `lib`, `opt`,
`usr`, `manifest.json`). To edit:

```sh
# 1. refresh the editable snapshot from the pinned archive
python3 releases/release-1.0/export-runtime-source.py \
  --initramfs build/android-tv-assets/initramfs.cpio.xz

# 2. edit releases/release-1.0/runtime/... then repack
#    Linux:
python3 releases/release-1.0/repack-runtime.py \
  --assets build/extracted/uroot/assets --output build/runtime/assets
#    macOS (cpio/xz parity in Docker):
bash scripts/android-tv-repack-initramfs-docker.sh
```

`repack-runtime.py` verifies the input initramfs matches `runtime-inputs.json` before it
will repack, syntax-checks the shell scripts, compiles `power/android-supervisor.c`, and
updates the manifest. Related helpers: `android-tv-repack-initramfs.sh`,
`android-tv-build-probe-initramfs.sh` (stripped probe image), `atv-initramfs-drop.py`
(size experiments), `android-tv-restore-full-initramfs.sh`.

After any change: **re-pin** `runtime-inputs.json` and `scripts/atv-boot-limits.env`, bump
the build stamp **only when told**, and A/B against the frozen b294 image from a clean cold
state. One change per build.

## `xt_quota2` must match the kernel

The module source is `releases/release-1.0/kernel/baikal/xt_quota2/{xt_quota2.c,.h}`. It is
built against the shipping kernel and loaded by `/init`. **Changing the kernel (e.g. the
b319 `init_size` shrink) requires rebuilding `xt_quota2.ko` for that kernel's `uname -r`**,
or the `insmod` in step 4 fails (`Android quota2 module failed to load`). The neocine build
enables `NETFILTER_XT_MATCH_QUOTA2` and mounts the module tree into the image.

## Relationship to the code-12 blocker

Since b318 the loader reserves the initramfs as its **own** 2 MiB-aligned block (~10 MiB),
decoupled from the kernel block. The initramfs size therefore matters for the *initrd*
reservation but is **not** the binding constraint for code 12 — the 38.5 MiB kernel
`init_size` block is. See [BAIKAL-PRO-KERNEL-BLOCKER.md](BAIKAL-PRO-KERNEL-BLOCKER.md).
