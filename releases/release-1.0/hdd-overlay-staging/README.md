# HDD overlay staging (not shipped)

Files here are candidates for `../hdd-overlay/`. `scripts/atv-hdd-overlay.py` never
reads this folder, so nothing here reaches a PKG. A file moves into the overlay
(`git mv`, same relative path) only after it has been proven on the console over
adb (`bash scripts/atv-overlay-stage-test.sh`, the one procedure), with the result noted in docs/BAIKAL-BOOT-EXPERIMENT-LOG.md. The overlay rule
"Nothing experimental" applies; this folder is how to keep to it.

Current candidates (2026-12-27, to prove on b297):
- `system/bin/atv-log`: the one logger for overlay scripts (unified format, stdout + logcat).
- `system/bin/atv-wifi-handoff.sh`: the shipped script, switched to atv-log.
- `system/bin/atv-bt-recover.sh` + `system/etc/init/atv-bt-recover.rc`: switch Bluetooth on once hci0 finished setup (avoids the 90-minute retry).
- `system/bin/atv-boot-report.sh` + `system/etc/init/atv-boot-report.rc`: save the kernel's Bluetooth/Wi-Fi boot lines to logcat before audit messages push them out.
- `system/bin/atv-dns-autofix.sh` + `system/etc/init/atv-dns-autofix.rc`: use dns.google (DNS-over-TLS) when the user never set Private DNS and port 853 answers; undoes its own setting on networks that block 853.
