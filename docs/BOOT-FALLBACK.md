# Boot fallback ladder (Baikal / Pro)

When Linux never writes `bootstrap.log` / `progress.log` after handoff, the next launch advances **`boot/boot-profile.txt`** (0 … 5). Each profile tries a different **kexec VRAM map** and **kernel cmdline**. Within one launch, if `kexec_load` fails, the payload retries alternate VRAM sizes before giving up.

| Profile | VRAM (then fallbacks) | Cmdline |
|--------|------------------------|---------|
| 0 | **`vram.txt` first** (then 4096 / 2048) | `bootargs.txt` (package) — b227+ honors file even when &lt;4096 |
| 1 | 4096, 2048, 3072 | Neocine-like (working PS4 Linux on Pro) |
| 2 | 4096, 3072, 2048 | Minimal `nomodeset` |
| 3 | 2048, 4096, 3072 | Neocine-like (Slim-style map) |
| 4 | 3072, 4096, 2048 | Ultra-short |
| 5 | 4096, 2048 | Embedded diag + UART |

Successful Linux boot (logs newer than previous handoff) resets profile **0**.

Launcher logs: `Boot profile N: …` in `logs/launcher.log`. Linux cmdline includes `androidtv.boot_profile=N`.

Source: `boot-profile-data.h`, `boot-profile-payload.h`, `boot-profile-launcher.h`, `boot-payload.c`, `boot-stage.c`.

## Handoff fallbacks (b150+)

After Linux is prepared (stage 7), the launcher **always** sets `released` even if `installer_ui_close()` fails (retries first). Countdown is **5 s** ( **2 s** after a silent handoff retry). The payload waits up to **180 s** for `released`; on timeout it **still runs `BOOT_ARM`** (logged as `cancel_rc=-113`). `BOOT_ARM` and the final `kill(1)` are retried a few times. On **Baikal**, a kernel CRC mismatch on the final query is logged but does not cancel an otherwise armed image (`cancel_rc=-106`).