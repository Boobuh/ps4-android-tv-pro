#!/usr/bin/env bash
# How close an Android boot came to the HDMI failsafe (guardrail, read-only).
#
#   bash scripts/atv-boot-timing.sh LOGDIR      # a logs folder pulled from Orbis FTP
#
# The frozen start script reboots the PS4 when Android shows no display frame
# within androidtv.hdmi_failsafe seconds (bootargs, 45) of "Starting Android
# graphics". b301 lost that race by about a second (2026-12-27): the
# kernel console on HDMI (fbcon) drew all 4,174 bpfloader verifier lines on the
# TV, about 3.6 ms each (15.7 s; 0.25 s on b278, which had no fbcon), and
# atv-bt-power blocked init for 5.7 s more. This prints where the time went and
# the margin left, so a change that eats the margin shows up before it reboots
# someone's console. Prints no addresses or names; reads only the given folder.
set -euo pipefail
d=${1:?usage: atv-boot-timing.sh LOGDIR}
[[ -d $d ]] || { echo "no such folder: $d" >&2; exit 2; }
k=$d/kernel.log
[[ -s $k ]] || k=$d/dmesg.txt
num() { [[ -f $2 ]] || return 0; sed -n "$1" "$2" | head -n 1; }

build=$(num 's/.*androidtv\.boot_id=\([^ ]*\).*/\1/p' "$d/cmdline.txt")
limit=$(num 's/.*androidtv\.hdmi_failsafe=\([0-9][0-9]*\).*/\1/p' "$d/cmdline.txt")
# The launch these logs belong to. The launcher clears progress.log to
# "orbis-pre-jump-cleared" before the jump; if Linux never wrote to it, Linux
# died before /init and every other file is left over from an earlier boot
# (b303 tries 1-3 and a b302 retry, 2026-12-27, read like good boots).
launched=$(num 's/^Android TV for PS4 \([^ ]*\).*/\1/p' "$d/launcher.log")
if grep -q 'orbis-pre-jump-cleared' "$d/progress.log" 2>/dev/null && ! grep -q 'Android setup' "$d/progress.log"; then
 echo "launched:         ${launched:-?}"
 echo "Linux logs from:  ${build:-none} (left over from an earlier boot)"
 echo "verdict:          DIED BEFORE /init (launcher handed off; Linux wrote no logs for this launch)"
 exit 0
fi
if [[ -n $launched && $launched != "${build:-}" ]]; then
 echo "launched:         $launched"
 echo "Linux logs from:  ${build:-none} (left over from an earlier boot)"
 echo "verdict:          UNKNOWN (no Linux logs for this launch)"
 exit 0
fi
gfx=$(num 's/^\[Android setup \([0-9.]*\)s\] Starting Android graphics.*/\1/p' "$d/progress.log")
frame=$(num 's/^\[\([0-9.]*\) seconds\] First Android scanout.*/\1/p' "$d/display-ready.log")
fbcon=no
grep -q 'switching to colour frame buffer device' "$d/dmesg.txt" "$k" 2>/dev/null && fbcon=yes
bpf=$(num "s/.*Service 'bpfloader' .* took \([0-9.]*\) seconds.*/\1/p" "$k")
zyg=$(num "s/^\[ *\([0-9.]*\)\] init: starting service 'zygote'\.\.\..*/\1/p" "$k")
sf=$(num "s/^\[ *\([0-9.]*\)\] init: starting service 'surfaceflinger'\.\.\..*/\1/p" "$k")
# Overlay steps that init waits for (exec_start): their sum is time we add.
ovl=$(sed -n "s/.*Service '\(atv-[a-z-]*\)' .* waiting took \([0-9.]*\) seconds.*/\1 \2/p" "$k" 2>/dev/null || true)
ovl_sum=$(printf '%s\n' "$ovl" | awk 'NF==2 {s+=$2} END {printf "%.2f", s+0}')
klines=0
[[ -f $k ]] && klines=$(grep -c '' "$k")

echo "build:            ${build:-?}"
echo "fbcon on HDMI:    $fbcon (kernel log lines: $klines)"
echo "graphics start:   ${gfx:-?} s"
echo "bpfloader:        ${bpf:-?} s"
if [[ -n $ovl ]]; then
 printf '%s\n' "$ovl" | while read -r n t; do echo "overlay blocking: $n $t s"; done
fi
echo "overlay total:    $ovl_sum s"
echo "zygote start:     ${zyg:-?} s"
echo "surfaceflinger:   ${sf:-?} s"
if [[ -n $frame ]]; then echo "first frame:      $frame s"; else echo "first frame:      none"; fi
if [[ -z $gfx || -z $limit ]]; then
 echo "verdict:          UNKNOWN (no graphics start or failsafe in these logs)"
elif [[ -z $frame ]]; then
 echo "verdict:          NO FRAME (deadline was $(awk -v g="$gfx" -v l="$limit" 'BEGIN {printf "%.2f", g+l}') s)"
else
 awk -v g="$gfx" -v l="$limit" -v f="$frame" 'BEGIN {
  m = g + l - f
  v = (m < 10) ? "TIGHT" : "OK"
  if (m < 0) v = "LATE"
  printf "verdict:          %s (frame %.2f s after graphics start, limit %d s, margin %.2f s)\n", v, f - g, l, m
 }'
fi
