#!/bin/bash
# run-omlx-256k.sh — oMLX 256k matrix: oQ3e-mtp + oQ4e-mtp (both SSD n-gram offload),
# conc ladder 1..4, memory/swap telemetry. Optionally dflash2 via RadixArk safetensors.
set -u
cd "$(dirname "$0")/.."
LOG=logs/memguard.log
KEY=$(python3 -c 'import json;print(json.load(open("'$HOME'/.omlx/settings.json"))["auth"]["api_key"])' 2>/dev/null)
echo "[$(date +%H:%M:%S)] === run-omlx-256k start ===" >> "$LOG"

start_omlx() { # start_omlx <model-id>
  bash scripts/stop.sh 8000 >/dev/null 2>&1; sleep 3
  nohup omlx serve --model-dir "$(pwd)/models/omlx" --port 8000 > logs/serve-omlx-$1.log 2>&1 &
  echo $! > logs/omlx-server.pid
  for i in $(seq 1 120); do
    if curl -s -m 2 -H "Authorization: Bearer $KEY" http://127.0.0.1:8000/v1/models | grep -q "$1"; then
      echo "omlx up ($1) after ${i}s"; return 0
    fi
    if ! kill -0 "$(cat logs/omlx-server.pid)" 2>/dev/null; then
      echo "OMLX DIED ($1):"; tail -15 logs/serve-omlx-$1.log; return 1
    fi
    sleep 1
  done
  echo "omlx timeout ($1)"; return 1
}

run_model() { # run_model <model-id> [dflash]
  local m="$1" dflash="${2:-0}"
  start_omlx "$m" || return 1
  local spec="mtp"; [ "$dflash" = "1" ] && spec="dflash2"
  for conc in 1 2 3 4; do
    out="logs/bench-$m-256k-conc$conc-$spec.json"
    python3 scripts/bench.py --port 8000 --quant "$m" --engine omlx-0.8.5 \
      --spec "$spec" --model "$m" --out "$out" --conc "$conc" \
      --skip-sets prefill2k
    echo "  [$(date +%H:%M:%S)] BENCH-DONE $m conc=$conc spec=$spec $(bash scripts/memguard.sh sample)" >> "$LOG"
  done
  bash scripts/stop.sh 8000 >/dev/null 2>&1
}

run_model oq3e-mtp 0
run_model oq4e-mtp 0

# dflash2 attempt: RadixArk safetensors as oMLX draft model (needs oMLX qwen4 dflash support)
if [ -s models/radixark-dflash2/model.safetensors ]; then
  python3 - <<'EOF'
import json
p = "/Users/mt/.omlx/model_settings.json"
d = json.load(open(p))
for m in ("oq3e-mtp", "oq4e-mtp"):
    d["models"][m]["dflash_enabled"] = True
    d["models"][m]["dflash_draft_model"] = "/Users/mt/repos/qwen4_35_unsloth/models/radixark-dflash2"
    d["models"][m]["dflash_verify_mode"] = "dflash"
    d["models"][m]["dflash_block_size"] = 8   # Qwen4 verify width 8 (anchor + 7 proposals)
    d["models"][m]["mtp_enabled"] = False
json.dump(d, open(p, "w"), indent=1)
print("dflash2 settings for oq3e/oq4e")
EOF
  run_model oq4e-mtp 1 || true
  # restore mtp settings
  python3 - <<'EOF'
import json
p = "/Users/mt/.omlx/model_settings.json"
d = json.load(open(p))
for m in ("oq3e-mtp", "oq4e-mtp"):
    d["models"][m]["dflash_enabled"] = False
    d["models"][m]["mtp_enabled"] = True
json.dump(d, open(p, "w"), indent=1)
print("restored mtp")
EOF
fi
bash scripts/stop.sh 8000 >/dev/null 2>&1
echo "[$(date +%H:%M:%S)] === run-omlx-256k done ===" >> "$LOG"
