linux/radv data on discrete rdna3, since the issue only covers the windows driver.

two things. first, #32466 (merged nov 21) already turns `q_in_regs` off for the amd proprietary driver, and b12530 predates it, so the windows numbers above should be back on a current build. worth a retest. second, `q_in_regs` is still on for radv, and with your q8_0/q4_0 kv it costs about 6% at 32K and 9% at 64K there. f16 kv isn't affected.

RX 7900 XT 20 GB, mesa 26.3.1 (radv), linux 7.3.6, Qwen3.8-27B UD-Q4_K_M, same command as above plus `-sm none -mg 0` (the igpu is device 1) and `RADV_PERFTEST=nogttspill`:

```
RADV_PERFTEST=nogttspill llama-bench -m Qwen3.8-27B-UD-Q4_K_M.gguf -ngl 99 -fa 1 -ctk q8_0 -ctv q4_0 -p 2048 -n 0 -d 0,32768 -sm none -mg 0
```

official vulkan release builds, pp2048 t/s, 2 interleaved rounds:

| build | d0 | d32768 |
|---|---|---|
| b12396 | 886.59 / 876.37 | 516.03 / 512.24 |
| b12398 (#31323) | 872.11 / 870.22 | 484.49 / 484.25 |
| b13043 | 868.89 / 870.66 | 484.31 / 483.51 |

local build of 6606b17 (b13043) with the same env gate you used, same binary, 2 interleaved rounds:

| variant | d0 | d32768 |
|---|---|---|
| official b13043 | 879.45 / 873.24 | 485.35 / 483.76 |
| local, stock | 870.40 / 871.02 | 484.74 / 483.44 |
| local, `q_in_regs` off | 874.08 / 873.91 | 513.08 / 511.25 |

turning `q_in_regs` off brings d32768 back to the b12396 level (+6%) and doesn't cost anything at d0. smaller than the windows loss (-19% on the same model at 32K), but the same direction.

deeper context and f16 kv, same setup, `-r 3`, 2 interleaved rounds:

| kv, depth | b12396 | local, stock | local, `q_in_regs` off |
|---|---|---|---|
| q8_0/q4_0, d65536 | 361.46 / 361.28 | 328.78 / 328.44 | 360.33 / 360.22 |
| f16/f16, d0 | 893.75 / 879.76 | 882.98 / 878.52 | 879.51 / 881.99 |
| f16/f16, d32768 | 562.98 / 559.27 | 563.16 / 563.22 | 562.16 / 562.37 |

so the loss grows with depth like yours, -6% at 32K and -9% at 64K with quantized kv, and `q_in_regs` off recovers both. with f16 kv all three match, which fits f16 taking the flip shader on radv, where `q_in_regs` isn't used. your f16 loss (-27% on the 27B at 32K) looks windows-only.

#31323 was measured on strix halo and the r9700, so discrete rdna3 may just not benefit from `q_in_regs` on either driver. i can't test rdna4 or strix halo, so i can't say whether a discrete-rdna3 exclusion is the right cut. happy to test a patch on this card.

one difference: my local build reports `matrix cores: KHR_coopmat_m1` and the official release `KHR_coopmat`, i think because of the glslc it was built with. local stock matches the official build within about 1%, and the on/off comparison is the same binary.

_Written with Claude_
