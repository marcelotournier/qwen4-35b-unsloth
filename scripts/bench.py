#!/usr/bin/env python3
"""bench.py — prefill/decode + progressive concurrency bench with memory/swap telemetry.

Single-stream sets (conc 1): prefill2k / prefill8k / prefill32k (unique prompts, 1 new
token) and decode256 (greedy). Concurrency ladder: --conc N runs N parallel decode256
completions (and optionally --conc-prefill for prefill8k) while sampling free memory %
and swap usage every 2 s. oMLX endpoints get their API key from ~/.omlx/settings.json
automatically; pass --model for oMLX.
"""
import argparse, json, random, statistics, subprocess, threading, time, urllib.request

ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=8000)
ap.add_argument("--quant", required=True)
ap.add_argument("--engine", default="llama.cpp")
ap.add_argument("--spec", default="none")
ap.add_argument("--out", required=True)
ap.add_argument("--model", default="")
ap.add_argument("--api-key", default="")
ap.add_argument("--conc", type=int, default=1, help="parallel decode256 streams (1..N)")
ap.add_argument("--conc-prefill", type=int, default=0, help="parallel prefill8k streams")
ap.add_argument("--skip-sets", default="", help="comma list of sets to skip")
ap.add_argument("--max-tokens", type=int, default=256)
args = ap.parse_args()

BASE = f"http://127.0.0.1:{args.port}"
if not args.api_key:
    try:
        import os as _os
        _cfg = json.load(open(_os.path.expanduser("~/.omlx/settings.json")))
        args.api_key = _cfg.get("auth", {}).get("api_key", "")
    except Exception:
        pass

def mem_sample():
    out = subprocess.run(["memory_pressure"], capture_output=True, text=True).stdout
    pct = None
    for l in out.split("\n"):
        if "free percentage" in l:
            try: pct = int(l.strip().rstrip("%").split()[-1])
            except ValueError: pass
    sw = subprocess.run(["sysctl", "vm.swapusage"], capture_output=True, text=True).stdout
    used = None
    for tok in sw.replace(",", " ").split():
        if tok.endswith(("M", "G")) and used is not None and False:
            pass
    parts = sw.split()
    try: used = float(parts[parts.index("used") + 1].rstrip("MG"))
    except Exception: used = None
    return {"free_pct": pct, "swap_used_mb": used}

def complete(prompt, max_tokens, timeout=1800):
    payload = {"prompt": prompt, "max_tokens": max_tokens, "temperature": 0, "stream": False}
    if args.model: payload["model"] = args.model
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
PROMPT_32K = unit * 144
DECODE_PROMPT = "Write a short story about a robot learning to paint. "

res = {"quant": args.quant, "engine": args.engine, "spec": args.spec,
       "ts": time.strftime("%Y-%m-%d %H:%M:%S"), "mem": []}

def rate(entry, kind):
    t = entry["timings"]
    if kind == "prefill":
        cached = (t.get("prompt_tokens_details") or {}).get("cached_tokens", 0) or 0
        n = t.get("prompt_n") or t.get("prompt_tokens") or 0
        if t.get("prompt_tokens_per_second") and n - cached >= 500:
            return round(t["prompt_tokens_per_second"], 1)
        ms = t.get("prompt_ms") or (1000 * (t.get("prompt_eval_duration") or 0))
        if not n or not ms or n - cached < 500: return None
        return round(1000 * (n - cached) / max(ms, 1), 1)
    n = t.get("predicted_n") or t.get("completion_tokens") or 0
    if t.get("generation_tokens_per_second") and n >= 100:
        return round(t["generation_tokens_per_second"], 1)
    ms = t.get("predicted_ms") or (1000 * (t.get("generation_duration") or 0))
    if not n or not ms: return None
    return round(1000 * n / max(ms, 1), 1)

def sampler(stop):
    while not stop.is_set():
        try: res["mem"].append({"t": round(time.time()), **mem_sample()})
        except Exception: pass
        stop.wait(2.0)

stop = threading.Event()
th = threading.Thread(target=sampler, args=(stop,), daemon=True)
th.start()
res["mem"].append({"t": round(time.time()), **mem_sample(), "note": "bench-start"})

def bench_set(name, kind, prompt, max_tokens, repeats=3):
    if name in args.skip_sets.split(","): return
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

def conc_test(name, kind, prompt, max_tokens, streams):
    if name in args.skip_sets.split(","): return
    results, errors = [None] * streams, [None] * streams
    def worker(idx):
        p = (f"[conc{streams}-w{idx} {random.randrange(10**9):x}] " + prompt) if kind == "prefill" \
            else prompt + f" (worker {idx}, variant {idx%3})"
        try:
            e = complete(p, max_tokens)
            results[idx] = {"rate": rate(e, kind), **e}
        except Exception as ex:
            errors[idx] = str(ex)[:150]
    threads = [threading.Thread(target=worker, args=(i,)) for i in range(streams)]
    t0 = time.time()
    for t in threads: t.start()
    for t in threads: t.join()
    wall = round(time.time() - t0, 2)
    rates = [r["rate"] for r in results if r and r["rate"]]
    agg = round(sum(rates), 1) if rates else None
    res[name] = {"streams": streams, "wall_s": wall, "rates": rates,
                 "aggregate": agg, "errors": [e for e in errors if e]}
    print(f"{name} (x{streams}): wall {wall}s rates {rates} aggregate {agg}", flush=True)

for name, prompt, mt in (("prefill2k", PROMPT_2K, 1), ("prefill8k", PROMPT_8K, 1),
                         ("prefill32k", PROMPT_32K, 1),
                         ("decode256", DECODE_PROMPT, args.max_tokens)):
    bench_set(name, "prefill" if name.startswith("prefill") else "decode", prompt, mt)

# progressive concurrency ladder on decode256
for n in range(2, args.conc + 1):
    conc_test(f"decode256_conc{n}", "decode", DECODE_PROMPT, args.max_tokens, n)
if args.conc_prefill > 1:
    for n in range(2, args.conc_prefill + 1):
        conc_test(f"prefill8k_conc{n}", "prefill", PROMPT_8K, 1, n)

res["mem"].append({"t": round(time.time()), **mem_sample(), "note": "bench-end"})
stop.set()
json.dump(res, open(args.out, "w"), indent=1)
print("wrote", args.out)
