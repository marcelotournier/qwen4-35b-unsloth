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

## Champion: oMLX `oq4e-mtp` (4-bit + MTP) — `make serve`

The measured winner of the whole lab (see `results/256k.md`): fastest prefill of
anything tested (4123–4585 tok/s), decode 124 tok/s single → 226 aggregate at conc 4,
MTP gain 1.18×, 22.4 GB resident via SSD n-gram offload, 24–28 % memory free at 256k,
swap flat.

```sh
make serve          # start the champion daemon (oMLX oq4e-mtp @ :8000)
make logs           # tail the daemon log (proc/omlx-server.log)
make logs-follow    # follow it
make status         # daemon pid + memory + swap
make stop           # stop the daemon (and any llama.cpp server)
```

Weights auto-restore from the SanDisk backup if missing. pi is wired to it: provider
`omlx` → `http://127.0.0.1:8000/v1`, model id `oq4e-mtp`, 262144 context, thinking via
chat-template kwargs. Smoke: `pi --provider omlx --model oq4e-mtp -p '...' --no-session`.

### Configure pi with the champion — one-line prompt (paste into pi)

```text
Merge this provider into ~/.pi/agent/models.json (create the file if missing, preserve all existing providers and settings, merge do not overwrite), then do a pi smoketest: {"providers":{"omlx":{"baseUrl":"http://127.0.0.1:8000/v1","api":"openai-completions","apiKey":"1234","authHeader":true,"compat":{"supportsDeveloperRole":false,"supportsReasoningEffort":false,"thinkingFormat":"chat-template","chatTemplateKwargs":{"enable_thinking":{"$var":"thinking.enabled"},"preserve_thinking":true,"reasoning_effort":{"$var":"thinking.effort"}},"maxTokensField":"max_tokens","thinkingTokenBudgetField":"thinking_token_budget"},"models":[{"id":"oq4e-mtp","name":"Qwen4-35B-A3B oQ4e-mtp (champion)","reasoning":true,"input":["text","image"],"cost":{"input":0,"output":0,"cacheRead":0,"cacheWrite":0},"contextWindow":262144,"maxTokens":32768,"thinkingLevelMap":{"minimal":"low","low":"low","medium":"medium","high":"xhigh","xhigh":"xhigh","max":null}}]}}}
```

## Quick start (llama.cpp experiments)

```sh
make help
make download QUANT=UD-Q4_K_XL      # pull weights+engram from HF
make serve-llama QUANT=UD-Q4_K_XL   # llama.cpp, MTP depth 2, port 8000
make test                           # smoke test
make bench QUANT=UD-Q4_K_XL         # prefill/decode bench -> logs/bench-*.json
make backup QUANT=UD-Q4_K_XL        # rsync to /Volumes/SANDISK_SSD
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

## 256k context + concurrency 1–4 (`results/256k.md`)

Both engines proven end-to-end at **ctx 262144** — 250k–256k-token prompts with a
mid-document needle retrieved exactly:

| engine | 256k single request | decode conc1 → conc4 (aggregate) | free mem | swap |
| --- | --- | --- | --- | --- |
| **oMLX oq3e-mtp (MTP)** | 256,028 tok, 3163 tok/s prefill ✓ | 133 → 264 | 24–40% | flat 1.9 GB |
| oMLX oq4e-mtp (MTP, 4-bit) | — (guard ceiling) | 124 → 226 | 24–28% | flat 1.9 GB |
| llama.cpp UD-Q3_K_XL (MTP d2, np1–4) | 250,117 tok, 1310 tok/s ✓ | 100 → 190 | 8–10% | flat 1.2 GB |
| llama.cpp UD-IQ4_XS (MTP d2, np1–4) | — | 99 → 191 | 7–9% | flat 1.5 GB |

- At 256k, llama.cpp fits only Q3_K_XL / IQ4_XS *with* MTP (8–10% / 7–9% free);
  IQ4_NL/Q4_K_S/Q4_K_M fit only without the drafter; **UD-Q4_K_XL is impossible**
  (3% free → memguard kill; Metal OOM). The 256k cost is a ~7 GB scheduler context
  allocation that scales with the token pool, not with np — KV itself is only 128 MiB
  (QSA = 1 KV layer).
- oMLX keeps 24–40% free through the whole ladder (SSD n-gram offload) but its 29 GB
  memory-guard ceiling aborts 256k single requests — raise
  `memory.memory_guard_custom_ceiling_gb` to 32 (still ≥4 GB free).
- DFlash2 for Qwen4: **works on llama.cpp** (`foobarbif` GGUF drafter, decode 83 vs MTP's
  100 — MTP wins decode, dflash2 wins prefill); **oMLX does not support it for qwen4_moe**.
- unsloth MLX-4bit does not load in oMLX 0.8.5 (loader shape bug); oQ4e-mtp is the
  working 4-bit (fastest prefill measured: 4585 tok/s).

## DFlash2 status
The Qwen4 DFlash2 drafter exists only as BF16 safetensors (`RadixArk/Qwen4-35B-A3B-Dflash2`,
SGLang-targeted) — no GGUF exists anywhere yet, so llama.cpp's `--spec-type draft-dflash2`
cannot be used for Qwen4 today. Engram (SSD lazy loading) + embedded MTP are fully wired
up. See AGENTS.md for the conversion feasibility notes.
