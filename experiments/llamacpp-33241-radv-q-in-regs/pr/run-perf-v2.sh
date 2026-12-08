#!/usr/bin/env bash
# test-backend-ops perf, FLASH_ATTN_EXT prefill cases touched by q_in_regs, master vs PR v2 (hsk > 64 cutoff), 2 interleaved rounds.
# Skips the hsk 512/576 kv=65536 nb=4096 cases, where master runs into the GPU job timeout.
set -u; D=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D/logs-perf-v2"
systemctl --user is-active --quiet qwen4 && { echo "qwen4.service is running; stop it first"; exit 1; }
P='^hsk=(64,|256,hsv=256,nh=[0-9]+,nr23=\[16,1\],kv=[0-9]+,nb=512,.*type_K=q8_0|5(12|76),hsv=512,nh=[0-9]+,nr23=\[[0-9]+,1\],kv=(4096|8192|16384|32768),nb=(512|4096),)'
for round in 1 2; do
  for v in master pr; do
    case $v in master) T="$D/llama.cpp-master";; pr) T="$D/llama.cpp";; esac
    RADV_PERFTEST=nogttspill "$T/build/bin/test-backend-ops" perf -o FLASH_ATTN_EXT -b Vulkan0 -p "$P" \
      > "$D/logs-perf-v2/$v-r$round.txt" 2> "$D/logs-perf-v2/$v-r$round.err"
    echo "round $round $v: exit $? cases $(grep -c 'us/run' "$D/logs-perf-v2/$v-r$round.txt")"
  done
done
