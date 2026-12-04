#!/usr/bin/env python3
"""bench.py --port 8000 --quant UD-X --engine llama.cpp --spec draft-mtp --out logs/bench-*.json

Measures prefill (2k/8k prompt, 1 new token) and decode (256 new tokens, greedy),
3 repeats each, through /v1/completions (llama.cpp timings or omlx usage).
"""
import argparse, json, statistics, time, urllib.request

ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=8000)
ap.add_argument("--quant", required=True)
ap.add_argument("--engine", default="llama.cpp")
ap.add_argument("--spec", default="none")
ap.add_argument("--out", required=True)
args = ap.parse_args()

BASE = f"http://127.0.0.1:{args.port}"

def complete(prompt, max_tokens, repeats=3, timeout=600):
    out = []
    for _ in range(repeats):
        body = json.dumps({"prompt": prompt, "max_tokens": max_tokens,
                           "temperature": 0, "stream": False}).encode()
        req = urllib.request.Request(f"{BASE}/v1/completions", body,
                                     {"Content-Type": "application/json"})
        t0 = time.time()
        r = json.load(urllib.request.urlopen(req, timeout=timeout))
        wall = time.time() - t0
        out.append({"wall_s": round(wall, 2), "timings": r.get("timings", r.get("usage", {}))})
    return out

unit = ("The quick brown fox jumps over the lazy dog. " * 8) + (
    "Qwen4 is a mixture-of-experts model with gated DeltaNet layers and a "
    "sparse attention design. ") * 2
PROMPT_2K = unit * 9
PROMPT_8K = unit * 36

res = {"quant": args.quant, "engine": args.engine, "spec": args.spec,
       "ts": time.strftime("%Y-%m-%d %H:%M:%S")}

def rate(entry, n_key, ms_key):
    t = entry["timings"]
    n, ms = t.get(n_key), t.get(ms_key)
    if not n or not ms: return None
    return round(1000 * n / max(ms, 1), 1)

for name, prompt, mt in (("prefill2k", PROMPT_2K, 1), ("prefill8k", PROMPT_8K, 1),
                         ("decode256", "Write a short story about a robot learning to paint. ", 256)):
    try:
        runs = complete(prompt, mt)
        res[name] = {"rates": [rate(e, "prompt_n" if name.startswith("prefill") else "predicted_n",
                                "prompt_ms" if name.startswith("prefill") else "predicted_ms")
                               for e in runs],
                     "median": statistics.median(x for x in
                                [rate(e, "prompt_n" if name.startswith("prefill") else "predicted_n",
                                 "prompt_ms" if name.startswith("prefill") else "predicted_ms")
                                for e in runs] if x)}
        print(f"{name}: median {res[name]['median']} tok/s  runs {res[name]['rates']}")
    except Exception as e:
        res[name] = {"error": str(e)[:200]}
        print(f"{name}: ERROR {e}")

json.dump(res, open(args.out, "w"), indent=1)
print("wrote", args.out)
