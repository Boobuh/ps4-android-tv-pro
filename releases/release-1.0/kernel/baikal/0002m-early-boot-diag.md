# Early boot diagnostics (not a git patch)

`printk` markers for Baikal bring-up are **injected in the build** by
`scripts/lib/atv-kernel-patch-flow.sh` (`atv_kernel_inject_early_boot_diag`).

Do not add a hand-edited `0002m-*.patch` here — line numbers drift after v60
slices and corrupt patches fail silently when marked `optional`.

Validate after edits:

```bash
bash scripts/android-tv-kernel-patches-validate.sh
```