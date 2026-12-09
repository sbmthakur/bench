#!/usr/bin/env bash
# #33970 follow-up: does current master (with #34101, #34106) still evict mmap'd --n-cpu-moe experts?
# Same server command as the original report, local ROCm build of master. Usage: run.sh <cache-ram MiB|default> <tag>
set -u; D=$(cd "$(dirname "$0")" && pwd); C=$1; T=$2; mkdir -p "$D/logs"
systemctl --user is-active --quiet qwen4 && { echo "qwen4.service is running; stop it first"; exit 1; }
M=$HOME/.cache/huggingface/hub/models--unsloth--Qwen4-35B-A3B-GGUF/snapshots/85a51187d937d87d799be9a10fa30732ee31432c/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf
CR=(); [ "$C" != default ] && CR=(--cache-ram "$C")
"${LLAMA_SERVER:-$D/llama.cpp/build/bin/llama-server}" -m "$M" --no-mmproj --device ROCm0 --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU --fit off -ngl 999 --n-cpu-moe 18 -t 6 --ctx-size 65536 --cache-type-k q8_0 --cache-type-v q8_0 -fa on --no-context-shift --parallel 1 --no-cont-batching -b 2048 -ub 2048 --jinja --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
  --host 127.0.0.1 --port 8080 "${CR[@]}" > "$D/logs/$T-server.log" 2>&1 &
S=$!
for i in $(seq 1 180); do curl -s -m 2 localhost:8080/health | grep -q ok && break; kill -0 $S 2>/dev/null || { echo "server died"; exit 1; }; sleep 2; done
echo "server up after $((i*2))s, cache-ram $C"
python3 -I "$D/../repro.py" prompts --n 60 > "$D/logs/$T.log" 2>&1 &
P=$!
"$HOME/workspace/evals/qwen4-35b/watchdog.sh" $P "$D/logs/$T-watchdog.log" &
WD=$!
wait $P; echo "repro exit $?"; wait $WD; echo "watchdog exit $?"
kill $S; wait $S 2>/dev/null
grep -c '^prompt' "$D/logs/$T.log"; tail -2 "$D/logs/$T.log"; grep STOP "$D/logs/$T-watchdog.log"
