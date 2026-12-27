# HDD overlay staging (not shipped)

Files here are candidates for `../hdd-overlay/`. `scripts/atv-hdd-overlay.py` never
reads this folder, so nothing here reaches a PKG. A file moves into the overlay
(`git mv`, same relative path) when one of these holds:

1. it has been proven on the console over adb (`bash scripts/atv-overlay-stage-test.sh`,
   the one procedure), or
2. no Android session is available to prove it, and it is bounded (no endless
   loop), never fails (`exit 0`), logs through `atv-log`, has a `persist.atv.*`
   kill switch, and has unit tests. Its proof is then the first boot of the build
   that ships it (`atv-overlay-stage-test.sh shipped`).

Either way the result goes into docs/BAIKAL-BOOT-EXPERIMENT-LOG.md. Overlay files
run after `/init`, so they cannot affect whether Linux boots; boot files are
guarded separately (`scripts/atv-build-k1.sh`, `ATV_BOOT_EXPERIMENT=1`).

Current candidates (2026-12-27):
- `system/bin/atv-dns-autofix.sh` + `system/etc/init/atv-dns-autofix.rc`: use dns.google (DNS-over-TLS) when the user never set Private DNS and port 853 answers; undoes its own setting on networks that block 853.

Shipped in b299 under rule 2 (proof on its first boot): `atv-log`, the atv-log
`atv-wifi-handoff.sh`, `atv-boot-report`, `atv-wifi-powersave` (and `atv-bt-heal`,
replaced in b301 by `atv-bt-power`, which was proven live on b299 before shipping).
