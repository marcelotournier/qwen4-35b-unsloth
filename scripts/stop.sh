#!/bin/bash
# stop.sh [PORT] — stop any llama-server/omlx serving on PORT (or all known pids)
set -u
PORT="${1:-8000}"
cd "$(dirname "$0")/.."

for f in logs/llama-server.pid logs/omlx-server.pid; do
  if [ -f "$f" ]; then p=$(cat "$f"); kill "$p" 2>/dev/null && echo "stopped pid $p ($f)"; rm -f "$f"; fi
done
# pids listening on the port (lsof), excluding self
for p in $(lsof -t -i ":$PORT" -s TCP:LISTEN 2>/dev/null); do
  kill "$p" 2>/dev/null && echo "stopped listener pid $p on :$PORT"
done
sleep 1
# omlx managed server may leave children
pkill -f "omlx serve" 2>/dev/null && echo "killed omlx serve processes" || true
exit 0
