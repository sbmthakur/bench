#!/usr/bin/env bash
# test-backend-ops perf, FLASH_ATTN_EXT on Vulkan0, master (aa16847d7) vs PR (ec9515fc0), 2 interleaved rounds.
set -u; D=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D/logs-perf"
systemctl --user is-active --quiet qwen4 && { echo "qwen4.service is running; stop it first"; exit 1; }
for round in 1 2; do
  for v in master pr; do
    case $v in master) T="$D/llama.cpp-master";; pr) T="$D/llama.cpp";; esac
    RADV_PERFTEST=nogttspill "$T/build/bin/test-backend-ops" perf -o FLASH_ATTN_EXT -b Vulkan0 \
      > "$D/logs-perf/$v-r$round.txt" 2> "$D/logs-perf/$v-r$round.err"
    echo "round $round $v: exit $? cases $(grep -c "us\/run" < "$D/logs-perf/$v-r$round.txt")"
  done
done
