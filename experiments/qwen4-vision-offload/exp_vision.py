#!/usr/bin/env python3
"""Vision offload experiment: one run per server config.

usage: exp_vision.py <label>     (server must already be up on 127.0.0.1:8081)

Measures VRAM idle/peak (RX 7900 XT, card1), text decode speed, image
encode+answer time and correctness for two screenshots, and a worst case:
~20K tokens of varied text plus a full-screen screenshot in one request.
Writes results/<label>.json and prints a one-line summary.
"""
import base64, json, os, statistics, sys, threading, time, urllib.request

LABEL = sys.argv[1]
URL = "http://127.0.0.1:8081"
KEY = open(os.path.expanduser(os.environ.get("API_KEY_FILE", "~/test/api_key"))).readline().strip()
HERE = os.path.dirname(os.path.abspath(__file__))
VRAM = "/sys/class/drm/card1/device/mem_info_vram_used"
GiB = 2**30

def vram(): return int(open(VRAM).read()) / GiB
def refault():
    for l in open("/proc/vmstat"):
        if l.startswith("workingset_refault_file"): return int(l.split()[1])

samples = {"vram": [], "refault_mib_s": []}
stop = threading.Event()
def sampler():
    last, t = refault(), time.time()
    while not stop.is_set():
        samples["vram"].append(vram())
        if time.time() - t >= 1:
            r = refault(); samples["refault_mib_s"].append((r - last) * 4 / 1024 / (time.time() - t))
            last, t = r, time.time()
        time.sleep(0.25)

def post(path, body, timeout=900):
    req = urllib.request.Request(URL + path, json.dumps(body).encode(),
        {"Content-Type": "application/json", "Authorization": f"Bearer {KEY}"})
    return json.load(urllib.request.urlopen(req, timeout=timeout))

def get(path):
    req = urllib.request.Request(URL + path, headers={"Authorization": f"Bearer {KEY}"})
    return json.load(urllib.request.urlopen(req, timeout=30))

def img(name):
    b = base64.b64encode(open(os.path.join(HERE, "images", name), "rb").read()).decode()
    return {"type": "image_url", "image_url": {"url": f"data:image/png;base64,{b}"}}

def chat(content, max_tokens, effort="off"):
    t = time.time()
    r = post("/v1/chat/completions", {"model": "qwen4-35b-a3b", "max_tokens": max_tokens,
        "temperature": 0, "cache_prompt": False, "reasoning_effort": effort,
        "messages": [{"role": "user", "content": content}]})
    tm = r.get("timings", {})
    return {"wall_s": round(time.time() - t, 1), "prompt_n": tm.get("prompt_n"),
            "prompt_s": round(tm.get("prompt_ms", 0) / 1000, 1),
            "pp_tok_s": round(tm.get("prompt_per_second", 0)), "gen_tok_s": round(tm.get("predicted_per_second", 0), 1),
            "text": r["choices"][0]["message"].get("content") or ""}

def has(text, *needles): return all(n in text.replace(",", "") for n in needles)

props = get("/props")
out = {"label": LABEL, "vision": props.get("modalities", {}).get("vision"), "vram_idle_gib": round(vram(), 2)}
if not out["vision"]:
    sys.exit(f"server reports no vision support: {props.get('modalities')}")
threading.Thread(target=sampler, daemon=True).start()

decode_prompts = ["Explain in about 150 words how a B-tree differs from a binary search tree.",
                  "Write a short bash function that retries a command up to 5 times with backoff.",
                  "List five practical tips for reducing Rust compile times, one sentence each."]
out["decode"] = [chat(p, 300) for p in decode_prompts]

q_win = "This is a screenshot. What is the last error shown, at what time, and what is the context size? Answer in one line."
r = chat([img("window.png"), {"type": "text", "text": q_win}], 200)
r["correct"] = has(r["text"], "context shift", "14:22:07", "65536"); out["image_window"] = r

q_full = "This is a screenshot. Which build number failed, and what were the expected and actual values? Answer in one line."
r = chat([img("full.png"), {"type": "text", "text": q_full}], 200)
r["correct"] = has(r["text"], "8812", "5413.65", "5413.64"); out["image_full"] = r

# worst case: long varied context, then a screenshot in the same request
src = ""
for f in ["json/decoder.py", "json/encoder.py", "argparse.py"]:
    src += open(f"/usr/lib/python3.14/{f}").read()
src = src[:72000]   # ~20K tokens
r = chat([{"type": "text", "text": "Here is some source code for later reference:\n\n" + src}, img("full.png"),
          {"type": "text", "text": "Ignore the source code for now. " + q_full}], 200)
r["correct"] = has(r["text"], "8812", "5413.65", "5413.64"); out["long_plus_image"] = r

out["decode_after"] = [chat(p, 300) for p in decode_prompts[:2]]
stop.set(); time.sleep(0.3)

out["vram_peak_gib"] = round(max(samples["vram"]), 2)
out["refault_max_mib_s"] = round(max(samples["refault_mib_s"] or [0]))
dec = [d["gen_tok_s"] for d in out["decode"]]; aft = [d["gen_tok_s"] for d in out["decode_after"]]
out["summary"] = {
    "vram_idle": out["vram_idle_gib"], "vram_peak": out["vram_peak_gib"],
    "decode_tok_s": statistics.median(dec), "decode_after_tok_s": statistics.median(aft),
    "img_window_s": out["image_window"]["prompt_s"], "img_full_s": out["image_full"]["prompt_s"],
    "img_full_tokens": out["image_full"]["prompt_n"],
    "long_ctx_tokens": out["long_plus_image"]["prompt_n"], "long_pp_tok_s": out["long_plus_image"]["pp_tok_s"],
    "correct": f'{sum(out[k]["correct"] for k in ("image_window", "image_full", "long_plus_image"))}/3',
    "refault_max_mib_s": out["refault_max_mib_s"]}
os.makedirs(os.path.join(HERE, "results"), exist_ok=True)
json.dump(out, open(os.path.join(HERE, "results", f"{LABEL}.json"), "w"), indent=1)
print(LABEL, json.dumps(out["summary"]))
