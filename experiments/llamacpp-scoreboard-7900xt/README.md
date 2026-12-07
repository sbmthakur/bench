# Experiment: RX 7900 XT on llama.cpp's ROCm and Vulkan scoreboards

**Question:** llama.cpp keeps community scoreboards for [ROCm (#15021)](https://github.com/ggml-org/llama.cpp/discussions/15021) and [Vulkan (#10879)](https://github.com/ggml-org/llama.cpp/discussions/10879), both measured on Llama 2 7B Q4_0. Their RX 7900 XT rows date from commits `1e15bfd` (ROCm) and `71e74a3` (Vulkan). How does the card do on a current build, and which backend is faster on it?

**Answer:** all four results beat the existing rows, by 4–30%. On the same build the two backends are within about 3% of each other: Vulkan generates about 3% faster, and prompt processing goes to ROCm without flash attention and to Vulkan with it.

Date: 2026-12-07.

## Setup

| | |
|---|---|
| Model | [`llama-2-7b.Q4_0.gguf`](https://huggingface.co/TheBloke/Llama-2-7B-GGUF/resolve/main/llama-2-7b.Q4_0.gguf), sha256 `78b8f977…d24d48`, matching Hugging Face |
| Hardware | RX 7900 XT (20 GB), Ryzen 5 7500X3D, 30 GB RAM |
| llama.cpp | b13043 (`6606b17dd`), the official ROCm 10.0 and Vulkan release binaries, both checksum-verified |
| Software | Linux 7.3.6, Mesa 26.3.1 (RADV) |

## Method

[`run.sh`](run.sh) runs each thread's command, alternating ROCm and Vulkan three times:

```bash
llama-bench -m llama-2-7b.Q4_0.gguf -ngl 99 -fa 0,1 -sm none -mg 0                               # ROCm
RADV_PERFTEST=nogttspill llama-bench -m llama-2-7b.Q4_0.gguf -ngl 100 -fa 0,1 -sm none -mg 0     # Vulkan
```

- **`-sm none -mg 0`:** both backends also see the CPU's integrated graphics as a second GPU, and the threads ask for a single GPU in that case. A first run without these flags was discarded.
- **`RADV_PERFTEST=nogttspill`:** recommended by the Vulkan thread for RADV.

Each llama-bench call repeats every test 5 times and reports mean ± standard deviation. The tables give the median of the three calls. Logs are in [`logs/`](logs/).

## Results

| Backend, flash attention | pp512 t/s | tg128 t/s | Old row (pp512 / tg128) | Change |
|---|---|---|---|---|
| ROCm, off | 3445.11 ± 48.86 | 130.12 ± 0.04 | 3098.38 / 116.15 | +11% / +12% |
| ROCm, on | 3395.94 ± 6.34 | 134.12 ± 0.09 | 3261.75 / 112.30 | +4% / +19% |
| Vulkan, off | 3358.47 ± 30.89 | 134.04 ± 0.03 | 2941.58 / 123.18 | +14% / +9% |
| Vulkan, on | 3510.39 ± 33.67 | 138.24 ± 0.05 | 2701.13 / 120.62 | +30% / +15% |

Across the three calls, tg128 varied by under 0.3% and pp512 by under 1%.

## Findings

1. **The card is 4–30% faster than its scoreboard rows** on a current build, on both backends.
2. **Vulkan generates about 3% faster than ROCm**, with or without flash attention.
3. **Prompt processing is a split:** ROCm leads by 2.6% without flash attention, Vulkan by 3.4% with it. Flash attention helps Vulkan's prompt processing by 4.5% and costs ROCm's 1.4%.

## Caveats

- **One card, one day.** Driver, board and cooling can move results by a few percent.
- **Llama 2 7B Q4_0 is a small dense model.** The scoreboards use it for comparability. It says little about MoE models or long contexts.
