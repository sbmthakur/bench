# Experiment: llama-server's prompt cache evicts mmap'd MoE experts

With `--n-cpu-moe` and the default `--load-mode mmap`, the CPU-side experts are page cache, not memory the server owns. Anything that grows anonymous memory can evict them, and they're then re-read from disk. llama-server's host prompt cache (`--cache-ram`, default 8192 MiB) is enough to trigger this on a machine where RAM is tight relative to the model.

This folder holds the reproduction for the upstream llama.cpp report.

## Setup

RX 7900 XT 20 GB, 30 GB RAM, llama.cpp b12973 (ROCm), Qwen4-35B-A3B UD-Q4_K_XL with 18 of 41 layers' experts on the CPU:

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL --no-mmproj --device ROCm0 --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU --fit off -ngl 999 --n-cpu-moe 18 -t 6 --ctx-size 65536 --cache-type-k q8_0 --cache-type-v q8_0 -fa on --no-context-shift --parallel 1 --no-cont-batching -b 2048 -ub 2048 --jinja --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0
```

## Reproduce

[`repro.py`](repro.py) needs only Python and Linux. With the server on port 8080:

```bash
python3 repro.py prompts --n 60      # default --cache-ram, then restart with --cache-ram 0 and run again
python3 repro.py anon --gib 14       # with --cache-ram 0, once with --load-mode mmap and once with --load-mode none
```

## Results

| Run | Result | Log |
|---|---|---|
| `prompts`, default `--cache-ram` | 19 of 60 requests finished in 25 min; request 19 took 364 s; `MemAvailable` 25.8 → 21.3 GiB | [`P-default.log`](logs/P-default.log), [server](logs/P-default-server.log) |
| `prompts`, `--cache-ram 0` | 60 of 60 in 3.3 min; `MemAvailable` flat | [`P-cram0.log`](logs/P-cram0.log) |
| `anon --gib 14`, mmap | the request during the allocation took 180 s | [`A-mmap-14.log`](logs/A-mmap-14.log) |
| `anon --gib 14`, `--load-mode none` | the same request took 11 s | [`A-none-14.log`](logs/A-none-14.log) |

Each configuration ran once, on this machine only. The `--cache-ram 0` run started right after the default-cache run, which probably explains its higher refaults in the first 20 requests, as evicted pages were read back. Speed was unaffected.

## Notes

- **Fixes:** `--cache-ram 0` stops the prompt cache from causing it. `--load-mode none` stops eviction altogether, because the experts move into a host buffer the kernel can't drop like cache.
- **Cargo builds:** an earlier observation blamed a Rust build's cold file reads for the same slowdown. Reading a 4–8 GiB file, once or twice, didn't reproduce it, while holding 14 GiB of memory did. The build's memory use was most likely the trigger, so the script tests memory, not file reads.
- **Background:** the original investigation is in [`report_qwen4-35b-a3b-UD-Q4_K_XL.md`](../../report_qwen4-35b-a3b-UD-Q4_K_XL.md).
