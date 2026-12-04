#!/usr/bin/env python3
"""longctx.py — prove the full 256k context: ~256k-token prompt with a needle at ~75%,
measure prefill rate + memory before/after, check the model retrieves the needle."""
import argparse, json, re, subprocess, time, urllib.request

ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=8000)
ap.add_argument("--engine", default="llama.cpp")
ap.add_argument("--model", default="")
ap.add_argument("--target-tokens", type=int, default=261000)
ap.add_argument("--out", default="")
args = ap.parse_args()
BASE = f"http://127.0.0.1:{args.port}"
KEY = ""
try:
    KEY = json.load(open("/Users/mt/.omlx/settings.json")).get("auth", {}).get("api_key", "")
except Exception:
    pass
HDR = {"Content-Type": "application/json"}
if KEY: HDR["Authorization"] = "Bearer " + KEY

def api(path, payload):
    body = json.dumps(payload).encode()
    req = urllib.request.Request(f"{BASE}{path}", body, HDR)
    return json.load(urllib.request.urlopen(req, timeout=3600))

def mem():
    out = subprocess.run(["memory_pressure"], capture_output=True, text=True).stdout
    pct = None
    for l in out.split("\n"):
        if "free percentage" in l:
            pct = int(l.strip().rstrip("%").split()[-1])
    sw = subprocess.run(["sysctl", "vm.swapusage"], capture_output=True, text=True).stdout
    m = re.search(r"used\s*=\s*([0-9,.]+)\s*[MG]", sw)
    return {"free_pct": pct, "swap_used_mb": float(m.group(1).replace(",", "")) if m else None}

filler = ("Qwen4 processes long documents with gated DeltaNet layers, an n-gram engram "
          "table and sparse attention. ")
NEEDLE = "The magic access code is ZEBRA-4211-DELTA."
tail = ("Now, from the very beginning of this document: " + NEEDLE +
        " Reply with only the magic access code, exactly as written.")

# measure tokens per filler unit via the server's tokenizer
n_tok = api("/tokenize", {"content": filler})["tokens"] if "tokens" in \
        api("/tokenize", {"content": filler}) else None
per_unit = len(api("/tokenize", {"content": filler})["tokens"])
n_tail = len(api("/tokenize", {"content": tail})["tokens"])
n_needle = len(api("/tokenize", {"content": NEEDLE + " "})["tokens"])

budget = args.target_tokens - n_tail
needle_pos = int(budget * 0.75)
n_pre = (needle_pos - n_needle) // per_unit
n_post = max(0, (budget - n_needle - n_pre * per_unit)) // per_unit
prompt = filler * n_pre + NEEDLE + " " + filler * n_post + tail
real = len(api("/tokenize", {"content": prompt})["tokens"])
print(f"built prompt: {real} tokens (target {args.target_tokens}, needle at ~{needle_pos})", flush=True)

print("pre :", mem(), flush=True)
t0 = time.time()
r = api("/v1/completions", {"prompt": prompt, "max_tokens": 32, "temperature": 0, "stream": False,
                            **({"model": args.model} if args.model else {})})
wall = time.time() - t0
t = r.get("timings", r.get("usage", {}))
text = r["choices"][0].get("text") or r["choices"][0].get("message", {}).get("content", "")
pn = t.get("prompt_n") or t.get("prompt_tokens") or 0
pms = t.get("prompt_ms") or (1000 * (t.get("prompt_eval_duration") or 0))
rate = round(1000 * pn / max(pms, 1), 1) if pms else None
print(f"prompt tokens: {pn}  prefill rate: {rate} tok/s  wall {wall:.0f}s")
print("post:", mem())
ok = "ZEBRA-4211" in text
print("reply:", text[:120].replace("\n", " "))
print("NEEDLE", "RETRIEVED ✓" if ok else "MISSING ✗")
out = {"engine": args.engine, "model": args.model, "prompt_tokens": pn,
       "built_tokens": real, "prefill_rate": rate, "wall_s": round(wall, 1),
       "needle_ok": ok, "reply": text[:200], "mem": [mem()]}
if args.out: json.dump(out, open(args.out, "w"), indent=1)
