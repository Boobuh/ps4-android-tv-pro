# shellcheck shell=bash
# Known Android TV log paths on GoldHEN FTP (under /user/app/ps4-android/).
PS4_ATV_LOG_ROOT="${PS4_ATV_LOG_ROOT:-user/app/ps4-android}"

# shellcheck disable=SC2034  # read by android-tv-console-pull-deep.sh
PS4_ATV_KNOWN_LOGS="$(cat <<'EOF'
launcher.log|logs/launcher.log|Every app open (Orbis prep)
kexec-prep.log|logs/kexec-prep.log|Pre-jump kexec diag (b154+, no UART)
kexec-e820.log|logs/kexec-e820.log|e820 map at handoff (b155+, FTP)
early-boot-scratch.log|logs/early-boot-scratch.log|ATV0–ATV6 soft-reboot scratch (b192+)
boot-path-check.log|logs/boot-path-check.log|Pre-load bzImage/initrd path gate (b207+)
in-app-preflight.log|logs/in-app-preflight.log|HDD/SFO/linux.elf/stamp/CRC checks (b212+)
boot-verify-crc.log|logs/boot-verify-crc.log|boot/ file size+CRC transcript (b212+)
pre-jump-summary.log|logs/pre-jump-summary.log|Orbis HDD snapshot at stage 7 (b208+; root write b213+)
boot-screen.log|logs/boot-screen.log|On-screen handoff text mirror (b213+)
handoff-armed.log|logs/handoff-armed.log|Stage 9 painted on HDMI before VideoOut close (b215+)
sfo-app-ver.txt|logs/sfo-app-ver.txt|Library APP_VER vs ATV_BUILD_ID (b206+)
pstore-last-boot.txt|logs/pstore-last-boot.txt|Prior kernel console from ramoops (b156+)
progress.log|logs/progress.log|Linux initramfs started
bootstrap.log|logs/bootstrap.log|Early init (cmdline snapshot)
kernel.log|logs/kernel.log|Full dmesg after init
kernel-tail.log|logs/kernel-tail.log|Filtered Baikal/amdgpu/ATV early boot
hardware.txt|logs/hardware.txt|GPU/southbridge detect in init
boot-profile.txt|logs/boot-profile.txt|Active profile mirror
android-stages.log|logs/android-stages.log|Android boot properties
android.log|logs/android.log|Android child supervisor
running.log|logs/running.log|Periodic while Android runs
display-ready.log|logs/display-ready.log|Display handover
display-watch.log|logs/display-watch.log|Display watch daemon
animation-display.log|logs/animation-display.log|SurfaceFlinger sample
quota-upgrade.log|logs/quota-upgrade.log|data.img quota setup
google-services.log|logs/google-services.log|GMS / Play services
setup.log|logs/setup.log|androidtv-ps4-start tee
EOF
)"