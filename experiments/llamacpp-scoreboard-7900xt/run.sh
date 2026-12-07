#!/usr/bin/env bash
# Llama 2 7B Q4_0 scoreboard runs for llama.cpp discussions #15021 (ROCm) and #10879 (Vulkan).
# MODEL: path to llama-2-7b.Q4_0.gguf (default: next to this script).
# ROCM_BENCH, VULKAN_BENCH: llama-bench from the b13043 ROCm and Vulkan releases.
# Same release (b13043) for both backends, three passes each, the threads' exact command.
# The GPU must be free: stop qwen4.service first. The CPU's iGPU shows up as device 1, hence -sm none -mg 0.
set -u; D=$(cd "$(dirname "$0")" && pwd); M=${MODEL:-"$D/llama-2-7b.Q4_0.gguf"}; mkdir -p "$D/logs"
systemctl --user is-active --quiet qwen4 && { echo "qwen4.service is running; stop it first"; exit 1; }
for pass in 1 2 3; do
  "${ROCM_BENCH:-$HOME/.local/opt/llama-b13043-rocm/llama-bench}" -m "$M" -ngl 99 -fa 0,1 -sm none -mg 0 > "$D/logs/rocm-$pass.log" 2>&1
  RADV_PERFTEST=nogttspill "${VULKAN_BENCH:-$HOME/.local/opt/llama-b13043-vulkan/llama-bench}" -m "$M" -ngl 100 -fa 0,1 -sm none -mg 0 > "$D/logs/vulkan-$pass.log" 2>&1
  echo "pass $pass done"
done
grep -h -E "^\| llama|Device 0|ggml_vulkan: 0|build:" "$D"/logs/*.log
