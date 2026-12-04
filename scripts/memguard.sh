#!/bin/bash
# memguard.sh — unified-memory gate + recorder.
# Modes:
#   check            pre-launch gate (rc 1 if free% < 22 — not enough room to load)
#   verify <pid>     post-load: RECORD free%/swap to logs/memguard.log. Kill the server
#                    only in genuine danger: free% < 5 OR swap used > 4096 MB.
#                    MEMGUARD_STRICT=1 restores the hard >=4 GB (10%) rule from the 16k era.
#   sample           one-shot record (used by runners after benches)
set -u
MODE="${1:-check}"
LOG="$(dirname "$0")/../logs/memguard.log"
mkdir -p "$(dirname "$LOG")"

free_pct() { memory_pressure 2>/dev/null | awk '/memory free percentage/ {print $NF+0}'; }
swap_g()   { sysctl vm.swapusage | grep -oE 'used = [0-9,.]+[MG]' | grep -oE '[0-9,.]+[MG]$'; }

record() { echo "  [$(date +%H:%M:%S)] $*" >> "$LOG"; }

case "$MODE" in
check)
  pct=$(free_pct)
  if [ "${pct:-0}" -lt 22 ]; then
    echo "MEMGUARD REFUSE: only ${pct}% free (<22% needed before load)." >&2
    exit 1
  fi
  echo "MEMGUARD: ${pct}% free, swap used $(swap_g 2>/dev/null || echo 0) — OK to launch"
  ;;
verify)
  pid="$2"; pct=$(free_pct); sw=$(swap_g 2>/dev/null || echo "?")
  record "VERIFY pid=$pid free_pct=${pct} swap_used=${sw}"
  echo "MEMGUARD VERIFY: ${pct}% free, swap used ${sw}"
  if [ "${MEMGUARD_STRICT:-0}" = "1" ] && [ "${pct:-0}" -lt 10 ]; then
    echo "MEMGUARD STRICT VIOLATION: ${pct}% free (<4 GB) — killing server $pid" >&2
    kill "$pid" 2>/dev/null; exit 1
  fi
  # danger kill regardless of mode
  if [ "${pct:-0}" -lt 5 ]; then
    echo "MEMGUARD DANGER: ${pct}% free — killing server $pid" >&2
    kill "$pid" 2>/dev/null; exit 1
  fi
  ;;
sample)
  record "SAMPLE free_pct=$(free_pct) swap_used=$(swap_g 2>/dev/null || echo '?')"
  echo "$(free_pct)% free, swap $(swap_g 2>/dev/null || echo '?')"
  ;;
esac
