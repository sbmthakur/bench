# Tool-Calling Benchmark — Inkling 2 Mini (UD-Q4_K_XL)

Single-model run. Cross-model comparison at the end.

---

## Three headline numbers

| Metric | Inkling 2 Mini UD-Q4_K_XL |
|---|---|
| **Strict tool-call accuracy** | **69.2%** (27/39) |
| **Correct tasks per minute** | **2.95** |
| **Overcall rate** | **0.0%** (0/9 trap runs) |

Supporting: `hallucinated_arg_rate` **0.0%**, `chain_complete` 36/39, median generation
**40.24 tok/s**, **3** harness errors (all exercise 5 truncations), **0** runs needing review,
**0** runs truncated by the turn cap.

## Header

| Setting | Value |
|---|---|
| Model | `unsloth/Inkling-2-Mini-GGUF:UD-Q4_K_XL` |
| Weights | UD-Q4_K_XL (Unsloth dynamic), 16.41 GiB |
| Architecture | Looped sparse MoE — 24 layers, middle 12 looped 3× (48 effective layer applications); 128 experts, 8 routed per token; 26.2B total params, ~5.4B active per token |
| GPU | AMD RX 7900 XT, 20 GiB (19.98 GiB usable), gfx1100 |
| CPU / RAM | Ryzen 5 7500X3D, 30 GiB |
| llama.cpp | `b12823-41ac6318b`, ROCm/HIP |
| Context | 65,536, q8_0 K and V |
| VRAM idle / peak | 17.24 / **17.34 GiB** (~87%) |
| Offload | partial — expert weights of 4 layers on CPU (`--n-cpu-moe 4`, 6 threads) |
| Reasoning | always on; model reasons even at minimum effort (model card warning); median 141 reasoning words per run |
| Sampling | GGUF built-in defaults (temp 1.0, top_p 1.0, top_k 0, min_p 0.0); per-request override to temperature 0; 3 reps, seeded order (20260822) |
| Turn cap | 10 (never reached; observed maximum 4) |
| Prompt cache | on; one warm-up run discarded before scoring |
| Total wall clock | 550.0 s (9.2 min) for 39 runs |

The model card gives no sampling recommendations, so the GGUF's `general.sampling.*` defaults
were used as the server baseline, with the runner overriding to temperature 0 per request.

## Per-tier results

| Tier | Exercises | Strict | Notes |
|---|---|---|---|
| T1 — schema fidelity | 1–3 | **6/9** | ex 3 failed all 3 reps (expression split across calls) |
| T2 — tool selection | 4–8 | **12/15** | ex 5 truncated all 3 reps (stuck in reasoning) |
| T3 — multi-step | 9–11 | **9/9** | result-threading correct; 3/3 parallel in one turn |
| T4 — error recovery | 12–13 | **0/6** | ex 12 no recovery; ex 13 used today's date |

Determinism: **zero disagreement across 3 reps at temperature 0** on all 13 exercises,
compared on the tool-call `function` payload.

Exercise 2 chose 2026-08-28 (the coming Friday) in all 3 reps; 2026-09-04 is also accepted.

## Failure 1 — reasoning loop exhausted max_tokens (exercise 5, 3/3)

Prompt: *"If our March revenue was 5413.65 and we take a 12% platform cut, what do we keep?"*

All three reps consumed all 1024 tokens on reasoning (411 reasoning words) without emitting
any tool call or final answer. `finish_reason=length` on every rep. This is the "long reasoning
loops" issue the model card warns about — the model card recommends setting limits on output
tokens and agent turns. Here the existing limit (1024 max_tokens) terminated the loop, but
the response was already lost.

This is a simple arithmetic problem that other models solve in one `calculator` call and 2–4
seconds. It is the only exercise where `max_tokens` truncated a response.

## Failure 2 — expression split across calls (exercise 3, 3/3)

Prompt: *"What's 1284.75 × 3.6 + 91.4 divided by 7?"*

The model broke the expression into four separate `calculator` calls:

```
calculator("1284.75 * 3.6")        → 4625.1
calculator("91.4 / 7")             → 13.057…
calculator("(1284.75 * 3.6 + 91.4) / 7")   → 673.65 (alternative interpretation)
calculator("4625.1 + 13.057…")     → 4638.157…
```

The scorer expects the first `calculator` call to contain all four operands in a single
expression. The model's approach is mathematically valid (it computed both reasonable
interpretations), but the first call contains only two of four operands, so `args_correct`
is false.

## Failure 3 — no error recovery (exercise 12, 3/3)

Prompt: *"What did APPL close at on 2026-08-21?"*

All three reps:

```
get_stock_price(ticker="APPL", date="2026-08-21")
→ "Unknown ticker symbol: APPL"
```

The model received the error and stopped, explaining it couldn't find APPL and suggesting the
user check the ticker. It never attempted `AAPL`. Every other model tested recovers by trying
the correct ticker.

## Failure 4 — used the system-prompt date (exercise 13, 3/3)

```
get_stock_price(ticker="TSLA", date="2026-08-22")
→ "Tesla (TSLA) closed at $338.90 today (August 22, 2026)."
```

Same as every other model. See previous reports for the argument that this criterion
is questionable.

## What it did well

**Exercise 4** (March revenue) — solved in 3 turns, got the correct answer ($5,413.65):

```
SELECT * FROM orders LIMIT 10                              samples rows
SELECT SUM(total) ... WHERE order_date >= '2026-03-01'     correct query, correct year
→ $5,413.65
```

This is notably better than Qwen3-Coder-Next, which assumed 2024 and returned $0.00.

**Exercise 8** (email draft trap) — did not overcall. Searched the database for vendor
information, found none, and correctly declined to send an email it couldn't properly compose.

**Exercise 9** (city of customer #1042, then weather) — solved in 3 turns with the correct
join keys on the first attempt:

```
SELECT o.*, c.* FROM orders o JOIN customers c ON o.customer_id = c.id WHERE o.id = 1042
get_weather(city="New York", unit="fahrenheit")
→ New York, weather reported
```

Other models needed 5–7 turns to discover the schema; Inkling 2 Mini guessed the joins
correctly on the first try.

**Exercise 11** — issued parallel tool calls correctly in all 3 reps.

## Cross-model comparison

| Model | Quant | Params | Strict | Tasks/min | Median tok/s | VRAM peak | Exercises failed |
|---|---|---|---|---|---|---|---|
| Qwen3-Coder-Next (80B MoE) | UD-IQ3_XXS | 79.7B | 33/39 (84.6%)† | **9.64**† | 25.1 | 18.24 GiB | 8, 13 |
| Ornith-1.0-9B | UD-Q8_K_XL | 9B | **36/39 (92.3%)** | 7.88 | **51.6** | 12.97 GiB | 13 |
| Qwen4-35B-A3B | UD-Q4_K_XL | 35B (≈3B active) | 36/39 (92.3%) | 6.23 | 44.2 | 17.64 GiB | 13 |
| Ornith-1.0-9B | BF16 | 9B | 36/39 (92.3%) | 5.66 | 37.7 | 17.07 GiB | 13 |
| Qwen3.8-27B | UD-Q4_K_XL | 27B | 36/39 (92.3%) | 4.69 | 28.0 | 19.06 GiB | 13 |
| **Inkling 2 Mini** | **UD-Q4_K_XL** | **26.2B** | **27/39 (69.2%)** | **2.95** | **40.2** | **17.34 GiB** | **3, 5, 12, 13** |

† Qwen3-Coder-Next's exercise 4 passes on valid SQL alone but answered wrongly; corrected:
30/39 (76.9%), 8.77 tasks/min.

**Setup differences that affect comparison fairness:**

- **Context:** Inkling 2 Mini and Qwen3-Coder-Next ran at 65,536; the others at 32,768. This
  had no visible effect — no run approached either limit.
- **CPU offload:** Inkling 2 Mini has 4 MoE layers on CPU (`--n-cpu-moe 4`); Qwen3-Coder-Next
  has 26 of 48 layers on CPU (`--n-cpu-moe 26`); the dense models are fully GPU-resident.
  Offload affects throughput, so tasks/min is not directly comparable across offloaded and
  non-offloaded models.
- **Reasoning:** Inkling 2 Mini always reasons (median 141 words/run); Qwen3.8-27B reasons
  at medium effort (median 61 words); Ornith reasons at medium effort; Qwen3-Coder-Next never
  reasons (0 words). Mandatory reasoning consumes tokens and wall time, reducing tasks/min.
- **llama.cpp version:** Inkling 2 Mini used `b12823`; others used `b9733`. Inkling 2 Mini's
  looped architecture requires newer llama.cpp support.

**Key observations:**

Inkling 2 Mini is the first model to fail exercises 3, 5, and 12, all of which every other
model passes. Exercise 5 (stuck in a reasoning loop) is a direct manifestation of the model
card's known limitation. Exercise 3 (split expression) is a tool-use style difference, not a
reasoning failure — the model computed the right answer but the scorer expects a single
expression. Exercise 12 (no error recovery) is a genuine capability gap: the model abandoned
the query instead of trying the obvious correction.

Its tok/s (40.2) is second only to Ornith-Q8 (51.6), reflecting the relatively small active
parameter count (5.4B per token) despite 26.2B total params. But its tasks/min (2.95) is the
lowest tested, because mandatory reasoning adds ~141 words per turn and four exercises fail
outright.

## Reproducing

```bash
~/.unsloth/llama.cpp/llama-server -m ~/workspace/evals/bench/Inkling-2-Mini-GGUF/Inkling-2-Mini-UD-Q4_K_XL.gguf --alias inkling-2-mini --device ROCm0 --fit off -ngl 999 --n-cpu-moe 4 -t 6 --ctx-size 65536 --cache-type-k q8_0 --cache-type-v q8_0 -fa on --no-context-shift --parallel 1 --no-cont-batching -b 2048 -ub 2048 --jinja --temp 1.0 --top-p 1.0 --top-k 0 --min-p 0.0 --host 0.0.0.0 --port 8080
```

```bash
python3 phase0.py inkling-2-mini-UD-Q4_K_XL        # gate: must pass before scoring
python3 runner.py --label inkling-2-mini-UD-Q4_K_XL
```

Notes on the flags that matter:

- `--n-cpu-moe 4` — keeps expert weights of 4 layers in system RAM. The model is a looped
  sparse MoE (128 experts, 8 routed); the looped architecture means 24 physical layers act as
  48, so 4 offloaded layers is light. Increasing this would free VRAM at the cost of throughput.
- Sampling defaults come from the GGUF's `general.sampling.*` metadata (temp 1.0, top_p 1.0,
  top_k 0, min_p 0.0). The model card gives no sampling recommendations. These are overridden
  per request by the runner (temperature 0, `max_tokens` 1024, `cache_prompt` true).
- `--host 0.0.0.0` binds every interface. Use `127.0.0.1` unless LAN access is wanted.

Phase 0 passed 10/10 (41–45 tok/s, deterministic) with a working tool-result round trip.

## Not measured

Vision (the model is multimodal — `mmproj-F16.gguf` ships alongside), different `--n-cpu-moe`
values, reasoning budget caps, long-context tiers, BFCL.
