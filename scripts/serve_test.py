#!/usr/bin/env python3
"""serve_test.py [PORT] — smoke test: one chat completion + timings."""
import json, sys, urllib.request
port = sys.argv[1] if len(sys.argv) > 1 else "8000"
body = json.dumps({
    "messages": [{"role": "user", "content": "Reply with exactly: qwen4 ok"}],
    "max_tokens": 32, "temperature": 0,
    "chat_template_kwargs": {"enable_thinking": False},
}).encode()
req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions", body,
                             {"Content-Type": "application/json"})
r = json.load(urllib.request.urlopen(req, timeout=300))
msg = r["choices"][0]["message"]["content"].strip()
t = r.get("timings", {})
print("reply:", msg[:60])
print(f"prefill: {t.get('prompt_n')} tok / {t.get('prompt_ms')} ms "
      f"= {t.get('prompt_per_token', 0) or 0:.1f} tok/s" if t.get("prompt_n") else "")
print(f"decode : {t.get('predicted_n')} tok / {t.get('predicted_ms')} ms "
      f"= {1000 * t.get('predicted_n', 0) / max(t.get('predicted_ms', 1), 1):.1f} tok/s")
ok = "qwen4 ok" in msg.lower()
print("SMOKE", "PASS" if ok else "FAIL", flush=True)
