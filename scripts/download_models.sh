#!/bin/bash
# download_models.sh — pull Qwen4-35B-A3B quants (Q3/Q4 only) from unsloth HF, dedup engram.
# Order: biggest Q4 first (primary candidate), then the rest, then the oMLX model.
set -u
cd "$(dirname "$0")/.."
mkdir -p models logs
DL="logs/download.log"
REPO="unsloth/Qwen4-35B-A3B-GGUF"
URL="https://huggingface.co"
ORDER="UD-Q4_K_XL UD-Q4_K_M UD-Q4_K_S UD-IQ4_NL UD-IQ4_XS UD-Q3_K_XL"

dl() { # dl <url> <dst>
  local url="$1" dst="$2"
  if [ -s "$dst" ]; then echo "skip $(basename "$dst")"; return 0; fi
  echo ">> $dst" >> "$DL"
  curl -L -C - "$url" -o "$dst.part" >> "$DL" 2>&1 && mv "$dst.part" "$dst" || return 1
}

# shared engram first (byte-identical file2 across all Q3/Q4 quants; same LFS sha256)
mkdir -p models/engram-IQ4_NL
dl "$URL/$REPO/resolve/main/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf" \
   models/engram-IQ4_NL/engram-IQ4_NL.gguf

for q in $ORDER; do
  mkdir -p "models/$q"
  dl "$URL/$REPO/resolve/main/$q/Qwen4-35B-A3B-$q-00001-of-00002.gguf" \
     "models/$q/$q-00001-of-00002.gguf"
  # hard-link the shared engram as file2 (dedup)
  if [ -s models/engram-IQ4_NL/engram-IQ4_NL.gguf ] && [ ! -s "models/$q/$q-00002-of-00002.gguf" ]; then
    ln models/engram-IQ4_NL/engram-IQ4_NL.gguf "models/$q/$q-00002-of-00002.gguf"
    echo "linked engram -> $q" >> "$DL"
  fi
done

# oMLX model: oQ3e-mtp (30.9 GB in mem / 18.1 GB with SSD n-gram offload)
python3 - <<'PYEOF' >> "$DL" 2>&1
import json, urllib.request, os
repo = "mlx-community/Qwen4-35B-A3B-oQ3e-mtp"
d = json.load(urllib.request.urlopen("https://huggingface.co/api/models/" + repo + "?blobs=true"))
outdir = "models/oq3e-mtp"
os.makedirs(outdir, exist_ok=True)
for s in d.get("siblings", []):
    fn, sz = s["rfilename"], s.get("size") or 0
    if sz == 0: continue
    dst = os.path.join(outdir, os.path.basename(fn))
    if os.path.exists(dst) and os.path.getsize(dst) == sz:
        print(f"skip {fn}"); continue
    url = f"https://huggingface.co/{repo}/resolve/main/{fn}"
    print(f">> {fn} ({sz/1e9:.2f} GB)")
    urllib.request.urlretrieve(url, dst + ".part")
    os.rename(dst + ".part", dst)
PYEOF

echo "ALL DOWNLOADS DONE" >> "$DL"
