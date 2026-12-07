#!/usr/bin/env python3
"""Agent-style conversation with five screenshots, then one cold request holding all five.

usage: exp_multi.py <label>   (server on 127.0.0.1:8081)

Turns 1-5 each add a screenshot and keep the history (cache_prompt on, as an
agent would). The final request resends the whole conversation with
cache_prompt off, so all five images are encoded in one go: the worst case.
Writes results/<label>-multi.json.
"""
import base64, json, os, sys, threading, time, urllib.request

LABEL = sys.argv[1]
URL = "http://127.0.0.1:8081"
KEY = open(os.path.expanduser(os.environ.get("API_KEY_FILE", "~/test/api_key"))).readline().strip()
HERE = os.path.dirname(os.path.abspath(__file__))
VRAM = "/sys/class/drm/card1/device/mem_info_vram_used"
GiB = 2**30

peak = [0.0]; stop = threading.Event()
def sampler():
    while not stop.is_set():
        peak[0] = max(peak[0], int(open(VRAM).read()) / GiB); time.sleep(0.1)

def img(name):
    b = base64.b64encode(open(os.path.join(HERE, "images", name), "rb").read()).decode()
    return {"type": "image_url", "image_url": {"url": f"data:image/png;base64,{b}"}}

def chat(messages, cache):
    t = time.time()
    body = {"model": "qwen4-35b-a3b", "max_tokens": 200, "temperature": 0, "cache_prompt": cache,
            "reasoning_effort": "off", "messages": messages}
    req = urllib.request.Request(URL + "/v1/chat/completions", json.dumps(body).encode(),
        {"Content-Type": "application/json", "Authorization": f"Bearer {KEY}"})
    r = json.load(urllib.request.urlopen(req, timeout=900)); tm = r.get("timings", {})
    return r["choices"][0]["message"].get("content") or "", {
        "wall_s": round(time.time() - t, 1), "prompt_n": tm.get("prompt_n"),
        "prompt_s": round(tm.get("prompt_ms", 0) / 1000, 1), "gen_tok_s": round(tm.get("predicted_per_second", 0), 1)}

turns = [("window.png", "What is the last error shown and at what time?", ["context shift", "14:22:07"]),
         ("full.png", "Which build failed and what were expected and actual values?", ["8812", "5413.65", "5413.64"]),
         ("full2.png", "Which release was rolled back, when, and by whom?", ["4471", "09:13", "alice"]),
         ("full3.png", "Which CI job failed, how many errors, and in which file?", ["lint-rust", "2", "retry.rs"]),
         ("full4.png", "Which disk alert is shown: path, percentage and host?", ["/var", "93", "db-west-2"])]

threading.Thread(target=sampler, daemon=True).start()
msgs, out = [], {"label": LABEL, "turns": []}
for name, q, need in turns:
    msgs.append({"role": "user", "content": [img(name), {"type": "text", "text": "New screenshot. " + q + " One line."}]})
    text, m = chat(msgs, True)
    m["correct"] = all(n in text.replace(",", "") for n in need); m["image"] = name
    out["turns"].append(m); msgs.append({"role": "assistant", "content": text})

msgs.append({"role": "user", "content": "Without looking again: what build number was in the second screenshot, and which host was in the last one? One line."})
text, m = chat(msgs, False)
m["correct"] = "8812" in text and "db-west-2" in text; m["text"] = text
out["cold_all_five"] = m
stop.set()
out["vram_peak_gib"] = round(peak[0], 2)
json.dump(out, open(os.path.join(HERE, "results", f"{LABEL}-multi.json"), "w"), indent=1)
print(LABEL, "multi:", json.dumps({"vram_peak": out["vram_peak_gib"],
      "turn_s": [t["wall_s"] for t in out["turns"]], "turns_correct": sum(t["correct"] for t in out["turns"]),
      "cold_all_five_s": m["wall_s"], "cold_tokens": m["prompt_n"], "cold_correct": m["correct"]}))
