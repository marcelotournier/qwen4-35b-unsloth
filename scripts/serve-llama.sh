#!/bin/bash
# serve-llama.sh QUANT [PORT] [CTX] [NP] [SPEC] [DRAFT_N]
# llama.cpp v1.1.0 server for unsloth Qwen4-35B-A3B UD quants.
# Engram (file2) stays on SSD, read on demand: mmap + lazy-mode on + per-layer token
# embedding on CPU (unsloth docs recipe). Spec = draft-mtp (head embedded, no -md).
set -eu
cd "$(dirname "$0")/.."
QUANT="${1:?quant}"; PORT="${2:-8000}"; CTX="${3:-32768}"; NP="${4:-1}"
SPEC="${5:-draft-mtp}"; DRAFT_N="${6:-2}"
LOG="logs/serve-$QUANT.log"
LLAMA_SERVER_BIN="${LLAMA_SERVER_BIN:-$HOME/tools/llama.cpp-src/build/bin/llama-server}"
[ -x "$LLAMA_SERVER_BIN" ] || LLAMA_SERVER_BIN=$(command -v llama-server)
mkdir -p logs

bash scripts/stop.sh "$PORT" >/dev/null 2>&1 || true
bash scripts/memguard.sh check || { echo "memguard refused launch"; exit 1; }

F1="models/$QUANT/$QUANT-00001-of-00002.gguf"
F2="models/$QUANT/$QUANT-00002-of-00002.gguf"
[ -s "$F1" ] || { echo "missing $F1 — make download QUANT=$QUANT"; exit 1; }
[ -s "$F2" ] || { echo "missing $F2 (engram) — make download QUANT=$QUANT"; exit 1; }

ARGS=( -m "$F1" --port "$PORT" -c "$CTX" -np "$NP" -fa on
       --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU
       -ngl 999 --no-webui --metrics )

if [ "$SPEC" != "none" ]; then
  ARGS+=( --spec-type "$SPEC" --spec-draft-n-max "$DRAFT_N" )
fi

echo "launching llama-server: $QUANT ctx=$CTX np=$NP spec=$SPEC depth=$DRAFT_N port=$PORT"
nohup "$LLAMA_SERVER_BIN" "${ARGS[@]}" > "$LOG" 2>&1 &
echo $! > logs/llama-server.pid

for i in $(seq 1 120); do
  if curl -s "http://127.0.0.1:$PORT/health" | grep -q '"status":"ok"'; then
    echo "server healthy on :$PORT (pid $(cat logs/llama-server.pid)) after ${i}s"
    bash scripts/memguard.sh verify "$(cat logs/llama-server.pid)" || exit 1
    grep -E "memory|KV|cache|n_ctx|spec" "$LOG" | tail -12 | sed 's/^/  /'
    exit 0
  fi
  if ! kill -0 "$(cat logs/llama-server.pid)" 2>/dev/null; then
    echo "SERVER DIED during load — tail of $LOG:"; tail -25 "$LOG"; exit 1
  fi
  sleep 1
done
echo "TIMEOUT waiting for health — tail:"; tail -25 "$LOG"; exit 1
