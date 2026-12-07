#!/usr/bin/env bash
# usage: vram_guard.sh <server-pid> <log>  — kills the server if VRAM use passes 19.3 GiB (of 19.98)
P=$1; LOG=$2; LIM=$(( 193 * 2**30 / 10 )); peak=0
while kill -0 $P 2>/dev/null; do
  v=$(cat /sys/class/drm/card1/device/mem_info_vram_used)
  [ $v -gt $peak ] && peak=$v && echo "$(date +%T) new peak $(awk -v v=$v 'BEGIN{printf "%.2f",v/2^30}') GiB" >> $LOG
  if [ $v -gt $LIM ]; then echo "$(date +%T) VRAM GUARD: killing server at $(awk -v v=$v 'BEGIN{printf "%.2f",v/2^30}') GiB" | tee -a $LOG; kill -TERM $P; sleep 5; kill -KILL $P 2>/dev/null; exit 1; fi
  sleep 0.2
done
