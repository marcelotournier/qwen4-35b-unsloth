#!/bin/bash
# run256k.sh — llama.cpp 256k-context matrix: quants × np ladder (1..4) × conc ladder (1..np)
# spec = draft-mtp d2 everywhere; memory guard + swap telemetry to logs/memguard.log
set -u
cd "$(dirname "$0")/.."
CTX=262144
Q3Q4="${Q3Q4:-UD-Q3_K_XL UD-IQ4_XS UD-IQ4_NL UD-Q4_K_S UD-Q4_K_M UD-Q4_K_XL}"
LOG=logs/memguard.log
echo "[$(date +%H:%M:%S)] === run256k start (ctx=$CTX) ===" >> "$LOG"

record() { echo "  [$$(date +%H:%M:%S)] $*" >> "$LOG"; }
mem() { memory_pressure | tail -1 | awk '{print "free_pct="$NF}'; }

for q in $Q3Q4; do
  for np in 1 2 3 4; do
    tag="256k-np$np"
    if ! bash scripts/serve-llama.sh "$q" 8000 "$CTX" "$np" draft-mtp 2; then
      record "REFUSED/DEAD: $q $tag" ; bash scripts/stop.sh 8000 >/dev/null 2>&1
      break   # higher np only worse for this quant
    fi
    sleep 2
    out="logs/bench-$q-$tag-mtp2.json"
    python3 scripts/bench.py --port 8000 --quant "$q" --engine llama.cpp \
      --spec "mtp-d2-np$np" --out "$out" --conc "$np" --skip-sets prefill2k
    record "BENCH-DONE: $q $tag $(mem) swap=$(sysctl vm.swapusage | awk '{print $6}')"
    bash scripts/stop.sh 8000 >/dev/null 2>&1
    sleep 3
  done
done

# dflash2 comparison on the smallest quant (np=1)
if bash scripts/serve-llama.sh UD-Q3_K_XL 8000 "$CTX" 1 draft-dflash2 2; then
  sleep 2
  python3 scripts/bench.py --port 8000 --quant UD-Q3_K_XL --engine llama.cpp \
    --spec dflash2-np1 --out logs/bench-UD-Q3_K_XL-256k-np1-dflash2.json --conc 1 --skip-sets prefill2k
  record "BENCH-DONE: dflash2 np1 $(mem)"
fi
bash scripts/stop.sh 8000 >/dev/null 2>&1
echo "[$(date +%H:%M:%S)] === run256k done ===" >> "$LOG"
