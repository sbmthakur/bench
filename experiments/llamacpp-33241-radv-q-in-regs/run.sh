#!/usr/bin/env bash
# llama.cpp #33241 on Linux/RADV: does q_in_regs (#31323, b12398) slow FA prefill at depth on RDNA3?
# b12396 = just before #31323, b12398 = with it, b13043 = current master (q_in_regs still on for RADV).
# Reporter's command (Windows, AMD proprietary driver) plus -sm none -mg 0, since the iGPU is device 1.
# Two interleaved rounds, like the reporter. The GPU must be free.
set -u; D=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D/logs"
M=${MODEL:-$HOME/.cache/huggingface/hub/models--unsloth--Qwen3.8-27B-GGUF/snapshots/4ca720788d1e01f1bff70c033e0d0028fd02e502/Qwen3.8-27B-UD-Q4_K_M.gguf}
systemctl --user is-active --quiet qwen4 && { echo "qwen4.service is running; stop it first"; exit 1; }
for round in 1 2; do
  for b in b12396 b12398 b13043; do
    RADV_PERFTEST=nogttspill "$HOME/.local/opt/llama-$b-vulkan/llama-bench" -m "$M" -ngl 99 -fa 1 -ctk q8_0 -ctv q4_0 \
      -p 2048 -n 0 -d 0,32768 -sm none -mg 0 > "$D/logs/$b-r$round.log" 2>&1
    echo "round $round $b: $(grep -E '^\| ' "$D/logs/$b-r$round.log" | grep -v -E 'model|---' | awk -F'|' '{print $(NF-2), $(NF-1)}' | tr -s ' ' | paste -sd ';')"
  done
done
