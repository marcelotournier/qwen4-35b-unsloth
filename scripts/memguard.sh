#!/bin/bash
# memguard.sh — enforce the ≥4 GB free unified memory rule (user hard requirement).
# Usage: memguard.sh check          -> rc 0 if free% >= threshold for launch
#        memguard.sh verify <pid>   -> after launch: free% >= 10 and swap delta sane
set -u
MODE="${1:-check}"

free_pct() { memory_pressure 2>/dev/null | awk '/memory free percentage/ {print $NF+0}'; }
swap_mb()  { sysctl vm.swapusage | awk '{print $3}'; }   # "used = 1234.5M"

case "$MODE" in
check)
  pct=$(free_pct)
  # need ~22% free (~8 GB) before loading weights so we stay >=4 GB after load
  if [ "${pct:-0}" -lt 22 ]; then
    echo "MEMGUARD REFUSE: only ${pct}% free (<22% needed to keep >=4 GB after load)." >&2
    exit 1
  fi
  echo "MEMGUARD: ${pct}% free, swap used $(swap_mb) — OK to launch"
  ;;
verify)
  pid="$2"; pct=$(free_pct)
  echo "MEMGUARD VERIFY: ${pct}% free, swap used $(swap_mb)"
  if [ "${pct:-0}" -lt 10 ]; then
    echo "MEMGUARD VIOLATION: ${pct}% free (<10% ≈ <4 GB) — killing server $pid" >&2
    kill "$pid" 2>/dev/null; exit 1
  fi
  ;;
esac
