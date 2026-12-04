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

## Results (M5 Max, 36 GB, ≥4 GB kept free)

Decode = 256 new tokens greedy (MTP depth 2 on / off); prefill = 2k/8k-token prompts.
Full matrix: [results/quants.md](results/quants.md).

| engine | quant | decode MTP | decode none | prefill 8k (none) | resident |
| --- | --- | --- | --- | --- | --- |
| llama.cpp 1.1.0-dev | UD-Q3_K_XL | **100.3** | 80.5 | 1816 | ~19.4 GB |
| llama.cpp | UD-IQ4_XS | 99.1 | 85.4 | 1790 | ~20.5 GB |
| llama.cpp | UD-IQ4_NL | 88.7 | 79.5 | 1800 | ~21.6 GB |
| llama.cpp | UD-Q4_K_S | 87.7 | 77.7 | 1786 | ~22.7 GB |
| llama.cpp | UD-Q4_K_M | 88.0 | 76.4 | 1748 | ~23.7 GB |
| llama.cpp | UD-Q4_K_XL | 93.0 | 78.3 | 1734 | ~24.7 GB |
| oMLX 0.8.5 | oQ3e-mtp | **131.5** | 115.5 | **3961** | ~18.1 GB |

**Verdicts:** overall winner = oMLX `oQ3e-mtp` with MTP (131.5 tok/s decode,
3.6–4.0k tok/s prefill, ~18 GB resident thanks to SSD n-gram offload). On llama.cpp,
UD-Q4_K_XL + MTP depth 2 is the biggest-quant balance (95.0% accuracy, decode 93 tok/s);
UD-Q3_K_XL / UD-IQ4_XS decode faster (99–100 tok/s) at lower quality. MTP gains
decode 1.12–1.25× and costs ~5–8% prefill. Decode is not monotonic in quant size:
I-quants dequant cheaper than K-quants on this GPU path.

## DFlash2 status
The Qwen4 DFlash2 drafter exists only as BF16 safetensors (`RadixArk/Qwen4-35B-A3B-Dflash2`,
SGLang-targeted) — no GGUF exists anywhere yet, so llama.cpp's `--spec-type draft-dflash2`
cannot be used for Qwen4 today. Engram (SSD lazy loading) + embedded MTP are fully wired
up. See AGENTS.md for the conversion feasibility notes.
