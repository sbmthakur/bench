#!/usr/bin/env bash
# Same binary with q_in_regs on/off (GGML_VK_DISABLE_FA_Q_REGS, q_in_regs-toggle.patch on 6606b17),
# plus the official b13043 release to show the local build matches it. Two interleaved rounds.
set -u; D=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D/logs"
M=${MODEL:-$HOME/.cache/huggingface/hub/models--unsloth--Qwen3.8-27B-GGUF/snapshots/4ca720788d1e01f1bff70c033e0d0028fd02e502/Qwen3.8-27B-UD-Q4_K_M.gguf}
systemctl --user is-active --quiet qwen4 && { echo "qwen4.service is running; stop it first"; exit 1; }
A=(-m "$M" -ngl 99 -fa 1 -ctk q8_0 -ctv q4_0 -p 2048 -n 0 -d 0,32768 -sm none -mg 0)
LOCAL="$D/llama.cpp/build/bin/llama-bench"
for round in 1 2; do
  for v in official local-stock local-qregs-off; do
    case $v in
      official) RADV_PERFTEST=nogttspill "$HOME/.local/opt/llama-b13043-vulkan/llama-bench" "${A[@]}" ;;
      local-stock) RADV_PERFTEST=nogttspill "$LOCAL" "${A[@]}" ;;
      local-qregs-off) GGML_VK_DISABLE_FA_Q_REGS=1 RADV_PERFTEST=nogttspill "$LOCAL" "${A[@]}" ;;
    esac > "$D/logs/$v-r$round.log" 2>&1
    echo "round $round $v: $(grep -E '^\| ' "$D/logs/$v-r$round.log" | grep -v -E 'model|---' | awk -F'|' '{print $(NF-2), $(NF-1)}' | tr -s ' ' | paste -sd ';')"
  done
done
