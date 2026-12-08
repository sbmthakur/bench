#!/usr/bin/env bash
# Follow-up: (a) f16/f16 KV at d0/d32768, (b) q8_0/q4_0 KV at d65536.
# b12396 (before #31323) vs local 6606b17 stock vs local with q_in_regs off. 2 interleaved rounds, -r 3.
set -u; D=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D/logs"
M=${MODEL:-$HOME/.cache/huggingface/hub/models--unsloth--Qwen3.8-27B-GGUF/snapshots/4ca720788d1e01f1bff70c033e0d0028fd02e502/Qwen3.8-27B-UD-Q4_K_M.gguf}
systemctl --user is-active --quiet qwen4 && { echo "qwen4.service is running; stop it first"; exit 1; }
LOCAL="$D/llama.cpp/build/bin/llama-bench"; OLD="$HOME/.local/opt/llama-b12396-vulkan/llama-bench"
run() { # name test-args...
  local v=$1 t=$2; shift 2
  case $v in
    b12396) RADV_PERFTEST=nogttspill "$OLD" "$@" ;;
    local-stock) RADV_PERFTEST=nogttspill "$LOCAL" "$@" ;;
    local-qregs-off) GGML_VK_DISABLE_FA_Q_REGS=1 RADV_PERFTEST=nogttspill "$LOCAL" "$@" ;;
  esac > "$D/logs/$t-$v-r$round.log" 2>&1
  echo "round $round $t $v: $(grep -E '^\| ' "$D/logs/$t-$v-r$round.log" | grep -v -E 'model|---' | awk -F'|' '{print $(NF-2), $(NF-1)}' | tr -s ' ' | paste -sd ';') $(grep -m1 -i -E 'error|failed' "$D/logs/$t-$v-r$round.log")"
}
B=(-m "$M" -ngl 99 -fa 1 -p 2048 -n 0 -r 3 -sm none -mg 0)
for round in 1 2; do
  for v in b12396 local-stock local-qregs-off; do run $v f16 "${B[@]}" -ctk f16 -ctv f16 -d 0,32768; done
  for v in b12396 local-stock local-qregs-off; do run $v d64k "${B[@]}" -ctk q8_0 -ctv q4_0 -d 65536; done
done
