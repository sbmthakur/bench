# Experiment: llama.cpp #33241 on Linux/RADV, `q_in_regs` and Vulkan prefill at depth

Date: 2026-12-07. Issue: https://github.com/ggml-org/llama.cpp/issues/33241

## What we set out to do

The issue reports Vulkan prompt processing 19–40% slower at depth on an RX 7900 XTX since b12398 (#31323), on Windows with AMD's proprietary driver. The reporter traced it to `q_in_regs` (FA coopmat1 path caching Q in registers). Nobody had tested Linux/RADV, and the issue had no replies after nine days.

## What we understood from the code

- **#32466** (merged 2026-11-21, `362ac9297`) already turns `q_in_regs` off when `driver_id == eAmdProprietary`, the reporter's proposed fix. It was added for a driver crash, not this slowdown.
- **The reporter's newest build, b12530 (2026-11-19), predates it.** So the Windows regression is probably gone on current builds; only the reporter can confirm.
- **`q_in_regs` stays on for RADV.** With quantized KV (q8_0/q4_0) the flip shader doesn't apply (it needs `k_type == v_type`, f16/bf16), so the coopmat1 path with `q_in_regs` runs.
- **#31323 was measured only on Strix Halo and the R9700 (RDNA4).** No discrete RDNA3 data in the PR.

## What we did

Setup: RX 7900 XT 20 GB, Mesa 26.3.1 (RADV), Linux 7.3.6, Qwen3.8-27B UD-Q4_K_M (reporter: Q5_K_S). Reporter's command plus `-sm none -mg 0` (the iGPU is device 1) and `RADV_PERFTEST=nogttspill`:

```
llama-bench -m Qwen3.8-27B-UD-Q4_K_M.gguf -ngl 99 -fa 1 -ctk q8_0 -ctv q4_0 -p 2048 -n 0 -d 0,32768 -sm none -mg 0
```

1. **Official builds** ([`run.sh`](run.sh)), pp2048 t/s, 2 interleaved rounds:

   | build | d0 | d32768 |
   |---|---|---|
   | b12396 (before #31323) | 886.59 / 876.37 | 516.03 / 512.24 |
   | b12398 (#31323) | 872.11 / 870.22 | 484.49 / 484.25 |
   | b13043 (current) | 868.89 / 870.66 | 484.31 / 483.51 |

2. **Local build of 6606b17 (b13043) with an env switch** ([`q_in_regs-toggle.patch`](q_in_regs-toggle.patch), `GGML_VK_DISABLE_FA_Q_REGS`, same as the reporter's). Vulkan and SPIR-V headers were fetched into this folder rather than installed system-wide.

   To rebuild it: check out llama.cpp at `6606b17dd` into `llama.cpp/` next to the scripts, apply the patch, and build `llama-bench` with `-DGGML_VULKAN=ON`. Without system Vulkan headers, pass `-DVulkan_INCLUDE_DIR` pointing at [Vulkan-Headers](https://github.com/KhronosGroup/Vulkan-Headers) and `-DCMAKE_PREFIX_PATH` at an install of [SPIRV-Headers](https://github.com/KhronosGroup/SPIRV-Headers) (both `vulkan-sdk-1.4.363.0`). The official builds are the `ubuntu-vulkan-x64` release archives, expected under `~/.local/opt/llama-<build>-vulkan/`.

3. **Same binary, on vs off** ([`run-toggle.sh`](run-toggle.sh)):

   | variant | d0 | d32768 |
   |---|---|---|
   | official b13043 | 879.45 / 873.24 | 485.35 / 483.76 |
   | local, stock | 870.40 / 871.02 | 484.74 / 483.44 |
   | local, `q_in_regs` off | 874.08 / 873.91 | 513.08 / 511.25 |

## Outcome

- `q_in_regs` is the cause on RADV too: off restores d32768 by 5.8% to the b12396 level, and is no slower at d0.
- The loss is smaller than on Windows (−5.8% vs −18.8% on the same model at 32K) but in the same direction.
- Local stock matches the official build within about 1%. The local build reports `KHR_coopmat_m1` vs the official `KHR_coopmat`, likely because of the shader compiler it was built with; the on/off comparison uses one binary.

## Follow-up: f16 KV and 64K depth

[`run-f16-64k.sh`](run-f16-64k.sh), same setup, `-r 3`, 2 interleaved rounds, pp2048 t/s:

| KV, depth | b12396 | local, stock | local, `q_in_regs` off |
|---|---|---|---|
| q8_0/q4_0, d65536 | 361.46 / 361.28 | 328.78 / 328.44 | 360.33 / 360.22 |
| f16/f16, d0 | 893.75 / 879.76 | 882.98 / 878.52 | 879.51 / 881.99 |
| f16/f16, d32768 | 562.98 / 559.27 | 563.16 / 563.22 | 562.16 / 562.37 |

- **The loss grows with depth:** −5.8% at 32K, −9.1% at 64K with quantized KV. Turning `q_in_regs` off recovers it fully (+9.6% at 64K, within 0.3% of b12396).
- **f16 KV is unaffected on RADV:** all three match within 1% at 32K, and the switch changes nothing, consistent with f16 taking the flip shader. The reporter's −35% f16 case looks Windows-only.

## Not covered

- **Depth beyond 64K:** the reporter's loss reached −40% at 128K.
- **MoE models:** the reporter's 35B-A3B doesn't fit on 20 GB without CPU offload, which would add noise.
- **RDNA4 and Strix Halo:** where #31323 helped. So whether a discrete-RDNA3 exclusion is the right fix is for maintainers.
- **Single runs per round:** two rounds each, each llama-bench call 5 repetitions.

## Status

Posted 2026-12-07: https://github.com/ggml-org/llama.cpp/issues/33241#issuecomment-7503916533 (text in [`comment.md`](comment.md)).

PR opened 2026-12-08 as a draft, marked ready for review the same day: https://github.com/ggml-org/llama.cpp/pull/34072

## Fix branch

Branch `vulkan-rdna3-q-in-regs` on https://github.com/sbmthakur/llama.cpp, based on master `aa16847d7`. Diff in [`pr/fix.patch`](pr/fix.patch); PR text in [`pr/pr-draft.md`](pr/pr-draft.md). Files are in [`pr/`](pr/); the scripts expect the two source trees (`llama.cpp`, `llama.cpp-master`) next to them.

1. **First version:** `q_in_regs` off on discrete RDNA3 (`AMD_RDNA3 && !uma`). `llama-bench` ([`run-pr.sh`](pr/run-pr.sh)) matched the toggle results.
2. **`test-backend-ops perf` caught a regression** ([`run-perf.sh`](pr/run-perf.sh), [`compare-perf.py`](pr/compare-perf.py)). On the full FLASH_ATTN_EXT perf set the first version was 38-76% faster for head sizes 256, 512 and 576, but 20-21% slower for head size 64 with q8_0/q4_0 KV. f16 KV at 512/576 is affected too: the flip shader only covers head sizes up to 256.
3. **Second version:** keep `q_in_regs` for `hsk <= 64`. Head size 64 is now within noise of master, the other gains stay ([`run-perf-v2.sh`](pr/run-perf-v2.sh)), and `llama-bench` is unchanged from the first version ([`run-pr-v2.sh`](pr/run-pr-v2.sh)): +6% at 32K, +10% at 64K with q8_0/q4_0 KV.
4. **Checks on the second version:** FLASH_ATTN_EXT correctness 6050/6050, perplexity identical to master (5.9399), ctest CI set 21/22 ([`ctest-patched-v2.log`](pr/ctest-patched-v2.log); `test-llama-context` fails for `deepseek4-moe.gguf` on master too), editorconfig-checker and the code-style check clean. The full `ci/run.sh` was not run: it stops early without `git-lfs`, and the change only affects FA, which the checks above cover.

**Master hangs the full perf run.** In all three full runs, master stopped at the same point with a GPU compute ring timeout (the kernel reset only that queue). The next case, head size 512 at kv=65536 with nb=4096, takes 1.96 s per run on the fix, and master is about 1.5x slower at that size, so it likely just exceeds the GPU job timeout. Not confirmed, and not mentioned in the PR. The first full run used `--output csv`, which has no timings; its files are in `pr/logs-perf/csv-run1/`.
