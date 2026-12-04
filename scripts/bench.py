#!/usr/bin/env python3
"""bench.py --port 8000 --quant UD-X --engine llama.cpp --spec draft-mtp --out logs/bench-*.json

Measures prefill (2k/8k unique prompts, 1 new token each) and decode (256 new tokens,
greedy), 3 repeats each, through /v1/completions. Prompts are made unique per repeat so
the server's prompt prefix-cache never short-circuits the measurement (rate is only
trusted when >=500 prompt tokens were processed).
"""
import argparse, json, random, statistics, string, time, urllib.request

ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=8000)
ap.add_argument("--quant", required=True)
ap.add_argument("--engine", default="llama.cpp")
ap.add_argument("--spec", default="none")
ap.add_argument("--out", required=True)
ap.add_argument("--api-key", default="")
# oMLX endpoints require the server API key; default it from ~/.omlx/settings.json
if not args.api_key:
    try:
        import os as _os
        _cfg = json.load(open(_os.path.expanduser("~/.omlx/settings.json")))
        args.api_key = _cfg.get("auth", {}).get("api_key", "")
    except Exception:
        pass
ap.add_argument("--model", default="")
args = ap.parse_args()

BASE = f"http://127.0.0.1:{args.port}"

def complete(prompt, max_tokens, timeout=900):
    payload = {"prompt": prompt, "max_tokens": max_tokens,
               "temperature": 0, "stream": False}
    if args.model:
        payload["model"] = args.model
    body = json.dumps(payload).encode()
    hdr = {"Content-Type": "application/json"}
    if args.api_key: hdr["Authorization"] = "Bearer " + args.api_key
    req = urllib.request.Request(f"{BASE}/v1/completions", body, hdr)
    t0 = time.time()
    r = json.load(urllib.request.urlopen(req, timeout=timeout))
    return {"wall_s": round(time.time() - t0, 2), "timings": r.get("timings", r.get("usage", {}))}

unit = ("The quick brown fox jumps over the lazy dog. " * 8) + (
    "Qwen4 is a mixture-of-experts model with gated DeltaNet layers and a "
    "sparse attention design. ") * 2
PROMPT_2K = unit * 9
PROMPT_8K = unit * 36
DECODE_PROMPT = "Write a short story about a robot learning to paint. "

res = {"quant": args.quant, "engine": args.engine, "spec": args.spec,
       "ts": time.strftime("%Y-%m-%d %H:%M:%S")}

def rate(entry, kind):
    t = entry["timings"]
    if kind == "prefill":
        cached = (t.get("prompt_tokens_details") or {}).get("cached_tokens", 0) or 0
        n = (t.get("prompt_n") or t.get("prompt_tokens") or 0)
        if t.get("prompt_tokens_per_second") and n - cached >= 500:
            return round(t["prompt_tokens_per_second"], 1)
        ms = t.get("prompt_ms") or (1000 * (t.get("prompt_eval_duration") or 0))
        if not n or not ms or n - cached < 500:
            return None
        return round(1000 * (n - cached) / max(ms, 1), 1)
    n = t.get("predicted_n") or t.get("completion_tokens") or 0
    if t.get("generation_tokens_per_second") and n >= 100:
        return round(t["generation_tokens_per_second"], 1)
    ms = t.get("predicted_ms") or (1000 * (t.get("generation_duration") or 0))
    if not n or not ms:
        return None
    return round(1000 * n / max(ms, 1), 1)

def bench_set(name, kind, prompt, max_tokens, repeats=3):
    rates, details = [], []
    for i in range(repeats):
        p = (f"[unique-run {i} {random.randrange(10**9):x}] " + prompt) if kind == "prefill" else prompt
        try:
            e = complete(p, max_tokens)
        except Exception as ex:
            details.append(str(ex)[:150]); continue
        r = rate(e, kind)
        details.append(e["timings"])
        if r: rates.append(r)
    med = round(statistics.median(rates), 1) if rates else None
    res[name] = {"median": med, "rates": rates, "timings": details}
    print(f"{name}: median {med} tok/s  rates {rates}", flush=True)

for name, prompt, mt, kind in (("prefill2k", PROMPT_2K, 1, "prefill"),
                               ("prefill8k", PROMPT_8K, 1, "prefill"),
                               ("decode256", DECODE_PROMPT, 256, "decode")):
    bench_set(name, kind, prompt, mt)

json.dump(res, open(args.out, "w"), indent=1)
print("wrote", args.out)
