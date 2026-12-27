#!/system/bin/sh
# Bounded writeback for the slow userdata stack (roadmap T13, b307), the one place
# that sets it. userdata is an ext4 image on a loop device (no direct I/O) on
# UFS2 on dm-crypt on the PS4 HDD, so one fsync can wait for all unwritten data
# of the image file. The base image's tweaks2.sh raised the limits to 80 % / 50 %
# of 6.8 GiB (b307 removes that): one flush took many seconds (692 % iowait,
# 2.5 s per key press, Bluetooth's Storage Module stop timing out). Fixed byte
# limits keep each flush to about a second of HDD writes.
#   post-fs-data (before the framework): set the limits, log old and new values.
#   boot completed: measure iowait over the next minute and log it with the
#   limits then in force, so a boot shows whether the fix holds (read-only).
# Kill switch (same-build A/B): setprop persist.atv.writeback 0. Never fails.
# Read-ahead (b308), also the one place that sets it: one value on every layer of
# the stack (loop images, dm-crypt, the HDD). The base image set 512 KB on every
# block device at boot complete (tweaks2.sh, removed in b308): a cold app start
# then read 3x the data and took ~40 % longer than with 128 KB (live A/B on b307,
# Settings after drop_caches: 4.2-6.0 s vs 2.1-3.5 s). A/B knob: setprop
# persist.atv.readahead <KB> (default 128).
# /data flushes (b309), also the one place that sets them: the loop device under
# /data reports a volatile write cache, so every fsync on /data made the loop
# driver fsync the whole data.img on UFS2: 74-195 ms idle, 4-16 s while apps
# write. Bluetooth gives its whole stack stop 5 s and its Storage Module saves
# bt_config.conf with two fsyncs, so turning Bluetooth off aborted the stack
# ("Can't stop stack, last instance: stopping Storage Module", 7 tombstones),
# it restarted in a loop and pairing failed after it. With "write through" the
# block layer drops those flushes: fsync returns once the data is in data.img's
# page cache (28 ms; the stop took 1 ms, off 0.94 s, on 0.64 s, live on b308).
# The kernel still writes data.img back within dirty_expire (30 s) and Android's
# shutdown syncs everything; only a power cut can lose the last seconds.
# A/B knob: setprop persist.atv.dataflush 1 keeps the flushes.
L() { sh /system/bin/atv-log atv-storage "$@"; }
W() { sh /system/bin/atv-log -w atv-storage "$@"; }
V=${ATV_VM_DIR:-/proc/sys/vm}
P=${ATV_PROC_DIR:-/proc}
B=${ATV_BLOCK_DIR:-/sys/block}
BG=16777216   # 16 MiB: background writeback starts here
LIM=67108864  # 64 MiB: writers wait for the disk past this
now() { echo "background $(cat $V/dirty_background_bytes) B / $(cat $V/dirty_background_ratio) %, limit $(cat $V/dirty_bytes) B / $(cat $V/dirty_ratio) %"; }
# Read-ahead of every layer as "name=KB ..." (loop images, HDD, dm-crypt).
ra() { o=; for q in "$B"/loop* "$B"/sd* "$B"/dm-*; do [ -f "$q/queue/read_ahead_kb" ] && o="$o ${q##*/}=$(cat "$q/queue/read_ahead_kb")"; done; echo "${o# }"; }
# The block device under /data and its write-cache mode.
dd=$(awk '$2 == "/data" {print $1; exit}' "$P/mounts" 2>/dev/null); dn=${dd##*/}
dcache() { cat "$B/$dn/queue/write_cache" 2>/dev/null || echo unknown; }
if [ "$(getprop sys.boot_completed)" = 1 ]; then
 cpu() { awk '/^cpu / {t = 0; for (i = 2; i <= NF; i++) t += $i; print t, $6; exit}' $P/stat; }
 a=$(cpu); sleep "${ATV_STORAGE_WINDOW:-60}"; b=$(cpu)
 io=$(echo "$a $b" | awk '{d = $3 - $1; printf "%.1f", (d > 0 ? 100 * ($4 - $2) / d : 0)}')
 dirty=$(awk '/^Dirty:/ {d = $2} /^Writeback:/ {w = $2} END {printf "%d MiB unwritten, %d MiB being written", d / 1024, w / 1024}' $P/meminfo)
 L "storage after boot: iowait $io % over ${ATV_STORAGE_WINDOW:-60} s, load $(cut -d' ' -f1-3 $P/loadavg), $dirty; writeback $(now); read-ahead KB $(ra); /data ${dd:-not mounted} write cache: $(dcache)"
 exit 0
fi
kb=$(getprop persist.atv.readahead)
case $kb in ''|*[!0-9]*) kb=128 ;; esac
was=$(ra); bad=
for q in "$B"/loop* "$B"/sd* "$B"/dm-*; do
 [ -f "$q/queue/read_ahead_kb" ] || continue
 { echo "$kb" > "$q/queue/read_ahead_kb"; } 2>/dev/null || bad="$bad ${q##*/}"
done
if [ -z "$bad" ]; then
 L "read-ahead $kb KB on every block layer (was: ${was:-no block devices})"
else
 W "read-ahead $kb KB not set on:$bad (now: $(ra))"
fi
case $dn in
 loop*)
  if [ "$(getprop persist.atv.dataflush)" = 1 ]; then
   L "/data flushes kept: every fsync waits for the HDD (persist.atv.dataflush=1, $dd write cache: $(dcache))"
  elif { echo "write through" > "$B/$dn/queue/write_cache"; } 2>/dev/null; then
   L "/data ($dd) fsync no longer waits for the HDD: write cache $(dcache); writeback and shutdown still save everything"
  else
   W "/data ($dd): could not stop the HDD flushes, write cache $(dcache)"
  fi ;;
 *) W "/data is on ${dd:-nothing}, not a loop image: HDD flushes left as they are" ;;
esac
if [ "$(getprop persist.atv.writeback)" = 0 ]; then
 L "writeback limits left as they are (persist.atv.writeback=0): $(now)"
 exit 0
fi
was=$(now)
if echo $BG > $V/dirty_background_bytes && echo $LIM > $V/dirty_bytes; then
 L "writeback bounded: background 16 MiB, limit 64 MiB (was $was)"
else
 W "could not set the writeback limits; now $(now)"
fi
exit 0
