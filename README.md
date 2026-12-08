# Tool-Calling Benchmark

A tight tool-calling eval for **open-weight models** run on personal AMD hardware
(RX 7900 XT, 20 GB, ROCm / `llama.cpp-hip`). Thirteen exercises drive real agentic
conversations against an OpenAI-compatible endpoint; tool calls are dispatched through a
deterministic mock toolset. Headline metric is **correct tasks per minute**, not accuracy alone.

## Layout

| File | Role |
|---|---|
| `mock_tools.py` | 6 deterministic tools (seeded SQLite, no network/clock/randomness) |
| `exercises.py` | 13 prompts (verbatim from the spec) + auto-scorers |
| `runner.py` | Agentic loop, scoring, JSONL output |
| `phase0.py` | Mandatory sanity gate — must pass before scoring |
| `runs_*.jsonl` | Per-run calls + timings (39 runs per model) |
| `phase0_*.jsonl` | Gate record |
| `report_*.md` | Per-model results, config findings, and reproduction steps |
| `tool-calling-benchmark.md` | The spec: 13 verbatim prompts + ground-truth values |

## Requirements

- Python 3 (standard library only)
- `rocm-smi` on `PATH` (for VRAM sampling)
- A `llama-server` instance serving the target model at `http://localhost:8080`

## Run

1. Start the server (exact command and flag rationale in each `report_*.md` → Reproducing):

   ```bash
   llama-server -hf <your-model> --jinja --temp 0 --parallel 1 --host 127.0.0.1 --port 8080 ...
   ```

2. Pass the sanity gate:

   ```bash
   python3 phase0.py <label>
   ```

3. Run the suite:

   ```bash
   python3 runner.py --label <label>
   ```

Output: `runs_<label>.jsonl` (one record per run) and a scored summary.

## Results so far

All runs: 13 exercises x 3 reps = 39 runs, temperature 0, seeded order, turn cap 10,
on a single RX 7900 XT (20 GB). Unless noted, 32K context and fully GPU-resident.

| Model | Quant | Strict | Correct tasks/min | Median tok/s | VRAM peak |
|---|---|---|---|---|---|
| Qwen3-Coder-Next (80B MoE)\* | UD-IQ3_XXS | 33/39 (84.6%)† | **9.64**† | 25.1 | 18.24 GiB |
| Ornith-1.0-9B | UD-Q8_K_XL | 36/39 (92.3%) | **7.88** | 51.6 | 12.97 GiB |
| Qwen4-35B-A3B (35B MoE)‡ | UD-Q4_K_XL | 36/39 (92.3%) | 6.23 | 44.2 | 17.64 GiB |
| Ornith-1.0-9B | BF16 | 36/39 (92.3%) | 5.66 | 37.7 | 17.07 GiB |
| Qwen3.8-27B | UD-Q4_K_XL | 36/39 (92.3%) | 4.69 | 28.0 | 19.06 GiB |
| Inkling 2 Mini (26B MoE)‡ | UD-Q4_K_XL | 27/39 (69.2%) | 2.95 | 40.2 | 17.34 GiB |

\* 64K context, expert weights of 26/48 layers offloaded to CPU (`--n-cpu-moe 26`).
† Exercise 4 counts as passing on valid SQL alone, but this model answered it wrongly in all 3
reps. Requiring the correct value gives 30/39 (76.9%) and 8.77 tasks/min.
‡ 64K context, partial CPU offload of expert weights (Qwen4: 18/41 layers with `--load-mode none
--cache-ram 0`; Inkling: 4 layers). See their reports for the settings needed on a 30 GB RAM machine.

No run was truncated by the turn cap. Every model except Qwen3-Coder-Next has a 0.0% overcall rate;
Qwen3-Coder-Next has **33.3%**. It *sent* the email that exercise 8 asks it to draft, in all 3
reps, to a made-up address with a made-up order number.

**Read the accuracy column with care.** Four rows score 92.3%, failing the same
single exercise the same way (exercise 13, where the model uses the date supplied in the
system prompt instead of asking for one). Every model tested fails exercise 13. Qwen3-Coder-Next
is the first to also fail exercises 8 and 4, which is the first time the accuracy axis has
separated models. Its lead on `correct tasks/min` comes from never reasoning and replying
tersely, not from better tool use. See the per-model reports for the full breakdown and the
argument that exercise 13's pass criterion is itself questionable.

## Experiments

One-off investigations that aren't part of the benchmark suite:

- [`experiments/qwen4-vision-offload/`](experiments/qwen4-vision-offload/): where to put Qwen4-35B-A3B's vision projector on a 20 GB GPU, and how many expert layers to move to the CPU to make room. Answer: projector on the GPU, 23 of 41 layers' experts on the CPU.
- [`experiments/llamacpp-mmap-eviction/`](experiments/llamacpp-mmap-eviction/): reproduction for an upstream llama.cpp report. With `--n-cpu-moe` and mmap, the default `--cache-ram` evicts the CPU-side experts on a RAM-tight machine; `--cache-ram 0` or `--load-mode none` fixes it.
- [`experiments/llamacpp-scoreboard-7900xt/`](experiments/llamacpp-scoreboard-7900xt/): RX 7900 XT results for llama.cpp's ROCm and Vulkan scoreboards on a current build. 4–30% faster than the card's existing rows; the two backends are within about 3% of each other.
- [`experiments/llamacpp-33241-radv-q-in-regs/`](experiments/llamacpp-33241-radv-q-in-regs/): Linux/RADV data for llama.cpp #33241. On a 7900 XT, `q_in_regs` (#31323) slows Vulkan prompt processing by 6% at 32K and 9% at 64K with quantized KV; f16 KV is unaffected.

## Known limitations

- **Exercises 6 and 7 are weak overcall traps.** They are general-knowledge questions with no
  plausibly applicable tool, so passing them shows little. Exercise 8 (draft an email with
  `send_email` offered) is the only strong trap of the three.
- **Exercise 4 passes on valid SQL alone.** `strict_correct` doesn't require the ground-truth
  value (5413.65); a wrong answer is only visible in `chain_complete`. Qwen3-Coder-Next assumed
  the year was 2024 and answered $0.00 while still scoring a pass.
- **Exercise 8's scorer is heuristic.** It checks for draft markers ("subject", "dear",
  "regards") in a reply over 120 characters; a reply that merely asks about a subject line
  could match. Both models happened to write genuine drafts.
- **`hallucinated_arg` is evaluated on exercise 13 only**, and only for the `date` argument of
  `get_stock_price`. It is not a suite-wide measure.
- An earlier revision used a turn cap of 6, which truncated three Qwen3.8-27B runs mid-chain
  while still scoring them as passes. The cap is now 10 and `chain_complete` returns false for
  any run that exhausts it. All results here are post-fix.
