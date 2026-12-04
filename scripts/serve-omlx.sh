#!/bin/bash
# serve-omlx.sh [PORT] — oMLX 0.8.5 server for mlx-community Qwen4-35B-A3B-oQ3e-mtp
# 30.9 GB weights in memory / 18.1 GB with SSD N-gram Offload (model setting).
set -u
cd "$(dirname "$0")/.."
PORT="${1:-8000}"
LOG="logs/serve-omlx.log"
mkdir -p logs

bash scripts/stop.sh "$PORT" >/dev/null 2>&1 || true
bash scripts/memguard.sh check || { echo "memguard refused launch"; exit 1; }

# serve from models/omlx/ (symlinked model dir keeps omlx away from the GGUF dirs)
mkdir -p models/omlx
ln -sfn ../oq3e-mtp models/omlx/oq3e-mtp
OMLX_KEY=$(python3 -c 'import json;print(json.load(open("$HOME/.omlx/settings.json")).get("auth",{}).get("api_key",""))' 2>/dev/null)
nohup omlx serve --model-dir "$(pwd)/models/omlx" --port "$PORT" \
  --memory-guard balanced > "$LOG" 2>&1 &
echo $! > logs/omlx-server.pid
echo "omlx launching (pid $(cat logs/omlx-server.pid)) — model id 'oq3e-mtp'"
for i in $(seq 1 240); do
  if curl -s -m 2 -H "Authorization: Bearer $OMLX_KEY" "http://127.0.0.1:$PORT/v1/models" | grep -q "oq3e-mtp"; then
    echo "omlx healthy on :$PORT after ${i}s"
    bash scripts/memguard.sh verify "$(cat logs/omlx-server.pid)" || exit 1
    exit 0
  fi
  if ! kill -0 "$(cat logs/omlx-server.pid)" 2>/dev/null; then
    echo "OMLX DIED — tail:"; tail -25 "$LOG"; exit 1
  fi
  sleep 1
done
echo "TIMEOUT — tail:"; tail -25 "$LOG"; exit 1
