# Experiment: adding image input to Qwen4-35B-A3B on a 20 GB GPU

**Question:** Qwen4-35B-A3B can read images, but the evals ran it with `--no-mmproj`, which leaves out its vision projector. Enabling the projector costs memory. Where should the projector go, and how many expert layers must move to the CPU to make room?

**Answer:** put the projector on the GPU and move the experts of **23 of 41 layers** to the CPU, up from 18. A full-screen screenshot then takes about 4 s instead of 70 s. Text generation drops from 49 to 46 tok/s, and VRAM peaks at 18.03 of 19.98 GiB.

Date: 2026-12-06.

## Setup

| | |
|---|---|
| Model | `unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL`, vision projector `mmproj-BF16.gguf` (0.84 GiB, picked by `-hf`) |
| Hardware | RX 7900 XT (19.98 GiB usable), Ryzen 5 7500X3D (6 threads), 30 GiB RAM |
| llama.cpp | b12973, ROCm |
| Server | as in [`report_qwen4-35b-a3b-UD-Q4_K_XL.md`](../../report_qwen4-35b-a3b-UD-Q4_K_XL.md): `--load-mode none --cache-ram 0`, 64K context, q8_0 KV, `-ub 2048`, MTP off. Only `--n-cpu-moe` and projector placement change between runs |
| Desktop | The desktop was using 2.29 GiB of VRAM before any server started. **All VRAM figures below include it** |

## Method

[`run_config.sh`](run_config.sh) starts a server for one configuration, runs two tests, then stops it. Two safety monitors run alongside:
- [`vram_guard.sh`](vram_guard.sh) kills the server if VRAM use passes 19.3 GiB.
- [`watchdog.sh`](watchdog.sh) stops the test after 1 minute of sustained page-cache re-reads or swap-in, or if health checks fail.

Neither monitor ever triggered.

**[`exp_vision.py`](exp_vision.py)**, one request at a time, all with `cache_prompt` off:
1. 3 text prompts, for decode speed.
2. A 1280×800 window screenshot, with a question whose answer is in the image.
3. A full-screen 2560×1440 screenshot (3,649 image tokens), with a question.
4. About 20K tokens of Python source, then the full screenshot, then the question. This is the worst case for a single image.
5. 2 more text prompts, to check speed holds afterwards.

**[`exp_multi.py`](exp_multi.py)**, an agent-style conversation:
- 5 turns, each adding a new screenshot to the history (`cache_prompt` on).
- One final request with `cache_prompt` off, so all five screenshots are encoded together (15.7K tokens). It asks about details from earlier screenshots.

The screenshots in [`images/`](images/) are synthetic, made with ImageMagick from the `.txt` files next to them. Each has a status line with a known answer, so correctness is checked automatically. VRAM is sampled from sysfs every 0.1–0.25 s.

## Results

| Config | Expert layers on CPU | Projector | VRAM idle / peak | Free at peak | Text tok/s | Window shot | Full shot | 20K text + shot | Correct |
|---|---|---|---|---|---|---|---|---|---|
| A | 18 | CPU | 18.44 / 18.84 GiB | 1.14 GiB | **49.3** | 9.2 s | 70.5 s | 78.3 s | 3/3 |
| C | 22 | GPU | 17.58 / 18.51 GiB | 1.47 GiB | 46.4 | **2.1 s** | **4.2 s** | **13.0 s** | 3/3 |
| C2 (repeat of C) | 22 | GPU | 17.58 / 18.51 GiB | 1.47 GiB | 46.4 | 2.1 s | 4.2 s | 12.9 s | 3/3 |
| **D** | **23** | **GPU** | **17.10 / 18.03 GiB** | **1.95 GiB** | 45.8 | 2.1 s | 4.3 s | 13.4 s | 3/3 |

Times are wall clock, including generating the one-line answer.

**Five-screenshot conversation (`exp_multi.py`):**

| Config | VRAM peak | Per-turn time | All 5 encoded at once | Turns correct | Recall of earlier shots |
|---|---|---|---|---|---|
| C2 (22 layers) | 18.52 GiB | 1.6–4.0 s | 14.9 s | 5/5 | correct |
| D (23 layers) | 18.03 GiB | 1.6–4.2 s | 15.2 s | 5/5 | correct |

Config B (18 layers with the projector on the GPU) was not run. A already peaked at 18.84 GiB, and the projector adds about 0.9 GiB, which would leave almost no free VRAM.

## Findings

1. **The projector belongs on the GPU.** On the CPU, a full-screen screenshot took 70 s to encode. On the GPU it took about 3 s. For an agent that sends screenshots, the CPU option is unusable.
2. **An image costs about 0.9 GiB of VRAM at its peak**, on top of the loaded model (idle to peak: 0.93 GiB in C and D).
3. **Images don't add up.** Five screenshots encoded in one request peaked at the same VRAM as one, because llama.cpp encodes them one at a time.
4. **Each extra layer on the CPU frees about 0.48 GiB and costs about 0.6 tok/s.** Going from 22 to 23 layers bought 0.48 GiB of headroom for a 1.3% drop in text speed.
5. **Pass mark:** at least 1.5 GiB of VRAM free at peak, to absorb changes in the desktop's VRAM use. C is right on it (1.47 GiB free); D passes with 1.95 GiB.
6. **Runs repeat closely.** C and C2 matched to within 0.01 GiB and 0.1 tok/s.

## Caveats

- **Synthetic screenshots** with large, clean monospace text. Real UIs with small fonts may read worse. That affects accuracy, not memory or speed, and is the same in every configuration.
- **The desktop's VRAM use changes over time.** D leaves 1.95 GiB for the browser and other apps to grow into. If they take more than that while the model encodes an image, VRAM runs out.
- **One run per config**, except C, which was repeated.
- **A brief disk re-read spike** of up to 76 MiB/s for one second appeared in every GPU-projector run, at most 47 MiB/s averaged over 10 s. It wasn't sustained and its cause wasn't traced.
- **Not tested:** the full tool-calling bench and coding suite at 23 layers. Only the offload changed, so scores should match and text runs at about 46 instead of 49 tok/s.

## Recommended command

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL --alias qwen4-35b-a3b \
  --device ROCm0 --fit off -ngl 999 --n-cpu-moe 23 -t 6 \
  --load-mode none --lazy-mode on -ot per_layer_token_embd=CPU --cache-ram 0 \
  --ctx-size 65536 --cache-type-k q8_0 --cache-type-v q8_0 -fa on \
  --no-context-shift --parallel 1 -b 2048 -ub 2048 \
  --jinja --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
  --host 127.0.0.1 --port 8081
```

Compared with the eval command, two things change: `--no-mmproj` is gone, so `-hf` also fetches the vision projector and puts it on the GPU, and `--n-cpu-moe` goes from 18 to 23.

## Reproducing

```bash
LLAMA_SERVER=/path/to/llama-server API_KEY_FILE=/path/to/key ./run_config.sh D-ncm23-projgpu 23 gpu
```

The server must accept the key in `API_KEY_FILE`. Results go to `results/<label>.json` and `results/<label>-multi.json`, and logs to `logs/`, which is not committed.
