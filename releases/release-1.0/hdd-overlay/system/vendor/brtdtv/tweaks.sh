# shellcheck shell=sh
# /system/vendor/brtdtv/tweaks.sh, the PS4 HDD overlay's copy (b307), replacing the
# base image's. /system/etc/init.sh bootcomplete sources it as root while init
# waits (its output goes to /dev/null), so it must never exit and logs through
# atv-log. Everything else is the image's file, line for line (storage bind, the
# ARM cpuinfo bind for translated apps, night mode, animation scales, native
# bridge, render properties, ro.bootloader). Removed:
#   pm disable com.android.bluetooth / pm enable com.android.bluetooth
# Disabling the package makes Android kill the Bluetooth app ("change
# com.android.bluetooth") on every boot; its restarts under boot load then abort
# while stopping the Storage Module, and Bluetooth ends off (b301-b305). The
# stack starts once, in strict order, after atv-bt-power (post-fs-data).
ATV_VT0=$(cut -d' ' -f1 /proc/uptime)
sh /system/bin/atv-log atv-vendor "boot-complete tweaks start at $ATV_VT0 s (PS4 copies of the image's brtdtv scripts)"
mount -o remount,rw /
mount --bind /mnt/pass_through/0/emulated/0 /storage/emulated/0
mount -o bind /system/lib/arm/cpuinfo /proc/cpuinfo
cmd uimode night yes
enable_nativebridge
settings put global policy_control immersive.full=apps
settings put global window_animation_scale 0.5
settings put global transition_animation_scale 0.5
settings put global animator_duration_scale 0.5
settings put system pointer_speed 7
setprop debug.performance.tuning 1
setprop debug.hw3d.force true
setprop debug.hw2d.force true
setprop debug.egl.hw 1
setprop debug.sf.hw 1
setprop debug.egl.profiler 1
setprop debug.vulkan.disable 1
setprop debug.hwui.renderer opengl
setprop debug.renderengine.backend skiagl
setprop debug.cpuprio 7
setprop debug.gpuprio 7
setprop debug.ioprio 7
setprop debug.multicore.processing 1
setprop debug.OVRManager.cpuLevel 2
setprop debug.OVRManager.gpuLevel 2
setprop debug.hwui.compres.type SQCK
setprop debug.biner.use_async_exec 1
setprop debug.hwui.preallocate_frame true
setprop debug.rs.forcerecompile false
setprop debug.extractor.ignore_version 1
setprop debug.hwui.use_smart_batching true
setprop debug.hwui.renderthread_wakeup_ms 0
setprop debug.dls.weight 100
setprop debug.hwui.ffpe true
setprop debug.hwui.layer_cache_key_hashing true
setprop debug.art.threads 4
setprop debug.dex2oat.threads 4
setprop debug.hwui.use_gl_draw_to_create 1
setprop debug.sf.fault_native_asserts 1
setprop debug.hexcode.use.binary 1
setprop debug.hwui.r_buffer_cache_size 4
setprop debug.hwui.app_threads true
setprop debug.hwui.disable_thread_bundle false
setprop debug.hwui.disable_functor_thread false
setprop debug.performance.tuning.enabled true
setprop debug.sf.use_fifo_ui 1
setprop debug.rs.arm-no-tune-for-cpu false
setprop debug.sf.latch_unlocked 1
setprop debug.cpurend.vsync false
setprop debug.gpurend.vsync false
setprop debug.egl.force_msaa false
setprop debug.egl.force_fxaa false
setprop debug.egl.force_taa false
setprop debug.egl.force_ssaa false
setprop debug.egl.force_smaa false
setprop debug.egl.force_msaa 0
setprop debug.egl.force_fxaa 0
setprop debug.egl.force_taa 0
setprop debug.egl.force_ssaa 0
setprop debug.egl.force_smaa 0
setprop debug.egl.buffcount 4
setprop debug.hwui.disable_vsync true
setprop debug.hwui.texture_cache_size 16
setprop debug.hwui.disable_blend true
setprop debug.hwui.text_antialiasing false
setprop debug.hwui.layer_cache_size 8
setprop debug.hwui.r_buffer_cache_size 4
setprop debug.hwui.disable_vsync true
setprop debug.hwui.texture_cache_size 4
setprop debug.hwui.layer_cache_size 2
setprop debug.hwui.path_cache_size 1
setprop debug.hwui.text_large_cache_width 215
setprop debug.hwui.text_large_cache_height 128
setprop debug.hwui.text_small_cache_width 128
setprop debug.hwui.text_small_cache_height 64
setprop debug.hwui.cpu_tuner 1
setprop debug.hwui.render_dirty_regions false
setprop debug.hwui.renderer 1
setprop debug.hw3d.force 1
setprop debug.hwui.force_2d_render true
setprop debug.hwui.use_gl true
setprop debug.hwui.use_GPU_for_UI true
setprop persist.sys.ui.hw 1
setprop windowsmgr.max_events_per_sec 90
setprop renderthread.skia.reduceopstasksplitting true
resetprop ro.bootloader mustang
