#!/system/bin/sh
# Memory tuning for the 1 GiB zram swap (b311). This console has 6.83 GiB RAM + 1 GiB
# zram; under the post-boot storm and heavy games (Mobile Legends) cold anonymous pages
# are better compressed into zram than dropped and re-read from the slow HDD stack. One-
# shot at boot_completed: raise vm.swappiness so the kernel uses zram sooner and lower
# vfs_cache_pressure a little so inode/dentry caches survive. Read-only unless the sysctls
# are writable; logs old and new. Does not touch dirty writeback or read-ahead, which are
# atv-storage's job (one source of truth). Kill switch: setprop persist.atv.memtune 0.
# Universal, never fails.
L() { sh /system/bin/atv-log atv-mem-tune "$@"; }
W() { sh /system/bin/atv-log -w atv-mem-tune "$@"; }
[ "$(getprop persist.atv.memtune)" = 0 ] && { L 'memory tuning disabled (persist.atv.memtune=0)'; exit 0; }
V=${ATV_VM_DIR:-/proc/sys/vm}
set_vm() {
	f="$V/$1"
	[ -w "$f" ] || { W "$1 not writable; leaving it at $(cat "$f" 2>/dev/null)"; return; }
	o=$(cat "$f" 2>/dev/null)
	if echo "$2" > "$f" 2>/dev/null; then L "$1: $o -> $2"; else W "could not set $1 (was $o)"; fi
}
# swappiness 100: with zram swap, compress cold anon pages instead of thrashing the HDD;
# vfs_cache_pressure 50: keep metadata caches a little longer on the slow storage stack.
set_vm swappiness "${ATV_SWAPPINESS:-100}"
set_vm vfs_cache_pressure "${ATV_VFS_CACHE_PRESSURE:-50}"
exit 0
