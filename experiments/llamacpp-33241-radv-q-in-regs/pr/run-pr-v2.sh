#!/usr/bin/env bash
# PR check (v2, hsk > 64 cutoff): origin/master vs vulkan-rdna3-q-in-regs, q8_0/q4_0 KV at d0/32K/64K, f16 KV at d0/32K. 2 interleaved rounds, -r 3.
set -u; D=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D/logs-pr-v2"
M=$HOME/.cache/huggingface/hub/models--unsloth--Qwen3.8-27B-GGUF/snapshots/4ca720788d1e01f1bff70c033e0d0028fd02e502/Qwen3.8-27B-UD-Q4_K_M.gguf
systemctl --user is-active --quiet qwen4 && { echo "qwen4.service is running; stop it first"; exit 1; }
B=(-m "$M" -ngl 99 -fa 1 -p 2048 -n 0 -r 3 -sm none -mg 0)
for round in 1 2; do
  for v in master patched; do
    [ $v = master ] && X="$D/llama.cpp-master/build/bin/llama-bench" || X="$D/llama.cpp/build/bin/llama-bench"
    for kv in q8q4 f16; do
      [ $kv = q8q4 ] && K=(-ctk q8_0 -ctv q4_0 -d 0,32768,65536) || K=(-ctk f16 -ctv f16 -d 0,32768)
      RADV_PERFTEST=nogttspill "$X" "${B[@]}" "${K[@]}" > "$D/logs-pr-v2/$kv-$v-r$round.log" 2>&1
      echo "round $round $kv $v: $(grep -E '^\| ' "$D/logs-pr-v2/$kv-$v-r$round.log" | grep -v -E 'model|---' | awk -F'|' '{print $(NF-2), $(NF-1)}' | tr -s ' ' | paste -sd ';') $(grep -m1 -i -E 'error|failed' "$D/logs-pr-v2/$kv-$v-r$round.log")"
    done
  done
done
