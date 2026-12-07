#!/usr/bin/env python3
"""Reproduce mmap'd --n-cpu-moe experts being evicted from page cache. Linux only, stdlib only.

Start llama-server with --n-cpu-moe N (mmap, the default load mode) on 127.0.0.1:8080, then:

  repro.py prompts [--n 60]
      Sends N distinct 2-8K-token prompts (64 tokens generated each), like a stream
      of unrelated requests. Run once with the default --cache-ram and once with
      --cache-ram 0. Eviction shows as page-cache refaults climbing and t/s falling.

  repro.py anon [--gib 6] [--hold 10]
      Six-turn conversation growing by ~5K tokens per turn. During turn 1 a helper
      process allocates and touches --gib GiB of memory for --hold seconds. Run with
      --cache-ram 0, once with --load-mode mmap and once with --load-mode none.

Per request it prints prompt t/s, generation t/s, wall time, page-cache refaults
(workingset_refault_file from /proc/vmstat, MiB/s) and MemAvailable.
Optional: API_KEY env var, URL env var (default http://127.0.0.1:8080).
"""
import argparse, json, os, random, threading, time, urllib.request

URL = os.environ.get("URL", "http://127.0.0.1:8080")
KEY = os.environ.get("API_KEY", "")

def vmstat(key):
    for l in open("/proc/vmstat"):
        if l.startswith(key + " "): return int(l.split()[1])
def mem_avail_gib():
    for l in open("/proc/meminfo"):
        if l.startswith("MemAvailable:"): return int(l.split()[1]) / 2**20

class Refaults:
    """Samples refault MiB/s once a second while a request runs."""
    def __enter__(self):
        self.samples, self.stop = [], threading.Event()
        def run():
            last, t = vmstat("workingset_refault_file"), time.time()
            while not self.stop.wait(1):
                r, now = vmstat("workingset_refault_file"), time.time()
                self.samples.append((r - last) * 4 / 1024 / (now - t)); last, t = r, now
        self.th = threading.Thread(target=run, daemon=True); self.th.start(); return self
    def __exit__(self, *a):
        self.stop.set(); self.th.join()
    def summary(self):
        s = self.samples or [0]
        return f"refault max {max(s):4.0f} mean {sum(s)/len(s):4.0f} MiB/s"

def chat(messages, max_tokens, cache_prompt):
    body = {"messages": messages, "max_tokens": max_tokens, "temperature": 0,
            "cache_prompt": cache_prompt, "reasoning_effort": "off"}
    headers = {"Content-Type": "application/json"}
    if KEY: headers["Authorization"] = f"Bearer {KEY}"
    req = urllib.request.Request(URL + "/v1/chat/completions", json.dumps(body).encode(), headers)
    t = time.time(); r = json.load(urllib.request.urlopen(req, timeout=1800))
    return r, time.time() - t

def line(tag, r, wall, rf):
    tm = r.get("timings", {})
    print(f"{tag}  new {tm.get('prompt_n', 0):5d} tok  pp {tm.get('prompt_per_second', 0):7.1f} t/s  "
          f"gen {tm.get('predicted_per_second', 0):5.1f} t/s  wall {wall:6.1f}s  {rf.summary()}  "
          f"avail {mem_avail_gib():5.1f} GiB", flush=True)

def distinct_text(rng, n_words):
    # varied, non-repeating text so every prompt touches a different mix of experts
    src = []
    for root in ("/usr/lib/python3", "/usr/share/doc", "/usr/include"):
        for d, _, fs in os.walk(root):
            src += [os.path.join(d, f) for f in fs if f.endswith((".py", ".txt", ".md", ".h", ".rst"))]
            if len(src) > 5000: break
    words = []
    while len(words) < n_words:
        try: words += open(rng.choice(src), errors="ignore").read(20000).split()
        except OSError: pass
    start = rng.randrange(0, max(1, len(words) - n_words))
    return " ".join(words[start:start + n_words])

def cmd_prompts(a):
    rng = random.Random(1234)
    tasks = ["Summarize this in two sentences.", "List three facts from this text.",
             "What is this text about? One line.", "Name one bug risk in this, briefly."]
    for i in range(a.n):
        text = distinct_text(rng, 1400)   # 2-8K tokens, depending on the text
        with Refaults() as rf:
            r, wall = chat([{"role": "user", "content": f"{text}\n\n{rng.choice(tasks)}"}], 64, True)
        line(f"prompt {i+1:3d}", r, wall, rf)

def cmd_anon(a):
    """Six-turn conversation growing by ~5K tokens per turn (cache_prompt on). During turn 1
    a helper process allocates and touches --gib GiB of anonymous memory for --hold seconds."""
    import subprocess, sys
    rng = random.Random(99); msgs = []
    for turn in range(1, 7):
        msgs.append({"role": "user", "content": distinct_text(rng, 2800) + "\n\nReply with one short sentence."})
        hog = None
        if turn == 1 and a.gib > 0:
            hog = subprocess.Popen([sys.executable, "-c",
                f"import time; b = bytearray({a.gib} * 2**30); "
                f"[b.__setitem__(i, 1) for i in range(0, len(b), 4096)]; time.sleep({a.hold})"])
        with Refaults() as rf:
            r, wall = chat(msgs, 128, True)
        if hog:
            hog.wait(); print(f"  allocated {a.gib} GiB for {a.hold}s", flush=True)
        msgs.append({"role": "assistant", "content": r["choices"][0]["message"].get("content") or "ok"})
        line(f"turn {turn}", r, wall, rf)

p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
sp = p.add_subparsers(dest="cmd", required=True)
p1 = sp.add_parser("prompts"); p1.add_argument("--n", type=int, default=60)
p3 = sp.add_parser("anon"); p3.add_argument("--gib", type=int, default=6); p3.add_argument("--hold", type=int, default=10)
a = p.parse_args()
print(f"server {URL}, MemAvailable {mem_avail_gib():.1f} GiB", flush=True)
{"prompts": cmd_prompts, "anon": cmd_anon}[a.cmd](a)
