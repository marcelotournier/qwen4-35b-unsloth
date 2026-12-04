#!/bin/bash
# serve-llama.sh QUANT [PORT] [CTX] [NP] [SPEC] [DRAFT_N]
# llama.cpp (source build, Qwen4 support) server for unsloth Qwen4-35B-A3B UD quants.
# Engram (file2) stays on SSD: mmap + lazy-mode on + per-layer token embedding on CPU.
# SPEC: draft-mtp (embedded head) | draft-dflash2 (foobarbif Q8_0 drafter via -md) | none
set -eu
cd "$(dirname "$0")/.."
QUANT="${1:?quant}"; PORT="${2:-8000}"; CTX="${3:-32768}"; NP="${4:-1}"
SPEC="${5:-draft-mtp}"; DRAFT_N="${6:-2}"
LOG="logs/serve-$QUANT-np$NP-$SPEC.log"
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
       -ngl 999 --no-webui --metrics -cram 0 -ctxcp "${CTXCP:-4}" --no-warmup
       -ub "${UB:-512}" )

if [ "$SPEC" != "none" ]; then
  ARGS+=( --spec-type "$SPEC" --spec-draft-n-max "$DRAFT_N" )
  if [ "$SPEC" = "draft-dflash2" ]; then
    [ -s models/dflash2-drafter/dflash2-Q8_0.gguf ] || { echo "missing dflash2 drafter"; exit 1; }
    ARGS+=( -md models/dflash2-drafter/dflash2-Q8_0.gguf )
  fi
fi

echo "launching llama-server: $QUANT ctx=$CTX np=$NP spec=$SPEC depth=$DRAFT_N port=$PORT"
MEMLOG="logs/memguard.log"
{
  echo "[$(date +%H:%M:%S)] launch $QUANT ctx=$CTX np=$NP spec=$SPEC"
  echo "  pre-load: $(memory_pressure | tail -1) | swap used $(sysctl vm.swapusage | awk '{print $3}')"
} >> "$MEMLOG"

nohup "$LLAMA_SERVER_BIN" "${ARGS[@]}" > "$LOG" 2>&1 &
echo $! > logs/llama-server.pid
PID=$(cat logs/llama-server.pid)

for i in $(seq 1 240); do
  if curl -s "http://127.0.0.1:$PORT/health" | grep -q '"status":"ok"'; then
    echo "server healthy on :$PORT (pid $PID) after ${i}s"
    {
      echo "  loaded:   $(memory_pressure | tail -1) | swap used $(sysctl vm.swapusage | awk '{print $3}')"
    } >> "$MEMLOG"
    bash scripts/memguard.sh verify "$PID" || exit 1
    grep -E "n_ctx_slot|KV buffer|cache size|compute buffer|weights.*MiB|spec" "$LOG" | tail -8 | sed 's/^/  /'
    exit 0
  fi
  if ! kill -0 "$PID" 2>/dev/null; then
    echo "SERVER DIED during load — tail of $LOG:"; tail -25 "$LOG"; exit 1
  fi
  sleep 1
done
echo "TIMEOUT waiting for health — tail:"; tail -25 "$LOG"; exit 1
