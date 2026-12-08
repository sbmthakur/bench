<!-- opened as draft 2026-12-08: https://github.com/ggml-org/llama.cpp/pull/34072 -->

=== branch ===
vulkan-rdna3-q-in-regs (from aa16847d7, fork: sbmthakur/llama.cpp)

=== commit message ===
vulkan: disable FA q_in_regs on discrete RDNA3 above head size 64

Assisted-by: Claude

=== PR title ===
vulkan: disable FA q_in_regs on discrete RDNA3 above head size 64

=== PR body ===
## Overview

Turn off `q_in_regs` in the coopmat1 flash attention path on discrete RDNA3 for head sizes above 64. On RADV it makes FA prefill slower there: on an RX 7900 XT, this change gives about +6% pp at 32K and +10% at 64K on a 27B with quantized KV, and 36-74% in `test-backend-ops perf` for head sizes 256, 512 and 576. Head size 64 still benefits from `q_in_regs`, so it keeps it.

`q_in_regs` came with #31323, which was measured on Strix Halo and the R9700. It is already off for the AMD proprietary driver (#32466), and UMA RDNA3 like Strix Halo mostly uses 32-row tiles, which skip it. This change leaves UMA and RDNA4 as they are, so it only affects discrete RDNA3 on the non-proprietary drivers (tested on RADV only):

https://github.com/ggml-org/llama.cpp/blob/aa16847d7c49c1094d076dc8e1cdd2413b485a98/ggml/src/ggml-vulkan/ggml-vulkan.cpp#L1389-L1392

## Additional information

Fixes the RADV part of #33241, see my measurements there. f16 KV with head size up to 256 takes the flip shader, which doesn't use `q_in_regs`, so it's unchanged; head sizes 512/576 (MLA) don't take it and gain the most. Plain decoding doesn't reach this path (fewer than 64 rows); I haven't measured speculative decoding, where folded verify batches can. Head sizes 96-192 were within 1% either way, so the cutoff could sit anywhere from 64 to 96. I can only test discrete RDNA3, which is why the condition is that narrow.

<details>
<summary>benchmarks and tests</summary>

RX 7900 XT 20 GB, mesa 26.3.1 (radv), linux 7.3.6, Qwen3.8-27B UD-Q4_K_M. master is aa16847d7, both built locally the same way. pp2048 t/s, `-r 3`, 2 interleaved rounds:

```
RADV_PERFTEST=nogttspill llama-bench -m Qwen3.8-27B-UD-Q4_K_M.gguf -ngl 99 -fa 1 -p 2048 -n 0 -r 3 -sm none -mg 0 -ctk q8_0 -ctv q4_0 -d 0,32768,65536
```

the f16 rows use `-ctk f16 -ctv f16 -d 0,32768`.

| kv, depth | master | this PR |
|---|---|---|
| q8_0/q4_0, d0 | 872.49 / 871.43 | 874.62 / 874.48 |
| q8_0/q4_0, d32768 | 484.95 / 485.67 | 513.93 / 513.75 |
| q8_0/q4_0, d65536 | 327.87 / 328.95 | 361.24 / 360.97 |
| f16/f16, d0 | 880.56 / 881.02 | 880.80 / 880.37 |
| f16/f16, d32768 | 562.92 / 562.51 | 562.69 / 562.50 |

`test-backend-ops perf -o FLASH_ATTN_EXT -b Vulkan0`, cases where `q_in_regs` applies, mean of 2 interleaved rounds, speedup vs master (positive is faster):

| head size, KV | cases | this PR |
|---|---|---|
| 64, q8_0 / q4_0 (nb=512) | 2 | -1.7% / -2.4% (master noise up to 5%) |
| 64, f16 | 37 | -2.0% to +0.6% |
| 256, q8_0 (nr23=[16,1], nb=512) | 2 | +36% / +40% |
| 512, f16 (nb=4096) | 12 | +49% to +74% |
| 576/512, f16 and q8_0 (nb=512/4096) | 15 | +45% to +74% |

Without the head size cutoff, the two head size 64 quantized cases were 20-21% slower, which is why it's there. In that earlier full FLASH_ATTN_EXT perf run (237 cases both builds completed), the remaining cases were within 1% except two decode cases: hsk=128 at 13 us (-3.8%, noisy) and hsk=576 nr23=[8,1] kv=8192 (+7.7%).

`test-backend-ops test -o FLASH_ATTN_EXT -b Vulkan0`: 6050/6050 passed.

`ctest -L main -E "test-opt|test-llama-archs"` (the ci set): 21/22 passed. `test-llama-context` fails the rollback check for `deepseek4-moe.gguf` ("replay logits mismatch at position 6") on master too, so it's unrelated.

`llama-perplexity` on wiki.test.raw, `-c 4096 --chunks 20 -fa on -ctk q8_0 -ctv q4_0`: 5.9399 +/- 0.07190 on both master and this PR.

</details>

## Requirements

- I have read and agree with the [contributing guidelines](https://github.com/ggml-org/llama.cpp/blob/master/CONTRIBUTING.md)
- AI usage disclosure: YES. Claude Code ran the benchmarks and tests on my machine, proposed the change and drafted this text. I reviewed the change and the results.

_Written with Claude_
