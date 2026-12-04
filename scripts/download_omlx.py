#!/usr/bin/env python3
"""download_omlx.py — pull mlx-community/Qwen4-35B-A3B-oQ3e-mtp into models/oq3e-mtp"""
import json, os, urllib.request

REPO = "mlx-community/Qwen4-35B-A3B-oQ3e-mtp"
OUTDIR = os.path.join(os.path.dirname(__file__), "..", "models", "oq3e-mtp")
os.makedirs(OUTDIR, exist_ok=True)
d = json.load(urllib.request.urlopen("https://huggingface.co/api/models/" + REPO + "?blobs=true"))
for s in d.get("siblings", []):
    fn, sz = s["rfilename"], s.get("size") or 0
    if sz == 0:
        continue
    dst = os.path.join(OUTDIR, os.path.basename(fn))
    if os.path.exists(dst) and os.path.getsize(dst) == sz:
        print(f"skip {fn}")
        continue
    url = f"https://huggingface.co/{REPO}/resolve/main/{fn}"
    print(f">> {fn} ({sz/1e9:.2f} GB)")
    urllib.request.urlretrieve(url, dst + ".part")
    os.rename(dst + ".part", dst)
print("done")
