# R2 neocine reference kit (quarantine)

Intentional **reference** path: known-good Baikal Linux (neocine 5.4) via ATV kexec → Arch/psxitarch. Proven HDMI with G2 `configure_vram` only (**b239**).

## Hard rule

R2 assets must **never** silently overwrite:

- `build/android-tv-assets/{bootargs.txt,vram.txt,bzImage-baikal,initramfs.cpio.xz}`
- `releases/release-1.0/kernel/baikal/{bootargs.baikal.txt,vram.baikal-pro.txt}`

Android releases use profile **`android-pro`** only (`boot-profile.android-pro.json`). Preflight **fails** the release if neocine / `my_edid` / vram≠4096 leaks in.

## Working copies

Keep R2 blobs under `tmp/` (not release sources), e.g.:

- `tmp/android-tv-r2-neocine-b239-keep/` — last working neocine set
- `tmp/baikal-frag-r2-b239/` — R2 bootargs/vram fragments

Opt-in only:

```bash
ATV_BOOT_PROFILE=r2 ATV_ALLOW_R2_REFERENCE=1 bash scripts/android-tv-r2-sync-assets.sh
```

Default `bash scripts/android-tv-build-live.sh release` always syncs + asserts **android-pro**.
