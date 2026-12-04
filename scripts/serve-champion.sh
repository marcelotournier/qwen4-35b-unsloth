#!/bin/bash
# serve-champion.sh — start the CHAMPION (oMLX oq4e-mtp, 4-bit + MTP, SSD n-gram offload)
# as a background daemon. Logs + pid live in proc/ (check with `make logs`).
# Champion rationale (results/256k.md): fastest prefill of everything tested
# (4389–4585 tok/s), decode 124 tok/s single / 226 aggregate at conc 4, 24–28% memory
# free at 256k, swap flat — the only config that serves 256k with headroom to spare.
set -u
cd "$(dirname "$0")/.."
PORT="${PORT:-8000}"
MODEL="${MODEL:-oq4e-mtp}"
mkdir -p proc logs

bash scripts/stop.sh "$PORT" >/dev/null 2>&1 || true
bash scripts/memguard.sh check || exit 1

# restore champion weights from the SANDISK backup if missing
if [ ! -s "models/$MODEL/model-00007-of-00007.safetensors" ]; then
  echo "restoring champion weights from /Volumes/SANDISK_SSD ..."
  rsync -aH "/Volumes/SANDISK_SSD/models/qwen4_35/$MODEL" models/ || { echo "restore FAILED"; exit 1; }
fi

mkdir -p models/omlx
ln -sfn "../$MODEL" "models/omlx/$MODEL"

OMLX_KEY=$(python3 -c 'import json;print(json.load(open("'$HOME'/.omlx/settings.json")).get("auth",{}).get("api_key",""))' 2>/dev/null)
echo "[$(date +%H:%M:%S)] serve-champion: $MODEL on :$PORT" >> proc/omlx-server.log
nohup omlx serve --model-dir "$(pwd)/models/omlx" --port "$PORT" \
  > proc/omlx-server.log 2>&1 &
echo $! > proc/omlx-server.pid
echo "champion daemon launching (pid $(cat proc/omlx-server.pid)) — logs: proc/omlx-server.log"

for i in $(seq 1 120); do
  if curl -s -m 2 -H "Authorization: Bearer $OMLX_KEY" "http://127.0.0.1:$PORT/v1/models" | grep -q "$MODEL"; then
    echo "champion up on :$PORT after ${i}s (loads on first request)"
    bash scripts/memguard.sh verify "$(cat proc/omlx-server.pid)" || exit 1
    exit 0
  fi
  if ! kill -0 "$(cat proc/omlx-server.pid)" 2>/dev/null; then
    echo "CHAMPION DIED — tail:"; tail -20 proc/omlx-server.log; exit 1
  fi
  sleep 1
done
echo "TIMEOUT — tail:"; tail -20 proc/omlx-server.log; exit 1
