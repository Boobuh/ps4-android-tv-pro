# Graph Report - ps4-android-tv-pro  (2026-12-30)

## Corpus Check
- 290 files · ~238,120 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 144 file(s) not represented in the graph (top: .patch 55, .rc 36, (none) 12)
- WARNING: 144 of 532 files seen (27%) have no supported extractor and are missing from this graph entirely. It may look complete while representing only part of the codebase.

## Summary
- 1935 nodes · 3939 edges · 160 communities (89 shown, 71 thin omitted)
- Extraction: 92% EXTRACTED · 8% INFERRED · 0% AMBIGUOUS · INFERRED: 316 edges (avg confidence: 0.79)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `5d7a7089`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- install-prebuilt.c
- atv-kernel-patch-flow.sh
- test_baikal_rules.py
- boot-payload.c
- test_atv_lib_kexec.py
- kexec.c
- repo-path.sh
- test_atv_lib_misc.py
- linux_boot.c
- text_files
- init.sh
- x86.h
- atv_launch_with_progress
- subprocess
- atv-pad-audio.c
- psx_mts_net.c
- _run_guard
- firmware.c
- installer-ui.c
- ConnectivityKeeper.java
- build-pro-branding.py
- acpi.c
- android-tv-kernel-baikal-build.sh script
- xt_quota2.c
- docker-env.sh
- build-menu-assets.py
- String
- attributes
- repack-runtime.py
- libbt-vendor.c
- android-supervisor.c
- build-id.h
- kernel.c
- android-tv-build-live.sh
- atv-cec-remote.c
- types.h
- re
- atv-kernel-timing.sh
- Dump.java
- test_kexec_relocation.py
- runtime/init
- atv-boot-profile.sh
- boot-install-verify.c
- boot-profile-launcher.h
- atv-cec-remote.c
- test_tv_shims_and_graph.py
- android-tv-upload-pkg.sh
- autoboot.sh
- atv-kernel-crashniels-tree.sh
- hashlib
- android-tv-docker-release.sh script
- docker-incontainer-bootstrap.sh
- atv_wifi_stainfo.c
- b281: ANDROID TV BOOTS — Spotify playing over Ethernet
- android-tv-kernel-neocine-android-build.sh
- android-tv-console-pull-deep.sh
- build-release.py
- android-tv-kernel-patches-validate.sh
- atv_kernel_inject_b165_kexec_decompress
- github
- androidtv-ps4/device-name.sh
- atv_kernel_inject_b171_kexec_skip_console_init
- android-tv-install-libssl11-docker.sh
- android-tv-prepare-build.sh
- Release v1.0.0 published (b295 PKG, split parts)
- docker-debian-image.sh
- macos-install-docker-cli.sh
- build.sh
- fetch-icons.sh
- controller-home.sh
- resolution.sh
- runtime-source/device-name.sh
- android-tv-build-linux-elf.sh
- _run_storage
- android-tv-console-bust-boot-cache.sh
- android-tv-console-pull-screenshots.sh
- android-tv-console-set-boot-profile.sh
- android-tv-console-verify.sh
- android-tv-console-verify-boot.sh
- android-tv-console-wipe-install.sh
- android-tv-download-pkg.sh
- android-tv-encode-snd0.sh
- android-tv-extract-linux-elf.sh
- android-tv-fetch-assets.sh
- android-tv-fetch-at9-tool.sh
- android-tv-full-baikal-release.sh
- android-tv-kernel-verify-bzImage.sh
- android-tv-link-linux-pro-shared.sh
- android-tv-watch-build.sh
- fix-shared-permissions.sh
- github-publish-boobuh-repo.sh
- macos-docker-debian-build-image.sh
- build-payload.py
- test_installer.c
- atv-audio-out.sh
- atv-net-tune.sh
- b288: repacked initramfs (+176 B) breaks boot even with 15-char stamp
- ensure_payload_crcs
- _flag
- atv-storage.sh
- android-tv-payload-only-rebuild.sh script
- Rule: initramfs = frozen boot code; Android runtime belongs on the HDD (T23)
- _limits
- test_handoff_countdown_stays_12_8
- atv-bt-power.sh
- _run_atv_log
- atv-bt-status.sh
- atv-lint.sh
- atv-console.sh
- b280: BEST SUCCESS — HDMI Linux logs then Android boot animation
- atv-net-status.sh
- _run_audio_out
- test_boot_timing_reports_the_failsafe_margin
- atv-dns-autofix.sh
- atv-audio-loopback.sh
- atv-boot-times.sh
- atv-kmsg.sh
- atv-logbuf.sh
- atv-wifi-powersave.sh
- android-tv-extract-native-libs.sh
- atv-overlay-stage-test.sh
- atv-remote.sh
- _bt_components
- atv-boot-contract.sh
- goldhen-screenshot-pull.sh
- _shipped_text_files
- atv-boot-report.sh
- mount.sh
- tweaks.sh
- tweaks2.sh
- atv-google-check.sh
- atv-runtime-tools-build.sh
- test_secret_scan_flags_home_paths_but_not_android_user_dirs
- Wi-Fi in Android via atv_wifi_netns overlay (b296)
- atv-mem-tune.sh
- atv-stay-awake.sh
- atv-ui-tune.sh
- atv-game-perf.sh
- atv-usb-storage.sh
- atv-audio-boot.sh
- test_audio_boot_applies_or_skips_by_the_saved_choice_and_kill_switch
- atv-block-ota.sh
- atv-cpu-online.sh
- atv-gpu-perf.sh
- atv-build-reboot-payload.sh
- graph-add-discoveries.py
- loff_t
- atv-thermal-log.sh

## God Nodes (most connected - your core abstractions)
1. `atv_kernel_assert_baikal_policy()` - 45 edges
2. `atv_kernel_inject_b163_kexec_arena()` - 36 edges
3. `atv_launch_with_progress()` - 26 edges
4. `strcmp()` - 26 edges
5. `android-tv-kernel-baikal-build.sh script` - 25 edges
6. `sys_kexec()` - 24 edges
7. `write()` - 23 edges
8. `text_files` - 23 edges
9. `do_init()` - 21 edges
10. `install_or_boot()` - 21 edges

## Surprising Connections (you probably didn't know these)
- `kernel_resolve()` --calls--> `strcmp()`  [INFERRED]
  releases/release-1.0/loader-source/linux/ps4-kexec-common/kernel.c → releases/release-1.0/loader-source/linux/ps4-kexec-common/string.h
- `mts_init()` --calls--> `strcmp()`  [INFERRED]
  releases/release-1.0/kernel/baikal/psx_mts_net.c → releases/release-1.0/loader-source/linux/ps4-kexec-common/string.h
- `atv_launch_with_progress()` --calls--> `atv_send_payload()`  [INFERRED]
  releases/release-1.0/source/boot-stage.c → releases/release-1.0/source/payload-send.c
- `render()` --calls--> `atv_read_slide()`  [INFERRED]
  releases/release-1.0/source/installer-ui.c → releases/release-1.0/source/installer-slide.h
- `main()` --calls--> `sceSystemServiceLoadExec()`  [INFERRED]
  releases/release-1.0/source/install-prebuilt.c → releases/release-1.0/tests/stubs/orbis/SystemService.h

## Import Cycles
- None detected.

## Communities (160 total, 71 thin omitted)

### Community 0 - "install-prebuilt.c"
Cohesion: 0.17
Nodes (32): ps4_copy_image(), asset_id(), boot_failure(), clear_boot_verified(), commit_file(), compatible_installation(), component(), copy_file() (+24 more)

### Community 1 - "atv-kernel-patch-flow.sh"
Cohesion: 0.05
Nodes (81): atv_kernel_assert_baikal_policy(), atv_kernel_b162_early_path_present(), atv_kernel_initramfs_diag_present(), atv_kernel_inject_0002n_ps4_driver_warnings(), atv_kernel_inject_b162_early_boot_path(), atv_kernel_inject_b163_kexec_arena(), atv_kernel_inject_b166_kexec_decompress_harden(), atv_kernel_inject_b167_kexec_kaslr_off() (+73 more)

### Community 2 - "test_baikal_rules.py"
Cohesion: 0.03
Nodes (9): _bootargs_54(), _progress(), _run_hid_policy(), test_android_pro_54_keeps_edid_firmware(), test_android_pro_54_profile_contract_matches_bootargs(), test_hid_policy_kill_switch_and_idempotence(), test_hid_policy_puts_every_pad_on_hid_generic(), test_upload_progress_prints_percent_until_the_file_is_complete() (+1 more)

### Community 3 - "boot-payload.c"
Cohesion: 0.09
Nodes (36): atv_hdd_write_body(), hci_socket(), trim(), write(), writev(), append_tag(), clock_us(), copybytes() (+28 more)

### Community 4 - "test_atv_lib_kexec.py"
Cohesion: 0.13
Nodes (27): build_kexec_manifest(), fw_code_from_define(), kexec_confirmed_check(), loader_source_fingerprint(), parse_magic_defines(), per_fw_cache_hit(), render_kexec_images_h(), try_kexec_cache() (+19 more)

### Community 5 - "kexec.c"
Cohesion: 0.10
Nodes (27): Boot screen shows raw kernel printk early, then our >>> relay (two sources), atv_boot_layout(), atv_boot_layout_low_initrd(), atv_valid_header(), atv_valid_range(), kernel_alloc_contig(), kernel_alloc_contig_in(), kernel_free_all_contig() (+19 more)

### Community 6 - "repo-path.sh"
Cohesion: 0.07
Nodes (31): cell_bits(), cell_name(), matrix_get(), matrix_mark(), read_active_cell(), set_cell(), android-tv-baikal-quiesce-cell.sh script, show_status() (+23 more)

### Community 7 - "test_atv_lib_misc.py"
Cohesion: 0.08
Nodes (20): _deps_git_head(), kernel_patch_fingerprint(), safe_name(), split_unified_patch(), write_patch_slices(), digest_bytes(), pick_compiler(), supervisor_cache_valid() (+12 more)

### Community 8 - "linux_boot.c"
Cohesion: 0.11
Nodes (22): atv_early_scratch_set(), curcpu(), atv_e820_region_is_ram(), atv_format_e820_map(), atv_u32_dec(), atv_u64_hex(), baikal_gpu_configure_vram_only(), baikal_gpu_sdma_halt_reset() (+14 more)

### Community 9 - "text_files"
Cohesion: 0.06
Nodes (32): binary_helpers, opt/androidtv-ps4/AtvConnectivity.apk, opt/androidtv-ps4/binder-devices, opt/androidtv-ps4/composer, opt/androidtv-ps4/gralloc-gbm-yv12-stride.so, usr/sbin/android-supervisor, usr/sbin/androidtv-display-ready, initramfs_bytes (+24 more)

### Community 10 - "init.sh"
Cohesion: 0.15
Nodes (32): create_pointercal(), do_bootcomplete(), do_init(), do_netconsole(), init_cpu_governor(), init_egl(), init_hal_audio(), init_hal_audio_bootcomplete() (+24 more)

### Community 11 - "x86.h"
Cohesion: 0.15
Nodes (26): kernel_hook_install(), kernel_init(), kernel_syscall_install(), kexec_init(), setup_mtrr(), cr0_read(), cr0_write(), cr3_read() (+18 more)

### Community 12 - "atv_launch_with_progress"
Cohesion: 0.09
Nodes (36): ps4_as_root(), strlen(), atv_hdd_ensure_logs_dir(), atv_hdd_mkdir(), atv_hdd_write_file(), atv_hdd_write_text(), atv_write_root_log(), acknowledge_handoff_release() (+28 more)

### Community 13 - "subprocess"
Cohesion: 0.05
Nodes (19): url(), run(), run(), test_boot_times_report_how_long_init_sh_held_init(), test_bt_status_timeline_from_the_logs(), test_kmsg_relay_formats_only_new_error_lines(), test_native_libs_tool_validates_input_and_keeps_android_ownership(), test_overlay_shell_tests_run_under_an_android_like_shell() (+11 more)

### Community 14 - "atv-pad-audio.c"
Cohesion: 0.09
Nodes (44): add_ns(), alsa_close(), alsa_open(), alsa_read(), alsa_write(), cmd_mic(), cmd_pad(), cmd_probe() (+36 more)

### Community 15 - "psx_mts_net.c"
Cohesion: 0.05
Nodes (43): mts_extent_overlap(), mts_extent_valid(), mts_idle_mask_matches(), mts_next(), mts_rx_classify(), mts_rx_ready(), mts_tx_complete(), mts_tx_idle() (+35 more)

### Community 16 - "_run_guard"
Cohesion: 0.24
Nodes (11): _fake_root(), _run_guard(), _run_size_guard(), _size_guard_src(), test_guard_accepts_15_char_stamp(), test_guard_rejects_bad_app_ver(), test_guard_rejects_bad_stamps(), test_initramfs_ceiling() (+3 more)

### Community 17 - "firmware.c"
Cohesion: 0.18
Nodes (20): crc32(), copy_eap_hdd_key(), copy_edid(), copy_firmware(), copy_gfx_firmware(), copy_rlc_firmware(), copy_sdma_firmware(), cpio_hdr() (+12 more)

### Community 18 - "installer-ui.c"
Cohesion: 0.19
Nodes (18): draw_wrapped(), fit_words(), installer_ui_boot_error(), installer_ui_boot_refresh(), installer_ui_boot_status(), installer_ui_close(), installer_ui_failed(), installer_ui_init() (+10 more)

### Community 19 - "ConnectivityKeeper.java"
Cohesion: 0.14
Nodes (3): ConnectivityKeeper, ConnectivityManager.NetworkCallback, StartReceiver

### Community 20 - "build-pro-branding.py"
Cohesion: 0.11
Nodes (15): Splash/icon PS4 Pro lockup: ghost + clipped Pro box fixed, build_mark_from_example(), _cut_white_logo(), ensure_slide_pristine(), _erase_logo_pixels(), main(), _pad_rgba(), replace_logo() (+7 more)

### Community 21 - "acpi.c"
Cohesion: 0.27
Nodes (7): build_ivrs(), disableMSI(), fix_acpi_tables(), main(), msi_mask(), rsdp_checksum(), table_checksum()

### Community 22 - "android-tv-kernel-baikal-build.sh script"
Cohesion: 0.15
Nodes (26): b272: 6.15 + 0002r EMC calibrate skip = No, acpi_osl_ps4_irq(), apply_baikal_calibrate_parity(), apply_baikal_southbridge_v60_msi(), apply_crashniels_warning_fixes(), apply_crashniels_warning_fixes_fast(), apply_ps4_bridge_v60_crashniels(), apply_v60_slices() (+18 more)

### Community 23 - "xt_quota2.c"
Cohesion: 0.11
Nodes (5): q2_get_counter(), q2_new_counter(), quota2_log(), quota_mt2(), quota_mt2_check()

### Community 24 - "docker-env.sh"
Cohesion: 0.20
Nodes (12): android-tv-docker-pkg-only.sh script, android-tv-kernel-docker-run.sh script, android-tv-repack-initramfs-docker.sh script, atv_docker_extra_build_mounts(), atv_realpath(), atv-docker-volumes.sh script, docker-env.sh script, docker_buildx_lock_ok() (+4 more)

### Community 25 - "build-menu-assets.py"
Cohesion: 0.26
Nodes (10): build_snd0(), encode_snd0_at9(), ensure_launch_pic0(), ensure_wallpaper_pic1(), main(), render_canon_ffmpeg(), render_midi_to_wav(), sha256_file() (+2 more)

### Community 26 - "String"
Cohesion: 0.22
Nodes (8): Foundation, analyzeLauncher(), Cfg, .repoRoot, curl(), ftpList(), ftpSize(), pull()

### Community 27 - "attributes"
Cohesion: 0.12
Nodes (15): description, label, options, placeholder, value, body, attributes, id (+7 more)

### Community 28 - "repack-runtime.py"
Cohesion: 0.31
Nodes (6): build_android_supervisor(), build_display_ready(), digest(), find_cc(), main(), main()

### Community 29 - "libbt-vendor.c"
Cohesion: 0.14
Nodes (29): after_read(), at(), before_send(), cmd_bit(), evt_bit(), features_recv(), gate_attach(), gate_detach() (+21 more)

### Community 30 - "android-supervisor.c"
Cohesion: 0.24
Nodes (8): strcmp(), action_for_status(), main(), perform_power(), unmount_bundled_apps(), unmount_path(), write_state(), package_stamp_matches_embedded()

### Community 31 - "build-id.h"
Cohesion: 0.21
Nodes (11): b283-b286 did not boot — build stamp >15 chars grew the boot payload, b287: 15-char stamp boots — first known-good build from this account, b316 relocation audited sound; locked in with regression tests (b317), Bluetooth: mwifiex card reset does not cut power; needs loader wlanbt reset, Rule: ATV_BUILD_ID exactly 15 chars (payload length sensitive), Rule: every file and every change matters (A/B vs b281), Unit tests encode the Baikal rules (60 tests), PYTHONPATH (+3 more)

### Community 32 - "kernel.c"
Cohesion: 0.19
Nodes (9): b318 active-reclaim 'clean it first' written but DORMANT (blocked on kernel offset / FreeBSD-9 symbol), elf_get_dyn(), elf_parse_dyn(), find_kern_ehdr(), kernel_remap(), kernel_resolve(), patch_pmap_check(), resolve_symbols() (+1 more)

### Community 33 - "android-tv-build-live.sh"
Cohesion: 0.18
Nodes (18): Pre-ship checklist: stamp, payload size, byte-diff all artifacts, one change, Tool: atv-diff-vs-known-good.sh (pre-ship byte-diff vs last booting build), atv_build_stamp_guard(), atv_size_ceiling_guard(), run_kernel(), run_release(), run_upload(), android-tv-build-live.sh script (+10 more)

### Community 34 - "atv-cec-remote.c"
Cohesion: 0.26
Nodes (10): CEC: TV traffic reaches the bridge, EMC drains the FIFO, linux-pro ps4-cec soft-NACK self-deadlocks the CEC core, cec_open(), cec_setup(), emit(), log_line(), main(), mark_dirty() (+2 more)

### Community 36 - "re"
Cohesion: 0.10
Nodes (21): _define(), _launcher_sources(), test_app_ver_is_5_chars(), test_audio_boot_applies_the_saved_choice_once_at_boot_completed(), test_audio_out_is_the_one_place_that_sets_hal_audio_out(), test_build_id_is_exactly_15_chars(), test_every_overlay_script_is_bounded_never_fails_and_has_a_kill_switch(), test_every_overlay_step_runs_through_atv_run() (+13 more)

### Community 37 - "atv-kernel-timing.sh"
Cohesion: 0.43
Nodes (5): android-tv-kernel-build-wait-hint.sh script, atv_kernel_timing_json(), atv_kernel_timing_record(), atv_kernel_timing_wait_hint(), atv-kernel-timing.sh script

### Community 39 - "test_kexec_relocation.py"
Cohesion: 0.18
Nodes (5): _dest_hold_calls(), test_gather_dest_reserve_is_mnowait_only(), test_no_mwaitok_compaction_fallback_returns(), test_relocation_aligns_to_min_alignment_not_kernel_alignment(), test_relocation_shifts_whole_layout_by_one_nonnegative_shift()

### Community 40 - "runtime/init"
Cohesion: 0.15
Nodes (8): init skips amdgpu insmod when builtin, Android runtime/init HDD logging never proven on any kernel, b273: self power-off ~2 min, no logs, b274: FIRST SUCCESS — HDMI Linux text on Android stack, b275: HDD log hang fix (DM_DISABLE_UDEV + timeouts), ATV loader needs drm.edid_firmware=edid/my_edid.bin, grep /dev/kmsg never hits EOF — real b274/b275 hang, Next: pull b274 HDD logs, see Android userspace progress

### Community 41 - "atv-boot-profile.sh"
Cohesion: 0.30
Nodes (12): sync_assets(), android-tv-k1a-prepare-assets.sh script, atv_boot_profile_assert_clean(), atv_boot_profile_bootargs_src(), atv_boot_profile_contract(), atv_boot_profile_id(), atv_boot_profile_is_release(), atv_boot_profile_source() (+4 more)

### Community 42 - "boot-install-verify.c"
Cohesion: 0.19
Nodes (24): atv_boot_assets_verify(), atv_boot_path_preflight(), atv_buf_append(), atv_cap_section(), atv_hdd_only_paths_ok(), atv_in_app_checks_log_to_hdd(), atv_in_app_preflight(), atv_package_build_stamp_note() (+16 more)

### Community 43 - "boot-profile-launcher.h"
Cohesion: 0.18
Nodes (12): atv_boot_profile_read(), atv_boot_profile_read_path(), atv_boot_profile_sync_for_launch(), atv_boot_profile_write(), atv_log_newer_than(), atv_prev_launch_handoff_silent(), atv_prev_launch_linux_ok(), atv_prev_launch_linux_silent() (+4 more)

### Community 44 - "atv-cec-remote.c"
Cohesion: 0.08
Nodes (20): atv_blog_format(), atv_blog_u(), elapsed(), main(), record(), read_exact(), atv_read_slide(), atv_send_payload() (+12 more)

### Community 45 - "test_tv_shims_and_graph.py"
Cohesion: 0.19
Nodes (5): _load_graph_tool(), _targets(), test_graph_discoveries_merge_is_idempotent(), test_targets_packages_and_colours_valid(), test_targets_rows_have_five_tab_separated_fields()

### Community 46 - "android-tv-upload-pkg.sh"
Cohesion: 0.17
Nodes (12): PKG upload from running Android via root SSH, progress(), android-tv-upload-pkg.sh script, stop_progress(), num(), atv-boot-timing.sh script, atv-pull-boot-logs.sh script, ssh_() (+4 more)

### Community 47 - "autoboot.sh"
Cohesion: 0.27
Nodes (10): 6.15 xt_quota2.ko insmod aborts Android start on 5.4, crash_loop_break(), crash_loop_guard(), DM_DISABLE_UDEV, kernel_has_quota(), open_user(), PATH, property() (+2 more)

### Community 49 - "atv-kernel-crashniels-tree.sh"
Cohesion: 0.29
Nodes (10): atv_kernel_assert_build_root_ok(), atv_kernel_patch_fingerprint(), atv_kernel_stamp_matches(), atv_kernel_tree_bpcie_corrupt(), atv_kernel_tree_dirty(), atv_kernel_tree_ensure(), atv_kernel_tree_paths(), atv_kernel_tree_ps4_corrupt() (+2 more)

### Community 50 - "hashlib"
Cohesion: 0.11
Nodes (15): main(), digest(), prepare(), digest(), main(), pack(), prepare(), sha() (+7 more)

### Community 51 - "android-tv-docker-release.sh script"
Cohesion: 0.29
Nodes (7): append_bootarg(), android-tv-docker-release.sh script, android-tv-r2-sync-assets.sh script, atv_runtime_detect_probe_initramfs(), atv_runtime_manifest_text_files_preflight(), atv_runtime_preflight(), atv-runtime-preflight.sh script

### Community 52 - "docker-incontainer-bootstrap.sh"
Cohesion: 0.36
Nodes (8): DEBCONF_NONINTERACTIVE_SEEN, DEBIAN_FRONTEND, docker_apt_ensure(), _docker_apt_filter(), docker_apt_install(), _docker_apt_sink(), docker_apt_update(), docker-incontainer-bootstrap.sh script

### Community 53 - "atv_wifi_stainfo.c"
Cohesion: 0.29
Nodes (6): atv_add_tx_failed(), atv_dump_station(), atv_get_station(), atv_netdev_event(), atv_orig(), atv_patch()

### Community 54 - "b281: ANDROID TV BOOTS — Spotify playing over Ethernet"
Cohesion: 0.22
Nodes (8): b281: ANDROID TV BOOTS — Spotify playing over Ethernet, b281 known-good boot timeline (fbcon 13.18 s, /init 14.89 s, complete 175.9 s), Boot services atv_sshd/zram/orient (b283-b285) — reverted, Next goal: TV remote over HDMI-CEC (RX-only), Goal T17: fully utilise PS4 Pro capabilities, HDMI first: loader screen_info → simplefb on K1 (T22), Root over adb + dropbear SSH on Android TV, Wi-Fi (netns EOPNOTSUPP) and Bluetooth (module_cfg f1) verified broken on b281

### Community 55 - "android-tv-kernel-neocine-android-build.sh"
Cohesion: 0.14
Nodes (10): b276: Android init launch reached on 5.4 K1-0, b278: Android userspace runs; display blocked by sdma0 -110, docker run without -i drops heredoc build scripts, K1-0 kernel 5.4.247-neocine-1.1-mts-android built, K1-0 lacked DUMMY/MACVLAN and NF_CONNTRACK/NF_NAT, ANDROID_DATA, ANDROID_ROOT, PATH (+2 more)

### Community 56 - "android-tv-console-pull-deep.sh"
Cohesion: 0.36
Nodes (5): android-tv-console-check-all-logs.sh script, pull_listing_files(), pull_one(), android-tv-console-pull-deep.sh script, ps4-android-log-inventory.sh script

### Community 58 - "build-release.py"
Cohesion: 0.11
Nodes (6): digest(), link(), run(), flatten(), main(), patch()

### Community 60 - "android-tv-kernel-patches-validate.sh"
Cohesion: 0.40
Nodes (4): ATV_KERNEL_FAST, ATV_KERNEL_PATCHES_ONLY, android-tv-kernel-patches-validate.sh script, atv_kernel_lint_patch_files()

### Community 61 - "atv_kernel_inject_b165_kexec_decompress"
Cohesion: 0.40
Nodes (5): atv_kernel_inject_b165_init_mem_no_shrink(), atv_kernel_inject_b165_kexec_decompress(), atv_kernel_inject_ps4_kexec_subarch_relax(), atv_kernel_ps4_b165_init_mem_present(), atv_kernel_ps4_kexec_subarch_relax_present()

### Community 62 - "github"
Cohesion: 0.50
Nodes (3): github, PS4_ANDROID_TV_ENV, $HOME/.cursor/mcp-wrappers/ps4-github-mcp.sh

### Community 63 - "androidtv-ps4/device-name.sh"
Cohesion: 1.00
Nodes (3): ensure(), note(), device-name.sh script

### Community 64 - "atv_kernel_inject_b171_kexec_skip_console_init"
Cohesion: 0.50
Nodes (4): atv_kernel_inject_b171_kexec_skip_console_init(), atv_kernel_inject_b181_restore_decompress_console(), atv_kernel_ps4_b171_kexec_skip_console_init_present(), atv_kernel_ps4_b181_restore_decompress_console_present()

### Community 68 - "Release v1.0.0 published (b295 PKG, split parts)"
Cohesion: 0.29
Nodes (4): Release v1.0.0 published (b295 PKG, split parts), atv-build-k1.sh script, g(), atv-secret-scan.sh script

### Community 77 - "_run_storage"
Cohesion: 0.22
Nodes (13): _cache(), _ra(), _run_storage(), test_storage_after_boot_measures_iowait_read_only(), test_storage_after_boot_reports_read_ahead_and_changes_nothing(), test_storage_after_boot_reports_the_data_cache_and_changes_nothing(), test_storage_bounds_writeback_at_post_fs_data(), test_storage_data_flush_knob_keeps_the_flushes() (+5 more)

### Community 99 - "build-payload.py"
Cohesion: 0.24
Nodes (6): resolve_kexec_expected(), sha256_file(), run(), sha(), test_payload_resolve_kexec(), test_sha256_file()

### Community 101 - "atv-audio-out.sh"
Cohesion: 0.53
Nodes (9): apply_hdmi(), apply_pad(), card_num(), L(), router_running(), set_hal_out(), atv-audio-out.sh script, stop_router() (+1 more)

### Community 102 - "atv-net-tune.sh"
Cohesion: 0.80
Nodes (4): L(), set_val(), atv-net-tune.sh script, W()

### Community 103 - "b288: repacked initramfs (+176 B) breaks boot even with 15-char stamp"
Cohesion: 0.33
Nodes (7): b288: repacked initramfs (+176 B) breaks boot even with 15-char stamp, bootstrap_additions(), android-tv-repack-initramfs.sh script, atv_repack_ensure_cc_symlink(), atv_repack_ensure_tools(), atv_repack_have_cc(), atv-repack-prereqs.sh script

### Community 104 - "ensure_payload_crcs"
Cohesion: 0.47
Nodes (5): ensure_payload_crcs(), atv_baikal_no_earlycon_preflight(), atv_boot_inputs_sync_from_assets(), atv_payload_assets_preflight(), atv-payload-preflight.sh script

### Community 105 - "_flag"
Cohesion: 0.50
Nodes (4): _flag(), test_minimal_stock_baikal_loader_matches_b281(), test_stock_baikal_msi_step_is_plumbed_and_off(), test_wlanbt_reset_stays_off()

### Community 106 - "atv-storage.sh"
Cohesion: 0.46
Nodes (7): cpu(), dcache(), L(), now(), ra(), atv-storage.sh script, W()

### Community 107 - "android-tv-payload-only-rebuild.sh script"
Cohesion: 0.18
Nodes (8): run_payload(), ATV_RELEASE_INCREMENTAL, ATV_SKIP_INITRAMFS_REPACK, PATH, android-tv-fast-kernel-pkg.sh script, ATV_KEXEC_RELAX_CONFIRMED, android-tv-payload-only-rebuild.sh script, android-tv-sync-boot-inputs.sh script

### Community 108 - "Rule: initramfs = frozen boot code; Android runtime belongs on the HDD (T23)"
Cohesion: 0.26
Nodes (10): b289: this account's repack (smaller) boots — size ceiling or rc content?, b292/b293: smaller initramfs (10,192,032 B) dies; countdown ruled out, b294 boots: Model PS4 Pro Baikal (Sony), zram 1 GiB, fingerprint kept, b316 post-boot triage: logs unified, services OK, kernel noise benign, perf knobs absent, b316 relocation loader BOOTS Android (2 MiB align + no M_WAITOK), Console state after a messy soft reboot breaks boot (b296 try 1/2), Rule: initramfs = frozen boot code; Android runtime belongs on the HDD (T23), b290: initramfs size ceiling confirmed (boots <=10,204,968 B, dies >=10,205,144 B) (+2 more)

### Community 111 - "atv-bt-power.sh"
Cohesion: 0.60
Nodes (5): fw(), hci(), L(), radio(), atv-bt-power.sh script

### Community 113 - "_run_atv_log"
Cohesion: 0.33
Nodes (6): _run_atv_log(), test_atv_log_lines_reach_the_kernel_log_copies_of_dmesg_do_not(), test_atv_log_never_emits_empty_lines_and_falls_back_to_uptime_stamps(), test_atv_log_stdin_mode_logs_every_line(), test_atv_log_unified_format_to_stdout_and_logcat(), test_atv_log_writes_one_source_of_truth_file_per_boot()

### Community 114 - "atv-bt-status.sh"
Cohesion: 0.70
Nodes (4): dump(), L(), mask(), atv-bt-status.sh script

### Community 115 - "atv-lint.sh"
Cohesion: 0.60
Nodes (3): rf(), sc(), atv-lint.sh script

### Community 116 - "atv-console.sh"
Cohesion: 0.83
Nodes (3): L(), now(), atv-console.sh script

### Community 117 - "b280: BEST SUCCESS — HDMI Linux logs then Android boot animation"
Cohesion: 0.32
Nodes (6): b277: rebuilt K1-0 kernel dies before HDMI / before /init logging, b280: BEST SUCCESS — HDMI Linux logs then Android boot animation, DualSense shows Disconnected in BT UI and mic button dead; DS4 connects fine, L(), atv-hid-policy.sh script, W()

### Community 118 - "atv-net-status.sh"
Cohesion: 0.83
Nodes (3): def(), L(), atv-net-status.sh script

### Community 119 - "_run_audio_out"
Cohesion: 0.40
Nodes (5): _run_audio_out(), test_audio_out_is_idempotent_and_needs_the_loopback(), test_audio_out_kill_switch_forces_hdmi(), test_audio_out_picker_routes_hdmi_and_dualsense(), test_audio_out_runs_both_at_once()

### Community 120 - "test_boot_timing_reports_the_failsafe_margin"
Cohesion: 0.67
Nodes (4): test_boot_timing_reports_the_failsafe_margin(), test_boot_timing_spots_logs_left_over_from_an_earlier_boot(), _timing(), _timing_logs()

### Community 130 - "_bt_components"
Cohesion: 0.67
Nodes (3): _bt_components(), test_bt_components_lists_only_the_bluetooth_app(), test_bt_status_logs_component_changes_since_boot()

### Community 131 - "atv-boot-contract.sh"
Cohesion: 0.67
Nodes (5): ftp_get(), ftp_put(), manifest(), atv-boot-contract.sh script, sha()

### Community 133 - "_shipped_text_files"
Cohesion: 0.67
Nodes (3): _shipped_text_files(), test_nothing_shipped_deletes_data_img(), test_shipped_files_have_no_private_or_console_specific_values()

### Community 143 - "Wi-Fi in Android via atv_wifi_netns overlay (b296)"
Cohesion: 0.33
Nodes (4): Wi-Fi in Android via atv_wifi_netns overlay (b296), say(), atv-wifi-handoff.sh script, atv-runtime-modules-build.sh script

### Community 145 - "atv-mem-tune.sh"
Cohesion: 0.80
Nodes (4): L(), set_vm(), atv-mem-tune.sh script, W()

### Community 146 - "atv-stay-awake.sh"
Cohesion: 0.80
Nodes (4): L(), put(), atv-stay-awake.sh script, W()

### Community 147 - "atv-ui-tune.sh"
Cohesion: 0.80
Nodes (4): L(), put(), atv-ui-tune.sh script, W()

### Community 149 - "atv-usb-storage.sh"
Cohesion: 0.83
Nodes (3): L(), atv-usb-storage.sh script, W()

### Community 152 - "atv-block-ota.sh"
Cohesion: 0.83
Nodes (3): L(), atv-block-ota.sh script, W()

## Knowledge Gaps
- **27 isolated node(s):** `PATH`, `ANDROID_ROOT`, `ANDROID_DATA`, `DM_DISABLE_UDEV`, `PATH` (+22 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 481 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **71 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `android-tv-kernel-docker-run.sh script` connect `docker-env.sh` to `android-tv-build-live.sh`, `android-tv-kernel-patches-validate.sh`?**
  _High betweenness centrality (0.107) - this node is a cross-community bridge._
- **What connects `PATH`, `ANDROID_ROOT`, `ANDROID_DATA` to the rest of the system?**
  _27 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `atv-kernel-patch-flow.sh` be split into smaller, more focused modules?**
  _Cohesion score 0.054069938289744345 - nodes in this community are weakly interconnected._
- **Why does `android-tv-kernel-patches-validate.sh script` connect `android-tv-kernel-patches-validate.sh` to `docker-env.sh`?**
  _High betweenness centrality (0.103) - this node is a cross-community bridge._
- **Should `test_baikal_rules.py` be split into smaller, more focused modules?**
  _Cohesion score 0.028024606971975393 - nodes in this community are weakly interconnected._
- **Why does `b283-b286 did not boot — build stamp >15 chars grew the boot payload` connect `build-id.h` to `android-tv-build-live.sh`, `build-payload.py`, `b281: ANDROID TV BOOTS — Spotify playing over Ethernet`?**
  _High betweenness centrality (0.102) - this node is a cross-community bridge._
- **Should `boot-payload.c` be split into smaller, more focused modules?**
  _Cohesion score 0.0851063829787234 - nodes in this community are weakly interconnected._