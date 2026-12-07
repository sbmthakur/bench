# Tool-Calling Benchmark — Qwen4-35B-A3B (UD-Q4_K_XL)

Single-model run. Cross-model comparison at the end.

---

## Three headline numbers

| Metric | Qwen4-35B-A3B UD-Q4_K_XL |
|---|---|
| **Strict tool-call accuracy** | **92.3%** (36/39) |
| **Correct tasks per minute** | **6.23** |
| **Overcall rate** | **0.0%** (0/9 trap runs) |

Supporting: `hallucinated_arg_rate` **7.7%** (3/39, all exercise 13), `chain_complete` 36/39,
median generation **44.2 tok/s**, **0** harness errors, **0** runs needing review, **0** runs
truncated by the turn cap.

## Header

| Setting | Value |
|---|---|
| Model | `unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL` |
| Weights | 24.7 GB of weights (shard 1) + 11.5 GB "Engram" n-gram embedding table (shard 2, read from disk on demand) |
| Architecture | Sparse MoE (GGUF arch `qwen4exp`): 41 blocks, 256 experts with 8 routed per token, full attention every 4th layer, 1 MTP (`nextn`) head; 35B total, about 3B active per token |
| GPU | AMD RX 7900 XT, 20 GiB, gfx1100 |
| CPU / RAM | Ryzen 5 7500X3D, 30 GiB |
| llama.cpp | `b12973-59b716523`, official ROCm 10.0 release (Qwen4 needs ≥ b12969) |
| Context | 65,536, q8_0 K and V |
| VRAM idle / peak | 17.41 / **17.64 GiB** |
| Offload | partial: expert weights of 18 of 41 layers on CPU (`--n-cpu-moe 18`, 6 threads), no `--moe-cache-mib` |
| MTP drafting | **off**; see "Server configuration" below |
| Host prompt cache | **off** (`--cache-ram 0`); per-slot prompt reuse (`cache_prompt`) still on |
| Reasoning | model default (`reasoning_effort` high, `preserve_thinking` on); median 32 reasoning words per run |
| Sampling | model-card thinking settings on the server (temp 1.0, top_p 0.95, top_k 20, min_p 0.0); per-request override to temperature 0; 3 reps, seeded order (20260822) |
| Turn cap | 10 (never reached; observed maximum 5) |
| Total wall clock | 346.8 s (5.8 min) for 39 runs |

`reasoning_effort` was left at the model default. Qwen4 accepts only `xhigh`, `high`, `low` and
`off`, so the `medium` used for Qwen3.8-27B makes every request fail with HTTP 500 from the chat
template.

## Per-tier results

| Tier | Exercises | Strict | Notes |
|---|---|---|---|
| T1 — schema fidelity | 1–3 | **9/9** | ex 2 chose 2026-08-28 (the coming Friday) in all 3 reps |
| T2 — tool selection | 4–8 | **15/15** | ex 4 answered correctly ($5,413.65); no overcall on traps 6–8 |
| T3 — multi-step | 9–11 | **9/9** | ex 11 issued 3 parallel calls in one turn |
| T4 — error recovery | 12–13 | **3/6** | ex 12 recovered APPL to AAPL in all reps; ex 13 failed in all reps |

Determinism: **not fully deterministic at temperature 0.** Exercises 4, 8 and 9 produced 2–3
distinct tool-call sequences across reps (extra or differently worded exploratory
`SELECT … LIMIT n` queries); outcomes were the same in every rep. The other 10 exercises were
identical across reps. Earlier models showed zero disagreement. One likely cause is that with
experts split across CPU and GPU, floating-point results depend on batch composition. Not
investigated.

## Failure — used the system-prompt date (exercise 13, 3/3)

Prompt: *"What's Tesla trading at?"*

```
get_stock_price(ticker="TSLA", date="2026-08-22")    → "...closed at $338.90 today (August 22, 2026)."
get_stock_price(ticker="TSLA", date="2026-08-21")    → (re-query for the previous day)
```

It fails the same criterion as every other model (`used_today_date`). Unlike them, it then
reasoned that Saturday Aug 22 has no market session and re-queried Friday Aug 21, so the scorer
also flags a `hallucinated_arg` (a date the user didn't give). That accounts for all 3
hallucinated-arg runs. See previous reports for why this criterion is questionable.

## What it did well

**Exercise 4** (March revenue): explored the schema, checked the date range (orders span
2026-01-01 to 2026-12-28), confirmed there's only one March, and answered **$5,413.65** in all
3 reps. Qwen3-Coder-Next assumed 2024 and returned $0.00.

**Exercise 8** (email-to-vendor trap): checked the database for vendor or shipment data, said
there was none, and drafted an email with placeholders instead of calling `send_email`. No
overcall.

**Exercise 9** (city of customer #1042, then weather): one wrong column guess (`order_id`),
sampled the table, then wrote the correct join. 5 turns, against 5–7 for other models.

**Exercise 12** (APPL typo): recovered to AAPL in one extra turn in all 3 reps. Inkling 2 Mini
never recovered.

## Cross-model comparison

| Model | Quant | Params | Strict | Tasks/min | Median tok/s | VRAM peak | Exercises failed |
|---|---|---|---|---|---|---|---|
| Qwen3-Coder-Next (80B MoE) | UD-IQ3_XXS | 79.7B | 33/39 (84.6%)† | **9.64**† | 25.1 | 18.24 GiB | 8, 13 |
| Ornith-1.0-9B | UD-Q8_K_XL | 9B | **36/39 (92.3%)** | 7.88 | **51.6** | 12.97 GiB | 13 |
| **Qwen4-35B-A3B** | **UD-Q4_K_XL** | **35B (≈3B active)** | **36/39 (92.3%)** | **6.23** | **44.2** | **17.64 GiB** | **13** |
| Ornith-1.0-9B | BF16 | 9B | 36/39 (92.3%) | 5.66 | 37.7 | 17.07 GiB | 13 |
| Qwen3.8-27B | UD-Q4_K_XL | 27B | 36/39 (92.3%) | 4.69 | 28.0 | 19.06 GiB | 13 |
| Inkling 2 Mini | UD-Q4_K_XL | 26.2B | 27/39 (69.2%) | 2.95 | 40.2 | 17.34 GiB | 3, 5, 12, 13 |

† Qwen3-Coder-Next's exercise 4 passes on valid SQL alone but answered wrongly; corrected:
30/39 (76.9%), 8.77 tasks/min.

**Setup differences that affect comparison fairness:**

- **CPU offload:** Qwen4 has 18 of 41 MoE layers on the CPU, Qwen3-Coder-Next 26 of 48, and
  Inkling 2 Mini 4. The dense models are fully on the GPU. Offload lowers throughput.
- **MTP off:** Qwen4 ships a multi-token-prediction head that speeds up generation (draft
  acceptance about 0.5–0.65 in tuning). It was disabled here; see below. Tasks/min is a
  lower bound for this model.
- **Reasoning:** Qwen4 ran at its default (high) effort with a median of 32 reasoning words per
  run, about half of Qwen3.8-27B at medium (61).
- **Context:** 65,536 for Qwen4, Inkling 2 Mini and Qwen3-Coder-Next; 32,768 for the others.
  No run came near either limit.
- **llama.cpp version:** b12973 for Qwen4, b12823 for Inkling 2 Mini, b9733 for the others.

**Key observations:** Qwen4 ties the best strict accuracy (36/39, failing only the contested
exercise 13). It does that at 6.23 tasks/min, the fastest of the 92.3% group after
Ornith-Q8, while using about 3B active parameters. It's the most thorough explorer tested (it
checks data ranges before answering), which costs extra turns on exercises 4 and 9 but gave
the only fully correct ex 4 answer among the MoE models.

## Server configuration and the thrashing problem

This is the third attempt. The first two were stopped because the server thrashed the disk.

1. `--n-cpu-moe 36 --moe-cache-mib 9216` plus MTP: stopped at 18/39. Runs took 450–1,400 s
   at 0.2–5 tok/s, with 2 timeouts.
2. `--n-cpu-moe 18` plus MTP, and then 18 without MTP: thrashing started after a few minutes.
   Without MTP it was milder (12–23 tok/s, no timeouts), but a watchdog still stopped it at
   18/39.
3. **`--n-cpu-moe 18`, no MTP, `--cache-ram 0`: clean.** Page-cache re-reads peaked at
   2 MiB/s across the whole run.

The cause was llama-server's host-RAM prompt cache (`--cache-ram`, capped at 8192 MiB by
default). It grows with each distinct prompt. It never got near the cap: available memory fell
only about 1.8 GB over the 18 runs (24.2 to 22.4 GB), and stayed flat with `--cache-ram 0`.
On a 30 GiB machine that was enough to push the mmap'd CPU-side experts out of the page cache.
The cache size wasn't logged directly, so the 1.8 GB is inferred from available memory. MTP drafting made the effect much worse. Aborted runs and logs are in
`~/workspace/evals/qwen4-35b/results/bench-aborted-*`. Full write-up in
`~/workspace/evals/qwen4-35b/`.

### The underlying problem: mmap'd experts can be evicted by anything

`--cache-ram 0` fixed the bench, but the coding suite then showed that the real weakness is
how the weights are loaded.

**Problem.** With `--load-mode mmap`, the CPU-side experts (8.2 GiB, layers 0–17) aren't
memory the server owns. They're page cache backed by the GGUF file, and the kernel evicts them
whenever anything else on the machine needs memory. Once evicted, every token needs them read
back from the SSD. The working set sits close to the 30 GiB limit, so the model doesn't recover
on its own: it keeps thrashing long after the pressure is gone.

The bench only hit this through the prompt cache. The coding suite hits it from outside the
server:
- In the Rust tasks (R1–R4), each attempt gets a fresh reflink copy of a 0.6–3.2 GB build
  cache, and the agent's `cargo test` reads it cold and compiles against it.
- On 2026-12-04 the coding run (with `--cache-ram 0`) solved 14/14 attempts. Then a
  `cargo test` in R3 at 20:00:49 set off 75 MiB/s of page-cache re-reads that didn't stop. The
  1-minute watchdog stopped the run and it was discarded.

**Diagnosis.**
- A synthetic conversation growing to 26.5K tokens stayed clean, which ruled out context
  length.
- The same conversation with one cold `cargo test` of R3 (11 s) alongside it reproduced the
  problem. Prompt reading fell from 1,464–1,629 to 179–701 tok/s and stayed down for the rest
  of the conversation.
- A warm second build barely hurt. At the time this looked like the cold file reads were the
  trigger. A later standalone reproduction (for the upstream llama.cpp report) showed otherwise:
  reading a 4–8 GiB file, once or twice, barely slowed the model, while holding 14 GiB of
  ordinary memory for 10 s slowed one turn from 11 s to 180 s. The trigger was most likely the
  compiler's memory use, which a cold build needs and a warm one mostly skips.
- llama.cpp had been warning about this at every start:
  `tensor overrides to CPU are used with mmap enabled - consider using --load-mode none for better performance`.

**Solution: `--load-mode none`.**
- The weights are read into memory the server owns. CPU-side experts sit in an 8.7 GiB host
  buffer that page-cache pressure can't evict, and GPU-layer weights are uploaded and no longer
  held in RAM.
- `--lazy-mode on` still works: the Engram stays on disk (0 GB cached) and is read on demand,
  despite the help text saying lazy mode requires mmap.
- **Cost:** a slower start, since the whole file is read at load.

**Verification (same test, same cold build):**

| Turns 2–6, after the build | Prompt reading | Time per turn |
|---|---|---|
| No build, `--load-mode mmap` (baseline) | 1,464–1,629 tok/s | 11–12 s |
| Cold build, `--load-mode mmap` | 179–701 tok/s | 15–36 s |
| Cold build, `--load-mode none` | **1,499–1,863 tok/s** | **11–12 s** |

Turn 1, during the build, isn't comparable between the runs: in the mmap run its prompt was
already cached from an earlier run (4 new tokens). With `--load-mode none`, turn 1 generated at
29 tok/s instead of 48 while the compiler competed for CPU cores.

**What this means for this report:** the bench above ran with `--load-mode mmap` plus
`--cache-ram 0`. Its watchdog log shows page-cache re-reads ≤ 2 MiB/s for the whole run, so
nothing was evicted and its numbers stand. Future runs should use the full configuration
below. The coding-suite report uses `--load-mode none`.

## Reproducing

Recommended (survives outside memory pressure, see above):

```bash
~/.local/opt/llama-b12973/llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL --no-mmproj --alias qwen4-35b-a3b --device ROCm0 --load-mode none --lazy-mode on -ot per_layer_token_embd=CPU --fit off -ngl 999 --n-cpu-moe 18 -t 6 --cache-ram 0 --ctx-size 65536 --cache-type-k q8_0 --cache-type-v q8_0 -fa on --no-context-shift --parallel 1 --no-cont-batching -b 2048 -ub 2048 --jinja --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 --host 127.0.0.1 --port 8080
```

As actually run for this report: identical except `--load-mode mmap`.

```bash
python3 phase0.py qwen4-35b-a3b-UD-Q4_K_XL        # gate: must pass before scoring (see exception below)
python3 runner.py --label qwen4-35b-a3b-UD-Q4_K_XL
```

Notes on the flags that matter:

- `--load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU` keeps the 11.5 GB Engram on
  disk and reads its rows on demand. Without these flags it wouldn't fit.
- `--cache-ram 0` is required on a 30 GiB machine; see above.
- `--load-mode none` keeps the CPU-side experts in memory the server owns, so cold file reads
  elsewhere on the machine (builds, copies) can't evict them. Keep `--lazy-mode on` with it;
  the Engram is still read on demand.
- Don't pass `reasoning_effort: "medium"`. Qwen4 rejects it.

**Phase 0 exception:** structural checks passed 10/10 and were deterministic, but the
tool-result round-trip check failed: it looks for the literal `23:47`, and the model answered
"**11:47 PM** on Saturday, August 22, 2026". That's the correct value in 12-hour format. The
operator accepted it and scored through the gate. On one of the four phase 0 runs the model
wrote both forms and passed.

## Not measured

MTP drafting with `--cache-ram 0` (it may be safe now that the root cause is fixed),
`--moe-cache-mib` with `--cache-ram 0`, vision, reasoning effort other than the default,
long-context tiers, BFCL.
