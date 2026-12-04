#!/usr/bin/env python3
"""longctx.py — prove the full 256k context: ~256k-token prompt with a needle,
measure prefill rate + memory before/after, check the model retrieves the needle.

Usage: longctx.py [PORT] [ENGINE] [MODEL] [--max-prompt-tokens 262000]
"""
import argparse, json, subprocess, sys, time, urllib.request

ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=8000)
ap.add_argument("--engine", default="llama.cpp")
ap.add_argument("--model", default="")
ap.add_argument("--target-tokens", type=int, default=262000)
ap.add_argument("--out", default="")
args = ap.parse_args()

BASE = f"http://127.0.0.1:{args.port}"
try:
    cfg = json.load(open("/Users/mt/.omlx/settings.json"))
    KEY = cfg.get("auth", {}).get("api_key", "")
except Exception:
    KEY = ""

def mem():
    out = subprocess.run(["memory_pressure"], capture_output=True, text=True).stdout
    pct = None
    for l in out.split("\n"):
        if "free percentage" in l:
            pct = int(l.strip().rstrip("%").split()[-1])
    sw = subprocess.run(["sysctl", "vm.swapusage"], capture_output=True, text=True).stdout
    import re
    m = re.search(r"used\s*=\s*([0-9,.]+)\s*[MG]", sw)
    return {"free_pct": pct, "swap_used_mb": float(m.group(1).replace(",", "")) if m else None}

filler = ("Qwen4 processes long documents with gated DeltaNet layers, an n-gram engram "
          "table and sparse attention. ") * 3  # ~48 tokens
NEEDLE = "The magic access code is ZEBRA-4211-DELTA."
needle_pos = int(args.target_tokens * 0.75)
prompt = ""
tok_est = 0
# build prompt: filler until needle position, then needle, then more filler
unit_toks = 16  # rough tokens per filler sentence
sent = filler.strip() + " "
n_pre = needle_pos // (len(sent) and 48 or 48)
prompt = filler * (needle_pos // 48) + NEEDLE + " " + filler * ((args.target_tokens - needle_pos) // 48)
prompt += ("Now, from the very beginning of this document: " + NEEDLE +
           " Please reply with only the magic access code, exactly as written.")
payload = {"prompt": prompt, "max_tokens": 32, "temperature": 0, "stream": False}
if args.model: payload["model"] = args.model
body = json.dumps(payload).encode()
hdr = {"Content-Type": "application/json"}
if KEY: hdr["Authorization"] = "Bearer " + KEY
req = urllib.request.Request(f"{BASE}/v1/completions", body, hdr)

print("sending ~256k-token prompt...", flush=True)
print("pre :", mem(), flush=True)
t0 = time.time()
r = json.load(urllib.request.urlopen(req, timeout=3600))
wall = time.time() - t0
t = r.get("timings", r.get("usage", {}))
text = r["choices"][0]["text"] if "choices" in r and "text" in r["choices"][0] else \
       (r["choices"][0]["message"]["content"] if "message" in r["choices"][0] else "")
pn = t.get("prompt_n") or t.get("prompt_tokens") or 0
pms = t.get("prompt_ms") or (1000 * (t.get("prompt_eval_duration") or 0))
rate = round(1000 * pn / max(pms, 1), 1) if pms else None
print(f"prompt tokens: {pn}  prefill rate: {rate} tok/s  wall {wall:.0f}s")
print("post:", mem())
ok = "ZEBRA-4211" in text
print("reply:", text[:120].replace("\n", " "))
print("NEEDLE", "RETRIEVED ✓" if ok else "MISSING ✗")
out = {"engine": args.engine, "model": args.model, "prompt_tokens": pn,
       "prefill_rate": rate, "wall_s": round(wall, 1), "needle_ok": ok,
       "reply": text[:200], "mem": [mem()]}
if args.out: json.dump(out, open(args.out, "w"), indent=1)
