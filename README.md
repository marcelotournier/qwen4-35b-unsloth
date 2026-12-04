# qwen4_35_unsloth — serving Qwen4-35B-A3B on a 36 GB Mac (llama.cpp + oMLX)

Serving lab for **unsloth/Qwen4-35B-A3B-GGUF** (MoE 35B/3B active, hybrid thinking,
1M native context) on an Apple M5 Max Mac Studio with **36 GB unified memory**,
keeping **≥ 4 GB free** for the desktop at all times.

Engines: **llama.cpp v1.1.0** (Qwen4/qwen4exp support, embedded-MTP speculative decoding,
engram table lazily read from SSD) and **oMLX 0.8.5** (Qwen4 support; MLX oQ3e-mtp with
SSD N-gram offload).

Quants tested: **Q3 and Q4 Dynamic (UD) GGUFs only** (user restriction) — see
[results/quants.md](results/quants.md) for the full matrix and
[AGENTS.md](AGENTS.md) for the dev journal.

## Quick start

```sh
make help
make download QUANT=UD-Q4_K_XL      # pull weights+engram from HF
make serve QUANT=UD-Q4_K_XL         # llama.cpp, MTP depth 2, port 8000
make test                           # smoke test
make bench QUANT=UD-Q4_K_XL         # prefill/decode bench -> logs/bench-*.json
make backup QUANT=UD-Q4_K_XL        # rsync to /Volumes/SANDISK_SSD
make serve-omlx                     # oMLX oQ3e-mtp (SSD n-gram offload)
make stop
```

GGUFs are gitignored — never commit weights. Backups live on the SanDisk SSD.
