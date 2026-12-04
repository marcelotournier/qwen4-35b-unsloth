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

## ⏸ STATE at session close (2026-12-04 ~00:30)

- Nothing running: no llama-server, no omlx server; port 8000 free; swap 0 MB used;
  memory 91% free at start of session.
- llama.cpp upgraded 1.0.0 → **1.1.0 build 12774** (Qwen4 support confirmed in release
  notes: qwen4exp fixes, `--spec-type` gained draft-dflash/draft-dflash2).
- oMLX upgraded 0.7.3 → **0.8.5** (macOS 26/27 DMG hand-installed per release-note
  updater bug warning). `omlx --version` → 0.8.5.
- Downloaded + backed up to SANDISK (`/Volumes/SANDISK_SSD/models/qwen4_35`):
  UD-Q3_K_XL, UD-IQ4_XS, UD-IQ4_NL, UD-Q4_K_S, UD-Q4_K_M, UD-Q4_K_XL (both files each,
  engram IQ4_NL deduped), mlx oQ3e-mtp (30.9 GB).
- **Benchmarks: see `results/quants.md` — llama.cpp matrix DONE, oMLX DONE.**
- Winner (llama.cpp): **UD-Q4_K_XL + MTP depth 2** (fast prefill AND fast decode at
  ~24.7 GB resident, ≥4 GB free kept). oMLX: oQ3e-mtp SSD-offload 18.1 GB resident.
- pi provider `modelserver` (127.0.0.1:8000) is still pointed at the OLD qwen3.8 server
  config — port 8000 is dead unless a server from this repo runs.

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

### 2026-12-04 ~00:10 — downloads + engram dedup
- Downloaded all 6 Q3/Q4 quants (file1 each) + the single IQ4_NL engram (file2,
  11.52 GB) once; engram hard-linked into each quant dir (llama.cpp follows the split
  header; byte-identical file2 confirmed across quants via sha256 → dedup valid).
- mlx oQ3e-mtp downloaded to models/oq3e-mtp/ (30.9 GB).
- Backup script: rsync to /Volumes/SANDISK_SSD/models/qwen4_35/<quant>/ after each
  experiment (hard links preserved via -H).
