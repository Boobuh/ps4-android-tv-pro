# Graph Report - ps4-android-tv-pro  (2026-12-31)

## Corpus Check
- 290 files · ~254,135 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 145 file(s) not represented in the graph (top: .patch 55, .rc 36, (none) 13)
- WARNING: 145 of 533 files seen (27%) have no supported extractor and are missing from this graph entirely. It may look complete while representing only part of the codebase.

## Summary
- 1984 nodes · 4014 edges · 171 communities (89 shown, 82 thin omitted)
- Extraction: 92% EXTRACTED · 8% INFERRED · 0% AMBIGUOUS · INFERRED: 317 edges (avg confidence: 0.8)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `bdb76e78`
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
- strcmp
- build-id.h
- kernel.c
- android-tv-build-live.sh
- atv-cec-remote.c
- kexec.c
- re
- atv-build-live.sh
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
- androidtv-ps4-start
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
- pytest
- atv-audio-out.sh
- atv-net-tune.sh
- b288: repacked initramfs (+176 B) breaks boot even with 15-char stamp
- b274: FIRST SUCCESS — HDMI Linux text on Android stack
- _flag
- atv-storage.sh
- _loader_cflags
- Rule: initramfs = frozen boot code; Android runtime belongs on the HDD (T23)
- _limits
- test_handoff_countdown_stays_12_8
- atv-bt-power.sh
- build-slides.py
- atv-bt-status.sh
- atv-lint.sh
- atv-console.sh
- atv-hid-policy.sh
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
- test_b321_app_reserves_before_mapping_full_source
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
- test_b322_loader_initrd_addr_max_single_source
- test_b322_app_places_dmem_and_registers_for_baikal
- test_b323_reserve_image_only_page_align_nowait
- test_b326_high_ram_probe_to_hdd_low_placement_restored
- test_b327_baikal_pre_reserves_before_mapping_when_dmem_off
- test_b328_launcher_teardown_before_reserve_and_premap_probe
- test_b329_largest_free_block_sweep
- test_b322_dmem_closes_all_known_gaps
- test_b322_dmem_kernel_initrd_are_e820_ram_not_reserved
- test_b322_dmem_copies_to_low_not_runs_high
- test_b322_dmem_released_on_return_to_orbis

## God Nodes (most connected - your core abstractions)
1. `atv_kernel_assert_baikal_policy()` - 45 edges
2. `atv_kernel_inject_b163_kexec_arena()` - 36 edges
3. `sys_kexec()` - 26 edges
4. `atv_launch_with_progress()` - 26 edges
5. `strcmp()` - 26 edges
6. `android-tv-kernel-baikal-build.sh script` - 25 edges
7. `_main()` - 23 edges
8. `write()` - 23 edges
9. `text_files` - 23 edges
10. `install_or_boot()` - 21 edges

## Surprising Connections (you probably didn't know these)
- `test_parse_magic_defines_parses_ifdefs()` --calls--> `parse_magic_defines()`  [EXTRACTED]
  tests/unit/test_atv_lib_kexec.py → releases/release-1.0/atv_lib/kexec.py
- `_loader_cflags()` --calls--> `loader_cflags_from_build_id()`  [EXTRACTED]
  tests/unit/test_baikal_rules.py → releases/release-1.0/atv_lib/kexec.py
- `test_kexec_confirmed_match()` --calls--> `kexec_confirmed_check()`  [EXTRACTED]
  tests/unit/test_atv_lib_kexec.py → releases/release-1.0/atv_lib/kexec.py
- `test_kexec_confirmed_relaxed()` --calls--> `kexec_confirmed_check()`  [EXTRACTED]
  tests/unit/test_atv_lib_kexec.py → releases/release-1.0/atv_lib/kexec.py
- `test_kexec_confirmed_unknown_fw_skips()` --calls--> `kexec_confirmed_check()`  [EXTRACTED]
  tests/unit/test_atv_lib_kexec.py → releases/release-1.0/atv_lib/kexec.py

## Import Cycles
- None detected.

## Communities (171 total, 82 thin omitted)

### Community 0 - "install-prebuilt.c"
Cohesion: 0.16
Nodes (33): memcmp(), ps4_copy_image(), asset_id(), boot_failure(), clear_boot_verified(), commit_file(), compatible_installation(), component() (+25 more)

### Community 1 - "atv-kernel-patch-flow.sh"
Cohesion: 0.05
Nodes (81): atv_kernel_assert_baikal_policy(), atv_kernel_b162_early_path_present(), atv_kernel_initramfs_diag_present(), atv_kernel_inject_0002n_ps4_driver_warnings(), atv_kernel_inject_b162_early_boot_path(), atv_kernel_inject_b163_kexec_arena(), atv_kernel_inject_b166_kexec_decompress_harden(), atv_kernel_inject_b167_kexec_kaslr_off() (+73 more)

### Community 2 - "test_baikal_rules.py"
Cohesion: 0.03
Nodes (12): _bootargs_54(), _bt_components(), _progress(), _run_hid_policy(), test_android_pro_54_keeps_edid_firmware(), test_android_pro_54_profile_contract_matches_bootargs(), test_bt_components_lists_only_the_bluetooth_app(), test_bt_status_logs_component_changes_since_boot() (+4 more)

### Community 3 - "boot-payload.c"
Cohesion: 0.08
Nodes (39): atv_hdd_write_body(), hci_socket(), trim(), write(), writev(), append_tag(), clock_us(), copybytes() (+31 more)

### Community 4 - "test_atv_lib_kexec.py"
Cohesion: 0.12
Nodes (28): build_kexec_manifest(), fw_code_from_define(), kexec_confirmed_check(), loader_cflags_from_build_id(), loader_source_fingerprint(), parse_magic_defines(), per_fw_cache_hit(), render_kexec_images_h() (+20 more)

### Community 5 - "kexec.c"
Cohesion: 0.18
Nodes (17): atv_boot_layout(), atv_boot_layout_low_initrd(), atv_src_outside(), atv_valid_header(), atv_valid_range(), kernel_alloc_contig(), kernel_alloc_contig_in(), kernel_free_all_contig() (+9 more)

### Community 6 - "repo-path.sh"
Cohesion: 0.08
Nodes (28): cell_bits(), cell_name(), matrix_get(), matrix_mark(), read_active_cell(), set_cell(), android-tv-baikal-quiesce-cell.sh script, show_status() (+20 more)

### Community 7 - "test_atv_lib_misc.py"
Cohesion: 0.10
Nodes (16): _deps_git_head(), kernel_patch_fingerprint(), safe_name(), split_unified_patch(), write_patch_slices(), digest_bytes(), supervisor_cache_valid(), main() (+8 more)

### Community 8 - "linux_boot.c"
Cohesion: 0.12
Nodes (21): atv_early_scratch_set(), atv_e820_region_is_ram(), atv_format_e820_map(), atv_initrd_addr_max(), atv_load_is_high(), atv_u32_dec(), atv_u64_hex(), baikal_gpu_configure_vram_only() (+13 more)

### Community 9 - "text_files"
Cohesion: 0.06
Nodes (32): binary_helpers, opt/androidtv-ps4/AtvConnectivity.apk, opt/androidtv-ps4/binder-devices, opt/androidtv-ps4/composer, opt/androidtv-ps4/gralloc-gbm-yv12-stride.so, usr/sbin/android-supervisor, usr/sbin/androidtv-display-ready, initramfs_bytes (+24 more)

### Community 10 - "init.sh"
Cohesion: 0.15
Nodes (32): create_pointercal(), do_bootcomplete(), do_init(), do_netconsole(), init_cpu_governor(), init_egl(), init_hal_audio(), init_hal_audio_bootcomplete() (+24 more)

### Community 11 - "x86.h"
Cohesion: 0.11
Nodes (29): kernel_hook_install(), kernel_syscall_install(), atv_orbis_gpu_clear_dirty(), atv_orbis_gpu_halt_engines(), kexec_init(), setup_mtrr(), cpu_stop(), cr0_read() (+21 more)

### Community 12 - "atv_launch_with_progress"
Cohesion: 0.08
Nodes (38): ps4_as_root(), strlen(), atv_hdd_ensure_logs_dir(), atv_hdd_mkdir(), atv_hdd_write_file(), atv_hdd_write_text(), atv_write_root_log(), acknowledge_handoff_release() (+30 more)

### Community 13 - "subprocess"
Cohesion: 0.07
Nodes (15): run(), run(), test_boot_times_report_how_long_init_sh_held_init(), test_bt_status_timeline_from_the_logs(), test_kmsg_relay_formats_only_new_error_lines(), test_native_libs_tool_validates_input_and_keeps_android_ownership(), test_overlay_shell_tests_run_under_an_android_like_shell(), test_personal_scan_patterns_stay_local() (+7 more)

### Community 14 - "atv-pad-audio.c"
Cohesion: 0.09
Nodes (43): add_ns(), alsa_close(), alsa_open(), alsa_read(), alsa_write(), cmd_mic(), cmd_pad(), cmd_probe() (+35 more)

### Community 15 - "psx_mts_net.c"
Cohesion: 0.05
Nodes (43): mts_extent_overlap(), mts_extent_valid(), mts_idle_mask_matches(), mts_next(), mts_rx_classify(), mts_rx_ready(), mts_tx_complete(), mts_tx_idle() (+35 more)

### Community 16 - "_run_guard"
Cohesion: 0.24
Nodes (11): _fake_root(), _run_guard(), _run_size_guard(), _size_guard_src(), test_guard_accepts_15_char_stamp(), test_guard_rejects_bad_app_ver(), test_guard_rejects_bad_stamps(), test_initramfs_ceiling() (+3 more)

### Community 17 - "firmware.c"
Cohesion: 0.20
Nodes (20): crc32(), copy_eap_hdd_key(), copy_edid(), copy_firmware(), copy_gfx_firmware(), copy_rlc_firmware(), copy_sdma_firmware(), cpio_hdr() (+12 more)

### Community 18 - "installer-ui.c"
Cohesion: 0.16
Nodes (19): atv_read_slide(), draw_wrapped(), fit_words(), installer_ui_boot_error(), installer_ui_boot_refresh(), installer_ui_boot_status(), installer_ui_close(), installer_ui_failed() (+11 more)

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
Cohesion: 0.23
Nodes (10): Foundation, analyzeLauncher(), Cfg, .repoRoot, curl(), discoverFTP(), ftpList(), ftpSize() (+2 more)

### Community 27 - "attributes"
Cohesion: 0.12
Nodes (15): description, label, options, placeholder, value, body, attributes, id (+7 more)

### Community 28 - "repack-runtime.py"
Cohesion: 0.31
Nodes (6): build_android_supervisor(), build_display_ready(), digest(), find_cc(), main(), main()

### Community 29 - "libbt-vendor.c"
Cohesion: 0.14
Nodes (29): after_read(), at(), before_send(), cmd_bit(), evt_bit(), features_recv(), gate_attach(), gate_detach() (+21 more)

### Community 30 - "strcmp"
Cohesion: 0.09
Nodes (15): strcmp(), action_for_status(), main(), perform_power(), unmount_bundled_apps(), unmount_path(), write_state(), atv_blog_format() (+7 more)

### Community 31 - "build-id.h"
Cohesion: 0.21
Nodes (11): b283-b286 did not boot — build stamp >15 chars grew the boot payload, b287: 15-char stamp boots — first known-good build from this account, b316 relocation audited sound; locked in with regression tests (b317), Bluetooth: mwifiex card reset does not cut power; needs loader wlanbt reset, Rule: ATV_BUILD_ID exactly 15 chars (payload length sensitive), Rule: every file and every change matters (A/B vs b281), Unit tests encode the Baikal rules (60 tests), PYTHONPATH (+3 more)

### Community 32 - "kernel.c"
Cohesion: 0.21
Nodes (11): b318 active-reclaim 'clean it first' written but DORMANT (blocked on kernel offset / FreeBSD-9 symbol), curcpu(), elf_get_dyn(), elf_parse_dyn(), find_kern_ehdr(), kernel_init(), kernel_remap(), kernel_resolve() (+3 more)

### Community 33 - "android-tv-build-live.sh"
Cohesion: 0.14
Nodes (19): Pre-ship checklist: stamp, payload size, byte-diff all artifacts, one change, Tool: atv-diff-vs-known-good.sh (pre-ship byte-diff vs last booting build), atv_build_stamp_guard(), atv_size_ceiling_guard(), ensure_payload_crcs(), run_payload(), run_release(), run_upload() (+11 more)

### Community 34 - "atv-cec-remote.c"
Cohesion: 0.26
Nodes (10): CEC: TV traffic reaches the bridge, EMC drains the FIFO, linux-pro ps4-cec soft-NACK self-deadlocks the CEC core, cec_open(), cec_setup(), emit(), log_line(), main(), mark_dirty() (+2 more)

### Community 35 - "kexec.c"
Cohesion: 0.09
Nodes (10): Boot screen shows raw kernel printk early, then our >>> relay (two sources), add_copy(), alloc_piece(), kexec_get_fw_ver(), kexec_get_sb_id(), kexec_get_sb_name(), kexec_get_vram_mb(), kexec_print_banner() (+2 more)

### Community 36 - "re"
Cohesion: 0.06
Nodes (32): _define(), _launcher_sources(), _run_atv_log(), test_app_ver_is_5_chars(), test_atv_log_lines_reach_the_kernel_log_copies_of_dmesg_do_not(), test_atv_log_never_emits_empty_lines_and_falls_back_to_uptime_stamps(), test_atv_log_stdin_mode_logs_every_line(), test_atv_log_unified_format_to_stdout_and_logcat() (+24 more)

### Community 37 - "atv-build-live.sh"
Cohesion: 0.19
Nodes (14): run_kernel(), android-tv-kernel-build-wait-hint.sh script, atv_live_done(), _atv_live_ensure_path(), _atv_live_kernel_metrics(), _atv_live_log_tail_hint(), atv_live_poll_start(), atv_live_poll_stop() (+6 more)

### Community 39 - "test_kexec_relocation.py"
Cohesion: 0.18
Nodes (5): _dest_hold_calls(), test_gather_dest_reserve_is_mnowait_only(), test_no_mwaitok_compaction_fallback_returns(), test_relocation_aligns_to_min_alignment_not_kernel_alignment(), test_relocation_shifts_whole_layout_by_one_nonnegative_shift()

### Community 40 - "runtime/init"
Cohesion: 0.21
Nodes (4): init skips amdgpu insmod when builtin, Android runtime/init HDD logging never proven on any kernel, b275: HDD log hang fix (DM_DISABLE_UDEV + timeouts), grep /dev/kmsg never hits EOF — real b274/b275 hang

### Community 41 - "atv-boot-profile.sh"
Cohesion: 0.32
Nodes (11): android-tv-k1a-prepare-assets.sh script, atv_boot_profile_assert_clean(), atv_boot_profile_bootargs_src(), atv_boot_profile_contract(), atv_boot_profile_id(), atv_boot_profile_is_release(), atv_boot_profile_source(), atv_boot_profile_sync_assets() (+3 more)

### Community 42 - "boot-install-verify.c"
Cohesion: 0.18
Nodes (24): atv_boot_assets_verify(), atv_boot_path_preflight(), atv_buf_append(), atv_cap_section(), atv_hdd_only_paths_ok(), atv_in_app_checks_log_to_hdd(), atv_in_app_preflight(), atv_package_build_stamp_note() (+16 more)

### Community 43 - "boot-profile-launcher.h"
Cohesion: 0.24
Nodes (9): atv_boot_profile_read(), atv_boot_profile_read_path(), atv_boot_profile_sync_for_launch(), atv_boot_profile_write(), atv_log_newer_than(), atv_prev_launch_handoff_silent(), atv_prev_launch_linux_ok(), atv_prev_launch_linux_silent() (+1 more)

### Community 44 - "atv-cec-remote.c"
Cohesion: 0.09
Nodes (14): atv_filter_modes(), drmModeGetConnector(), drmModeGetConnectorCurrent(), elapsed(), main(), record(), atv_send_payload(), main() (+6 more)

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
Cohesion: 0.17
Nodes (11): append_bootarg(), android-tv-docker-release.sh script, ATV_RELEASE_INCREMENTAL, ATV_SKIP_INITRAMFS_REPACK, PATH, android-tv-fast-kernel-pkg.sh script, android-tv-r2-sync-assets.sh script, atv_runtime_detect_probe_initramfs() (+3 more)

### Community 52 - "docker-incontainer-bootstrap.sh"
Cohesion: 0.36
Nodes (8): DEBCONF_NONINTERACTIVE_SEEN, DEBIAN_FRONTEND, docker_apt_ensure(), _docker_apt_filter(), docker_apt_install(), _docker_apt_sink(), docker_apt_update(), docker-incontainer-bootstrap.sh script

### Community 53 - "atv_wifi_stainfo.c"
Cohesion: 0.29
Nodes (6): atv_add_tx_failed(), atv_dump_station(), atv_get_station(), atv_netdev_event(), atv_orig(), atv_patch()

### Community 54 - "b281: ANDROID TV BOOTS — Spotify playing over Ethernet"
Cohesion: 0.15
Nodes (13): b277: rebuilt K1-0 kernel dies before HDMI / before /init logging, b280: BEST SUCCESS — HDMI Linux logs then Android boot animation, b281: ANDROID TV BOOTS — Spotify playing over Ethernet, b281 known-good boot timeline (fbcon 13.18 s, /init 14.89 s, complete 175.9 s), Boot services atv_sshd/zram/orient (b283-b285) — reverted, docker run without -i drops heredoc build scripts, DualSense shows Disconnected in BT UI and mic button dead; DS4 connects fine, Next goal: TV remote over HDMI-CEC (RX-only) (+5 more)

### Community 55 - "android-tv-kernel-neocine-android-build.sh"
Cohesion: 0.25
Nodes (6): b276: Android init launch reached on 5.4 K1-0, b278: Android userspace runs; display blocked by sdma0 -110, ANDROID_DATA, ANDROID_ROOT, PATH, android-child.sh script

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

### Community 100 - "pytest"
Cohesion: 0.15
Nodes (7): pick_compiler(), test_pick_compiler(), test_cec_patch_never_completes_under_the_core_lock(), test_edition_stays_32_gib(), test_gate_bound_stays_under_androids_hci_command_timeout(), test_gate_holds_authentication_and_keeps_links_active(), test_library_ships_only_when_listed()

### Community 101 - "atv-audio-out.sh"
Cohesion: 0.53
Nodes (9): apply_hdmi(), apply_pad(), card_num(), L(), router_running(), set_hal_out(), atv-audio-out.sh script, stop_router() (+1 more)

### Community 102 - "atv-net-tune.sh"
Cohesion: 0.80
Nodes (4): L(), set_val(), atv-net-tune.sh script, W()

### Community 103 - "b288: repacked initramfs (+176 B) breaks boot even with 15-char stamp"
Cohesion: 0.20
Nodes (10): b288: repacked initramfs (+176 B) breaks boot even with 15-char stamp, android-tv-patch-r2-init-hdd-log.sh script, bootstrap_additions(), android-tv-repack-initramfs.sh script, check_src(), android-tv-verify-hdd-only.sh script, atv_repack_ensure_cc_symlink(), atv_repack_ensure_tools() (+2 more)

### Community 104 - "b274: FIRST SUCCESS — HDMI Linux text on Android stack"
Cohesion: 0.32
Nodes (5): b273: self power-off ~2 min, no logs, b274: FIRST SUCCESS — HDMI Linux text on Android stack, ATV loader needs drm.edid_firmware=edid/my_edid.bin, K1-0 kernel 5.4.247-neocine-1.1-mts-android built, Next: pull b274 HDD logs, see Android userspace progress

### Community 105 - "_flag"
Cohesion: 0.67
Nodes (3): _flag(), test_minimal_stock_baikal_loader_matches_b281(), test_wlanbt_reset_stays_off()

### Community 106 - "atv-storage.sh"
Cohesion: 0.46
Nodes (7): cpu(), dcache(), L(), now(), ra(), atv-storage.sh script, W()

### Community 107 - "_loader_cflags"
Cohesion: 0.33
Nodes (4): _loader_cflags(), test_loader_flags_single_source_of_truth(), test_stock_baikal_msi_step_is_plumbed_and_on(), test_wlanbt_flag_is_mirrored_into_kexec_cflags()

### Community 108 - "Rule: initramfs = frozen boot code; Android runtime belongs on the HDD (T23)"
Cohesion: 0.26
Nodes (10): b289: this account's repack (smaller) boots — size ceiling or rc content?, b292/b293: smaller initramfs (10,192,032 B) dies; countdown ruled out, b294 boots: Model PS4 Pro Baikal (Sony), zram 1 GiB, fingerprint kept, b316 post-boot triage: logs unified, services OK, kernel noise benign, perf knobs absent, b316 relocation loader BOOTS Android (2 MiB align + no M_WAITOK), Console state after a messy soft reboot breaks boot (b296 try 1/2), Rule: initramfs = frozen boot code; Android runtime belongs on the HDD (T23), b290: initramfs size ceiling confirmed (boots <=10,204,968 B, dies >=10,205,144 B) (+2 more)

### Community 111 - "atv-bt-power.sh"
Cohesion: 0.60
Nodes (5): fw(), hci(), L(), radio(), atv-bt-power.sh script

### Community 114 - "atv-bt-status.sh"
Cohesion: 0.70
Nodes (4): dump(), L(), mask(), atv-bt-status.sh script

### Community 115 - "atv-lint.sh"
Cohesion: 0.60
Nodes (3): rf(), sc(), atv-lint.sh script

### Community 116 - "atv-console.sh"
Cohesion: 0.83
Nodes (3): L(), now(), atv-console.sh script

### Community 117 - "atv-hid-policy.sh"
Cohesion: 0.83
Nodes (3): L(), atv-hid-policy.sh script, W()

### Community 118 - "atv-net-status.sh"
Cohesion: 0.83
Nodes (3): def(), L(), atv-net-status.sh script

### Community 119 - "_run_audio_out"
Cohesion: 0.40
Nodes (5): _run_audio_out(), test_audio_out_is_idempotent_and_needs_the_loopback(), test_audio_out_kill_switch_forces_hdmi(), test_audio_out_picker_routes_hdmi_and_dualsense(), test_audio_out_runs_both_at_once()

### Community 120 - "test_boot_timing_reports_the_failsafe_margin"
Cohesion: 0.67
Nodes (4): test_boot_timing_reports_the_failsafe_margin(), test_boot_timing_spots_logs_left_over_from_an_earlier_boot(), _timing(), _timing_logs()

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
- **27 isolated node(s):** `ATV_RELEASE_INCREMENTAL`, `ATV_SKIP_INITRAMFS_REPACK`, `PATH`, `ATV_KEXEC_RELAX_CONFIRMED`, `Foundation` (+22 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 501 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **82 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `android-tv-kernel-docker-run.sh script` connect `docker-env.sh` to `android-tv-kernel-patches-validate.sh`, `atv-build-live.sh`?**
  _High betweenness centrality (0.097) - this node is a cross-community bridge._
- **What connects `ATV_RELEASE_INCREMENTAL`, `ATV_SKIP_INITRAMFS_REPACK`, `PATH` to the rest of the system?**
  _27 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `atv-kernel-patch-flow.sh` be split into smaller, more focused modules?**
  _Cohesion score 0.054069938289744345 - nodes in this community are weakly interconnected._
- **Why does `run_kernel()` connect `atv-build-live.sh` to `docker-env.sh`, `android-tv-build-live.sh`?**
  _High betweenness centrality (0.095) - this node is a cross-community bridge._
- **Should `test_baikal_rules.py` be split into smaller, more focused modules?**
  _Cohesion score 0.027913015254787406 - nodes in this community are weakly interconnected._
- **Why does `android-tv-kernel-patches-validate.sh script` connect `android-tv-kernel-patches-validate.sh` to `docker-env.sh`?**
  _High betweenness centrality (0.093) - this node is a cross-community bridge._
- **Should `boot-payload.c` be split into smaller, more focused modules?**
  _Cohesion score 0.08408163265306122 - nodes in this community are weakly interconnected._