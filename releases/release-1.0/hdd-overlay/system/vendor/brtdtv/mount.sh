# shellcheck shell=sh
# /system/vendor/brtdtv/mount.sh, the PS4 HDD overlay's copy (b307): it does nothing
# on purpose. /system/etc/init.sh bootcomplete sources it as root while init
# waits, so it must never exit. The base image's version lazily unmounted every
# mounted sd/hd/vd/nvme block device, slept 2 s, then mounted every FAT, exFAT
# and NTFS partition that blkid found (USB sticks) under /mnt, on every boot.
# The PS4 build never uses USB storage and never remounts disks behind
# Android's back; Android's own storage manager handles removable media.
sh /system/bin/atv-log atv-vendor "mount.sh: nothing to do (no USB storage, no remounts)"
