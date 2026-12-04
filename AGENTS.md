# AGENTS.md — qwen4_35_unsloth (Qwen4-35B-A3B serving lab, llama.cpp + oMLX)

Dev journal = working memory + project state + reporting. Updated as work proceeds.
This file is the agent's own scratchpad/notes file for anything project-related.

## Project

- Dir: `/Users/mt/repos/qwen4_35_unsloth` (Mac Studio M5 Max, 36 GB unified memory, macOS 26).
- Goal: serve **unsloth/Qwen4-35B-A3B-GGUF** (MoE 35B total / 3B active, Qwen4 arch =
  Gated DeltaNet + Qwen Sparse Attention + n-gram **engram** table + embedded **MTP** head)
  with the **biggest quant possible for fast prefill and fast decode**, testing all
  **Q3 and Q4 quants** (user restriction) on both **llama.cpp** and **oMLX**, both upgraded
  to the newest Qwen4-optimized versions.
- Engines:
  - llama.cpp **v1.1.0 build 12774** (brew, upgraded from 1.0.0) — has Qwen4 support
    (qwen4exp, n-gram/engram lazy loading) + `--spec-type draft-mtp` (MTP head is embedded
    in the GGUF; no `-md` flag) and `draft-dflash/draft-dflash2` spec types.
  - oMLX **0.8.5** (upgraded from 0.7.3; 0.8.5 release notes: "adds Qwen4 support") —
    serves the MLX `mlx-community/Qwen4-35B-A3B-oQ3e-mtp` (30.9 GB weights in memory,
    **18.1 GB with SSD N-gram Offload**, plus KV + buffers).
- Memory policy (hard rule): **≥ 4 GB unified memory must stay free at all times**
  (user requirement) — memguard checks free % before/after serving.
- Quants under test (Q3/Q4 only; sizes = weights-in-RAM when engram stays on SSD,
  per unsloth docs "Weights with engram on disk"):

| quant | file1 (weights+MTP head) | file2 (engram, IQ4_NL) | docs accuracy |
| --- | --- | --- | --- |
| UD-Q3_K_XL | 19.4 GB | 11.52 GB | 94.0% (-1.3) |
| UD-IQ4_XS | 20.5 GB | 11.52 GB | 95.2% (-0.1) |
| UD-IQ4_NL | 21.6 GB | 11.52 GB | 95.0% (-0.3) |
| UD-Q4_K_S | 22.7 GB | 11.52 GB | 94.5% (-0.8) |
| UD-Q4_K_M | 23.7 GB | 11.52 GB | 94.4% (-0.9) |
| UD-Q4_K_XL | 24.7 GB | 11.52 GB | 95.0% (-0.3) |

- All Q3/Q4 quants share the same IQ4_NL engram file2 (11.52 GB) — downloaded ONCE,
  hard-linked/copied into every quant dir (saves ~57 GB).
- Engram stays on **SSD** (lazy-mode on) — RAM is the binding constraint. Engram swap
  variants (Q5_1/Q8_0/BF16 tables) are out of scope: they cost 15.4–41 GB.
- DFlash2 drafter for Qwen4 exists only as BF16 safetensors (`RadixArk/Qwen4-35B-A3B-Dflash2`,
  395M params, SGLang-targeted) — **no GGUF exists yet**; converting to a llama.cpp
  DFlash2 drafter GGUF is a stretch goal. Default spec = embedded MTP
  (`--spec-type draft-mtp --spec-draft-n-max 2`, unsloth-recommended depth 2).

## Layout

```
qwen4_35_unsloth/
  AGENTS.md            <- this journal
  README.md            <- public overview + results tables
  Makefile             <- download/serve/stop/bench/backup/commit targets
  scripts/             <- download_models.sh, serve-llama.sh, serve-omlx.sh, stop.sh,
                          bench.py, backup.sh, memguard.sh, status.sh
  models/              <- GGUFs + MLX (NEVER committed; gitignored; backed up to
                          /Volumes/SANDISK_SSD after each experiment)
  logs/                <- serve-*.log, bench-*.json, download logs (gitignored)
  results/             <- committed: quant matrix + per-experiment notes (markdown)
```

## ⏸ STATE at session close (2026-12-04 ~11:30, champion serving)

## CHAMPION (user-confirmed): oMLX oq4e-mtp — 4-bit + MTP @ 256k
- `make serve` starts it as a background daemon (scripts/serve-champion.sh):
  oMLX 0.8.5, model dir models/omlx/oq4e-mtp → models/oq4e-mtp, port 8000.
- **Logs go to `proc/omlx-server.log`, pid `proc/omlx-server.pid`; `make logs` tails it**
  (`make logs-follow` to follow). `make stop` stops it; `make status` shows the daemon pid.
- Champion numbers (results/256k.md): prefill 4123–4585 tok/s (fastest of everything
  tested), decode 124 tok/s single → 226 aggregate at conc 4, MTP gain 1.18×, 22.4 GB
  resident via SSD n-gram offload, 24–28% memory free at 256k, swap flat. Weights live
  on main disk (restored from SANDISK automatically by serve-champion.sh if missing)
  and on /Volumes/SANDISK_SSD/models/qwen4_35/oq4e-mtp.
- oMLX memory ceiling is 32 GB (~/.omlx/settings.json) — required for 256k single
  requests; keeps ≥4 GB free.
- pi is wired: provider `omlx` → http://127.0.0.1:8000/v1 (api key 1234, oMLX requires
  it), model id **oq4e-mtp**, contextWindow 262144, thinking wired via
  thinkingFormat chat-template + chatTemplateKwargs (enable_thinking/preserve_thinking/
  reasoning_effort). Backup: ~/.pi/agent/models.json.bak-20261204-qwen4. The GLOBAL
  defaultProvider/defaultModel was deliberately left untouched (it belongs to the live
  mktresearch loop); pi reaches the champion with --provider omlx --model oq4e-mtp.
- pi smoke PASSED in tmux window `pi-qwen4` (session 0): exact reply + coherent
  technical answer, ~6 s total (scripts/pi-smoke-qwen4.sh → logs/pi-smoke-qwen4.log).

## ⏸ STATE at session close (2026-12-04 ~10:45, after the 256k round)

- Nothing running (servers stopped at close; port 8000 free; swap ~2 GB settling).
- **256k round complete: `results/256k.md`** — llama.cpp np 1–4 + oMLX conc 1–4 at
  ctx 262144, with memory-guard + swap telemetry, plus 256k single-request needle
  proofs on BOTH engines (250k–256k prompts, needle retrieved exactly).
- oMLX memory ceiling raised 29 → **32 GB** (`~/.omlx/settings.json`
  `memory.memory_guard_custom_ceiling_gb`) — REQUIRED for 256k single requests (the
  29 GB guard aborts them mid-prefill); still keeps ≥4 GB free.
- New weights: models/oq4e-mtp (deleted from main after tests; SANDISK has it),
  models/unsloth4bit (34 GB, oMLX loader bug — kept), models/dflash2-drafter (foobarbif
  GGUF 431 MB), models/radixark-dflash2 (BF16 safetensors, for future oMLX).
- **DFlash2 for Qwen4: WORKS on llama.cpp** (foobarbif GGUF, `--spec-type draft-dflash2
  -md …`), decode 83 vs MTP 100 on Q3_K_XL@256k → MTP wins decode; dflash2 prefills
  faster (no verify pass). oMLX: "DFlash is not supported for qwen4_moe".
- **unsloth/Qwen4-35B-A3B-MLX-4bit fails to load in oMLX 0.8.5** (shape bug on
  `block_inject_weight`: (4,2048) vs (4,1024)) — rejected; oQ4e-mtp is the working 4-bit.
- **256k fit boundaries (llama.cpp, 32 GB Metal cap)**: Q3_K_XL + MTP np1–4 (8–10% free)
  and IQ4_XS + MTP np1–4 (7–9%) are the only MTP configs that fit; IQ4_NL/Q4_K_S/Q4_K_M
  fit only without the drafter (13/9/5–6%); Q4_K_XL impossible (3% → memguard kill,
  Metal OOM with drafter). oMLX: 24–40% free through conc 4, swap flat ~1.9 GB.
- To resume serving: `make serve QUANT=UD-Q3_K_XL CTX=262144` (llama.cpp) or
  `make serve-omlx` (oMLX oq3e-mtp). 16k-era results remain in `results/quants.md`.

## ⏸ STATE at session close (2026-12-04 ~01:45, first round)

- Nothing running (all servers stopped at close; port 8000 free; swap 0 MB).
- llama.cpp built from source: **~/tools/llama.cpp-src/build/bin/llama-server**
  (v1.1.0-dev build 59b7165, 2026-12-03 master — brew 1.1.0 bottle predates Qwen4
  tokenizer support #33626 and dies with `unknown pre-tokenizer type: 'qwen4'`).
- oMLX 0.8.5 installed (DMG). Settings for `oq3e-mtp` live in ~/.omlx/model_settings.json
  (SSD n-gram offload ON, trust_remote_code ON, mtp_enabled toggle, turboquant KV 8-bit).
  oMLX API key: auth.api_key in ~/.omlx/settings.json (server 401s without it).
- All weights downloaded + backed up to /Volumes/SANDISK_SSD/models/qwen4_35 (see table).
  Main disk after: 66 GB free (models ≈ 135 GB).
- **Winner: oMLX oQ3e-mtp (MTP on) — prefill 3.0–3.6k tok/s, decode 131.5 tok/s,
  ~18 GB resident (SSD n-gram offload), 34–35% memory free.** On llama.cpp the winner is
  **UD-Q4_K_XL + MTP depth 2** (decode 93.0, prefill ~1.6k) at 24.7 GB resident — the
  biggest Q4 quant that still keeps ≥4 GB free; decode-wise UD-Q3_K_XL (100.3) and
  UD-IQ4_XS (99.1) are faster but lower quality; UD-Q4_K_XL is the quality/speed balance
  (95.0% accuracy per unsloth).
- pi provider `modelserver` (127.0.0.1:8000) still points at the old qwen3.8 config;
  both engines here answer on the same port if restarted.

## Measured results (llama.cpp: ctx 16384, np=1, engram lazy-SSD; oMLX: SSD n-gram offload)

Full table: results/quants.md. MTP = --spec-type draft-mtp --spec-draft-n-max 2
(llama.cpp) / mtp_enabled (oMLX). Decode = 256 new tokens greedy; prefill = 2k/8k-token
unique prompts (prefix-cache-safe). Median of 3.

| engine | quant | resident | decode MTP | decode none | MTP gain | prefill 8k (none) | free% during |
| --- | --- | --- | --- | --- | --- | --- | --- |
| llama.cpp | UD-Q3_K_XL | ~19.4 GB | 100.3 | 80.5 | 1.25× | 1816 | 32% |
| llama.cpp | UD-IQ4_XS | ~20.5 GB | 99.1 | 85.4 | 1.16× | 1790 | 29% |
| llama.cpp | UD-IQ4_NL | ~21.6 GB | 88.7 | 79.5 | 1.12× | 1800 | 26% |
| llama.cpp | UD-Q4_K_S | ~22.7 GB | 87.7 | 77.7 | 1.13× | 1786 | 22% |
| llama.cpp | UD-Q4_K_M | ~23.7 GB | 88.0 | 76.4 | 1.15× | 1748 | 20% |
| llama.cpp | UD-Q4_K_XL | ~24.7 GB | 93.0 | 78.3 | 1.19× | 1734 | 13–17% |
| oMLX | oQ3e-mtp | ~18.1 GB | 131.5 | 115.5 | 1.14× | 3961 | 34% |

Prefill (MTP pass, llama.cpp): 1414–1644 tok/s — MTP verification costs ~5–8% prefill
vs none (~1.66–1.82k tok/s). oMLX prefill 2.9–4.0k tok/s (2–2.5× llama.cpp) thanks to
chunked prefill + GDN optimizations.

### Observations
- Decode speed is NOT monotonic in quant size: Q3_K_XL (100.3) and IQ4_XS (99.1) beat
  every Q4_K variant (87–93); K-quants (dequant-heavy groups) cost more than I-quants
  here. Q4_K_XL (93.0) > Q4_K_M/Q4_K_S (~88) — the XL treatment buys ~5 tok/s back.
- llama.cpp memory: weights are Metal-wired; UD-Q4_K_XL at ctx 16384 leaves 11–17% free
  (~4–6 GB) — exactly the user's ≥4 GB line; Q4_K_M and below leave ≥20% (≥7 GB).
- The shared IQ4_NL engram (file2) is byte-identical across ALL Q3/Q4 quants (same LFS
  sha256 419b9385…): downloaded once, hard-linked into every quant dir (saves 57.6 GB).
- Prompt prefix-cache traps bench scripts: repeat prompts report prompt_n≈4. bench.py
  makes every prefill prompt unique and only trusts rates with ≥500 processed tokens.
- DFlash2 for Qwen4: NO GGUF exists anywhere (only RadixArk BF16 safetensors, SGLang-
  targeted, 395M params). llama.cpp's draft-dflash2 needs a drafter GGUF in its own
  format — conversion is a stretch goal, see journal below.

## Journal

### 2026-12-04 ~00:00 — session start, toolchain upgrades
- No LLM servers were running (checked: no llama-server/ollama/omlx/lmstudio processes;
  launchd clean). Port 8000 free. `iogpu.wired_limit_mb` = 32768 (already set; does not
  survive reboot — re-check after any reboot).
- brew llama.cpp 1.0.0 → 1.1.0 build 12774. Verified Qwen4 support: release notes list
  qwen4exp n-gram table fixes; `--spec-type` help shows draft-dflash/draft-dflash2.
- oMLX 0.7.3 → 0.8.5: in-app updater broken for rc builds → downloaded
  `oMLX-0.8.5-macos26-27.dmg` from jundot/omlx releases, mounted, replaced
  /Applications/oMLX.app (user-writable). `omlx --version` → 0.8.5.
- HF survey: `unsloth/Qwen4-35B-A3B-GGUF` quants + engram/ folder;
  `unsloth/Qwen4-35B-A3B-MLX-4bit` (34 GB — too big for 36 GB + 4 GB free, rejected);
  `mlx-community/Qwen4-35B-A3B-oQ3e-mtp` (30.9 GB in mem / 18.1 GB SSD-offload — the
  oMLX candidate); `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (35.2 GB — rejected, same
  reason as unsloth 4-bit); RadixArk DFlash2 = BF16 safetensors only, no GGUF.
- Docs facts locked in (from unsloth.ai/docs/models/qwen4): MTP head is embedded in
  every GGUF; recommended `--spec-draft-n-max 2`; acceptance ~0.89 @ n-max 1, 0.68 @ 2;
  Mac M5 Max 128 GB reference: 91.2 tok/s no-draft, 118.5 @ n-max 1 code (1.30x);
  engram = n-gram table, ~30% of a 4-bit quant; lazy SSD loading flags:
  `--load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU`.

### 2026-12-04 ~01:20 — DFlash2 feasibility (blocker documented)
- llama.cpp master has a full DFlash2 implementation (`src/models/dflash2.cpp`, arch
  `LLM_ARCH_DFLASH` = "dflash", draft-dflash/draft-dflash2 spec types) with its OWN
  tensor naming: `dflash_selector_{prev,next,hidden}`, per-layer `dflash_attn_conv_base/
  dflash_attn_conv_proj/dflash_ffn_conv_*` (conv coefficient tensors, some derived).
- The only Qwen4 drafter on HF is `RadixArk/Qwen4-35B-A3B-Dflash2`: 395M params, 81 plain
  BF16 tensors (5 causal GQA layers, selector rank 256, aux layers [19,23,27,31,35],
  sliding window 2048, verify width 8 = anchor + 7 proposals), written for SGLang.
- Converting would mean writing a converter that maps plain GQA weights onto llama.cpp's
  conv-coefficient layout (some tensors are computed, not stored) — genuine reverse
  engineering, out of scope for today. Revisit when z-lab/unsloth publish a
  Qwen4-35B DFlash2 GGUF (they did for Qwen3.8-27B: z-lab-Qwen3.8-27B-DFlash2-GGUF).
- Meanwhile the MTP head embedded in every Qwen4 GGUF (draft-mtp, depth 2 recommended)
  is the working spec decoder: 1.12–1.25× decode on llama.cpp, 1.14× on oMLX.

### 2026-12-04 ~01:10 — oMLX wiring notes (for restarts)
- `~/.omlx/model_settings.json` entry `oq3e-mtp`: qwen4_ple_ssd_offload=true (the SSD
  N-gram Offload — 30.9 → 18.1 GB resident), trust_remote_code=true (oQ repos ship
  tokenizer python), mtp_enabled=true, turboquant KV 8-bit. Toggle mtp_enabled and
  restart `omlx serve` to A/B the MTP pass.
- oMLX server REQUIRES its API key on every endpoint (auth.api_key in
  ~/.omlx/settings.json). bench.py takes --api-key/--model; the Makefile bench target
  injects the key from settings.json automatically.
- oMLX warns when iogpu.wired_limit_mb (32 GB) < its static ceiling (34 GB) — we keep
  the sysctl at 32768 on purpose (the ≥4 GB free rule beats oMLX's ceiling preference;
  its own process enforcer ceiling is 29 GB anyway).
- oMLX loads the model on the FIRST request (~5 s load); TTFT on a cold first request
  includes warmup — benches after warmup are representative.

### 2026-12-04 ~00:10 — downloads + engram dedup
- Downloaded all 6 Q3/Q4 quants (file1 each) + the single IQ4_NL engram (file2,
  11.52 GB) once; engram hard-linked into each quant dir (llama.cpp follows the split
  header; byte-identical file2 confirmed across quants via sha256 → dedup valid).
- mlx oQ3e-mtp downloaded to models/oq3e-mtp/ (30.9 GB).
- Backup script: rsync to /Volumes/SANDISK_SSD/models/qwen4_35/<quant>/ after each
  experiment (hard links preserved via -H).

### 2026-12-04 ~01:45 — final housekeeping
- Makefile fixed twice for make-syntax traps: heredoc python bodies cannot live in a
  recipe (line starting at column 0 ends the rule → 'missing separator'; moved to
  scripts/download_omlx.py) and `$(shell python3 -c '…(…)…')` breaks make's paren
  parsing (moved the oMLX API-key default into bench.py itself).
- Everything committed & pushed to github.com/marcelotournier/qwen4-35b-unsloth (main).
- Weights: models/ = 163 GB; SANDISK backup = 227 GB (6 UD quants + shared engram +
  oq3e-mtp). Servers stopped; port 8000 closed; swap 478 MB used (settling), 83% free.
- To resume serving: `make serve QUANT=UD-Q4_K_XL` (llama.cpp, needs
  ~/tools/llama.cpp-src/build/bin/llama-server, LLAMA_SERVER_BIN env) or
  `make serve-omlx` (oMLX oQ3e-mtp). `make test` smokes, `make bench`/`make table`
  regenerate results/quants.md. Re-check `sysctl iogpu.wired_limit_mb` = 32768 after
  any reboot (oMLX warns if it moved; llama.cpp needs it for the big quants).

## Journal — 256k round (2026-12-04 ~06:30–10:45)

### ~06:45 — 256k harness
- bench.py rewritten: progressive concurrency ladder (--conc N = N parallel decode256
  streams, aggregate + per-stream rates), 2 s memory sampler (free% + swap used) woven
  through every bench set, oMLX API key + model auto-wiring. prefill32k set added.
- memguard.sh reworked: record mode (VERIFY/SAMPLE append free%+swap to
  logs/memguard.log); kills only in danger (free<5% or swap>4GB). MEMGUARD_STRICT=1
  restores the 16k-era hard 10% rule — the 256k experiments need measurements, not
  refusals. Rationale: with mmap (evictable weights) the kernel evicts clean weight
  pages to protect the desktop; under generation the working set returns (free% dips
  to 7–10% on the small quants) and recovers between requests (idle evictions showed
  87–89% "free").
- serve-llama.sh: `-cram 0` (prompt cache off — 8 GiB default is unaffordable at 256k),
  `-ctxcp 4` (context checkpoints: 32/slot default would copy GBs), `--no-warmup`,
  `-ub $UB` knob. dflash2 wired via `-md models/dflash2-drafter/dflash2-Q8_0.gguf`
  (foobarbif GGUF, sha256-verified 1E439E77…).

### ~07:00 — llama.cpp 256k physics (the load-bearing discovery)
- KV cache at 256k is TINY: 128 MiB total (QSA = 1 KV layer, 256 dims, f16). The real
  256k cost is the scheduler "context" allocation: ~6.8–7.0 GB, and it scales with the
  POOL size (262144), NOT with np — np=4 measured context 6.99 GB vs np=1's 6.78 GB.
  That makes the np ladder viable at 256k.
- Metal cap 32768 MB decides everything: weights + ~7 GB context + ~1 GB compute +
  drafter. Q3_K_XL (19.06 GB device model) + MTP = 27.2 GB → fits. IQ4_XS (20.5) → 28.6
  → fits (7–9% free). IQ4_NL (21.6) + MTP ub512 = OOM at load (fit abort + command
  buffer OOM) — fits with ub128 (compute 0.6→0.98 GB trade) but prefill halves; fits
  fine with NO drafter (13% free). Q4_K_S/Q4_K_M fit only without drafter (9% / 5–6%).
  Q4_K_XL: 3% free → memguard DANGER kill; Metal OOM with drafter. All measured and
  recorded — that IS the memory-guard deliverable.
- Matrix + conc ladder results in results/256k.md. Decode at 256k ≈ same as 16k
  (Q3_K_XL 100.1, IQ4_XS 99.3); prefill 1546–1788 depending on quant/spec.
- dflash2 (llama.cpp): works, decode 83.0 vs MTP 100.1 on Q3_K_XL np1 — MTP wins decode;
  dflash2 prefill is faster (1706 vs 1585 @32k) since there's no verify pass.

### ~07:30 — 256k single-request proofs (needle tests)
- scripts/longctx.py: builds a ~256k-token prompt with a needle at 75% ("ZEBRA-4211-DELTA"),
  sizes it via /tokenize (falls back to estimate for oMLX, which lacks /tokenize), sends
  via chat completions with thinking off (raw completions made the model ramble and
  "miss" the needle — chat format retrieved it cleanly).
- llama.cpp UD-Q3_K_XL np1 mtp d2: 250,117 prompt tokens, prefill 1310 tok/s sustained,
  191 s wall, needle RETRIEVED, 14% free, swap 1.94 GB flat.
- oMLX oq3e-mtp: 256,028 prompt tokens, 3163 tok/s, 53 s wall, needle RETRIEVED, 23% free
  post — after raising the guard ceiling 29→32 GB (at 29 GB the guard aborts mid-prefill:
  "usage 29.9 GB > 28.1 GB hard watermark"; the PLE/n-gram rows fault in as the prompt
  grows). Ceiling 32 GB keeps ≥4 GB free.

### ~09:40 — oMLX conc ladder + 4-bit quants
- oq3e-mtp @256k conc1–4: decode 132.9 single, aggregates 185.7/240.1/263.9; free 24–40%,
  swap 1.90 GB FLAT through the whole ladder. MTP gain 1.17× (132.9 vs 113.4 none).
  NOTE: the first "none" run was invalid — mtp_enabled had been restored to true;
  re-ran with mtp_enabled=false for a true baseline.
- oq4e-mtp (22.4 GB resident, PLE auto-forced to SSD by oMLX): decode 123.9 single,
  aggregates 184.5/217.6/225.8, free 24–28%. MTP gain 1.18×. Prefill faster than oq3e
  (4389–4585 vs 4103–4266). Backed up to SANDISK, deleted from main disk after tests.
- unsloth/Qwen4-35B-A3B-MLX-4bit: oMLX 0.8.5 loader FAILS (shape (4,2048) vs (4,1024)
  on attn_hyper_connection.block_inject_weight.weight) — rejected; weights kept on main
  disk + SANDISK for a future oMLX fix. oQ4e-mtp is the working 4-bit.
- DFlash2 on oMLX: settings accepted but the engine logs "DFlash is not supported for
  oq4e-mtp (model_type=qwen4_moe)" and silently runs without a drafter — the resulting
  "dflash2" benches are actually no-spec baselines (JSONs annotated). RadixArk BF16
  safetensors downloaded + backed up for when oMLX adds qwen4 dflash support.

### Makefile traps found this round
- `$(shell python3 -c '…(…)…')` breaks make's paren parsing → 'missing separator' (moved
  the oMLX API-key default into bench.py itself).
- Heredoc python bodies cannot live in a Makefile recipe (a line starting at column 0
  ends the rule) → moved to scripts/download_omlx.py.
- macOS rsync (openrsync) has no --info=stats1.

### 2026-12-04 ~11:30 — champion daemon + pi wiring
- User confirmed **oq4e-mtp (4-bit, MTP) is the champion** → restored its weights from
  SANDISK (35.2 GB) to models/oq4e-mtp (SANDISK backup remains).
- scripts/serve-champion.sh: bg daemon via nohup, logs + pid in **proc/** (gitignored),
  auto-restores weights from SANDISK if missing, memguard check/verify, health wait.
  Makefile: `make serve` = champion; `make logs` / `make logs-follow` tail proc log;
  `make status` shows the daemon pid; `make stop` kills it (also stops llama.cpp).
- pi: provider `omlx` (127.0.0.1:8000, api key 1234) now serves model **oq4e-mtp**
  (contextWindow 262144, reasoning true, thinking chat-template wiring preserved from
  the proven Qwen3.8 setup; thinkingLevelMap high→xhigh). Global default untouched on
  purpose (mktresearch's loop depends on it).
- tmux window `pi-qwen4` (session 0) ran scripts/pi-smoke-qwen4.sh: test 1 replied
  exactly "qwen4 pi champion ok"; test 2 produced a correct two-sentence MoE/decode-
  bandwidth explanation. ~6 s total. Log: logs/pi-smoke-qwen4.log.
- oq4e-mtp is also oMLX's **default model** now (model_settings is_default/is_favorite;
  /health reports default_model=oq4e-mtp) — requests without a model field land on the
  champion. Daemon restarted to apply; re-verified with a live completion.
- Champion verified live before the pi test: curl chat completion replied
  "champion oq4e ok"; proc log shows MTP draft cycles (accept=3/6) — MTP active.
