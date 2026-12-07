#!/usr/bin/env bash
# usage: run_config.sh <label> <n-cpu-moe> <cpu|gpu>
# Starts llama-server with the given expert offload and projector placement, runs
# exp_vision.py then exp_multi.py with the VRAM guard and disk watchdog attached,
# then stops the server. Stop any other server using the GPU first.
#   LLAMA_SERVER  path to llama-server (b12969 or newer)
#   API_KEY_FILE  file holding the API key (default ~/test/api_key)
set -u; L=$1; NCM=$2; PROJ=$3; D=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D/logs"
LLAMA_SERVER=${LLAMA_SERVER:-~/.local/opt/llama-b12973/llama-server}
export API_KEY_FILE=${API_KEY_FILE:-~/test/api_key}
[ "$PROJ" = cpu ] && PF="--no-mmproj-offload" || PF=""
$LLAMA_SERVER -hf unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL $PF --alias qwen4-35b-a3b \
  --device ROCm0 --fit off -ngl 999 --n-cpu-moe $NCM -t 6 \
  --load-mode none --lazy-mode on -ot per_layer_token_embd=CPU --cache-ram 0 \
  --ctx-size 65536 --cache-type-k q8_0 --cache-type-v q8_0 -fa on \
  --no-context-shift --parallel 1 -b 2048 -ub 2048 \
  --jinja --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
  --api-key-file "$API_KEY_FILE" --host 127.0.0.1 --port 8081 > "$D/logs/$L-server.log" 2>&1 &
S=$!; : > "$D/logs/$L-vram.log"
"$D/vram_guard.sh" $S "$D/logs/$L-vram.log" & G=$!
for i in $(seq 1 120); do curl -s -m 2 localhost:8081/health | grep -q ok && break; kill -0 $S 2>/dev/null || { echo "server died at load"; tail -5 "$D/logs/$L-server.log"; exit 1; }; sleep 5; done
echo "server up after ~$((i*5)) s"
( python3 "$D/exp_vision.py" $L && python3 "$D/exp_multi.py" $L ) & T=$!
PORT=8081 "$D/watchdog.sh" $T "$D/logs/$L-watchdog.log"; wrc=$?
wait $T; trc=$?
kill -TERM $S; wait $S 2>/dev/null; kill $G 2>/dev/null
echo "test rc=$trc watchdog rc=$wrc; $(tail -1 "$D/logs/$L-vram.log")"
