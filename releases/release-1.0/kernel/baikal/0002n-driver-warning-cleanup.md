# 0002n — PS4 driver warning cleanup (inject)

Applied at kernel build time via `atv_kernel_inject_0002n_ps4_driver_warnings()` in
`scripts/lib/atv-kernel-patch-flow.sh` (after southbridge v60 slices, with the rest of
`atv_kernel_inject_ps4_post_initrd_hooks`).

## What it fixes

| Area | Fix |
|------|-----|
| `baikal.h` | Remove unused `sc_devfn` in `pci_pm_stop_all` |
| `ps4-apcie.c` | Drop unused `cfg` / `i, base`; remove dead `remove_uart` label |
| `ps4-apcie-icc.c` | `(void)off/on` in ICC reset helpers |
| `ps4-bpcie.c` | Strip unreachable post-`return` MSI mask/unmask bodies; `#if 0` unused compose/calc/get_subfunc; merge `remove_glue` cleanup path |
| `ps4-bpcie-icc.c` | Drop duplicate static `icc_reboot`; ICC reset `(void)off/on` |

Complements `0002f`, `0002i`, and `0002m` patches.

## Verify

```bash
bash scripts/android-tv-kernel-docker-run.sh /path/to.log
# Expect no gcc warnings under drivers/ps4/
```