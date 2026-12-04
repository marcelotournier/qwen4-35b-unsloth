#!/bin/bash
# status.sh [PORT] — one-glance state: server, memory, swap, disk
set -u
PORT="${1:-8000}"
echo "== port $PORT"
curl -s -m 2 "http://127.0.0.1:$PORT/health" | head -c 200 || echo "  (no server on :$PORT)"
echo
echo "== memory"
memory_pressure 2>/dev/null | tail -2
sysctl vm.swapusage
echo "== models on disk"
du -sh models/* 2>/dev/null | sed 's/^/  /'
echo "== backups"
ls /Volumes/SANDISK_SSD/models/qwen4_35 2>/dev/null | sed 's/^/  /' || echo "  (SANDISK not mounted)"
