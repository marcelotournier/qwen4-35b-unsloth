# qwen4_35_unsloth — serve Qwen4-35B-A3B (unsloth UD-Q3/Q4 GGUFs + oMLX MLX) on 36 GB M5 Max
# Self-documenting Makefile: `make` or `make help`.

SHELL := /bin/bash
.DEFAULT_GOAL := help

QUANT   ?= UD-Q4_K_XL
PORT    ?= 8000
CTX     ?= 32768
NP      ?= 2
SPEC    ?= draft-mtp
DRAFT_N ?= 2
BACKUP  ?= /Volumes/SANDISK_SSD/models/qwen4_35
HF      ?= https://huggingface.co
REPO    := unsloth/Qwen4-35B-A3B-GGUF
OMLX_M  := mlx-community/Qwen4-35B-A3B-oQ3e-mtp
Q3Q4    := UD-Q3_K_XL UD-IQ4_XS UD-IQ4_NL UD-Q4_K_S UD-Q4_K_M UD-Q4_K_XL
# llama.cpp 1.1.0 brew bottle predates Qwen4 support (#33626) — use the source build
export LLAMA_SERVER_BIN ?= $(HOME)/tools/llama.cpp-src/build/bin/llama-server

.PHONY: help quants download download-engram download-omlx serve serve-llama serve-omlx stop status test bench bench-all backup backup-all table commit push sync

### Serving lab
help: ## show this help
	@printf 'qwen4_35_unsloth — Qwen4-35B-A3B serving lab (llama.cpp 1.1.0 + oMLX 0.8.5)\n\nUsage: make <target> [VAR=value]\n'
	@awk 'BEGIN{FS=":.*##"} /^### /{printf "\n%s\n", substr($$0,5); next} /^[a-zA-Z0-9_.-]+:.*##/{printf "  %-16s %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	@printf '\nVars: QUANT=$(QUANT) PORT=$(PORT) CTX=$(CTX) NP=$(NP) SPEC=$(SPEC) DRAFT_N=$(DRAFT_N)\nQuants: $(Q3Q4)\nDocs: AGENTS.md  Results: results/quants.md\n'

quants: ## list downloaded quants with sizes
	@for q in $(Q3Q4); do f=models/$$q; if [ -d "$$f" ]; then s=$$(du -sh "$$f" 2>/dev/null | cut -f1); printf '  %-12s %s  %s\n' "$$q" "$$s" "OK"; else printf '  %-12s %s  MISSING\n' "$$q" "-"; fi; done

download: ## download QUANT file1 (weights+MTP) from HF, then link the shared engram
	@mkdir -p models/$(QUANT)
	@if [ ! -s models/$(QUANT)/$(QUANT)-00001-of-00002.gguf ]; then \
	  echo ">> $(REPO)/$(QUANT) file1 (weights + MTP head)"; \
	  curl -L -C - "$(HF)/$(REPO)/$(QUANT)/Qwen4-35B-A3B-$(QUANT)-00001-of-00002.gguf" \
	    -o models/$(QUANT)/$(QUANT)-00001-of-00002.gguf.part && \
	  mv models/$(QUANT)/$(QUANT)-00001-of-00002.gguf.part models/$(QUANT)/$(QUANT)-00001-of-00002.gguf; \
	fi
	@$(MAKE) --no-print-directory link-engram QUANT=$(QUANT)
	@ls -la models/$(QUANT)

download-engram: ## download the shared IQ4_NL engram ONCE (all Q3/Q4 file2s are byte-identical, same LFS hash)
	@mkdir -p models/engram-IQ4_NL
	@if [ ! -s models/engram-IQ4_NL/engram-IQ4_NL.gguf ]; then \
	  echo ">> shared IQ4_NL engram (11.52 GB, from UD-Q4_K_XL file2)"; \
	  curl -L -C - "$(HF)/$(REPO)/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf" \
	    -o models/engram-IQ4_NL/engram-IQ4_NL.gguf.part && \
	  mv models/engram-IQ4_NL/engram-IQ4_NL.gguf.part models/engram-IQ4_NL/engram-IQ4_NL.gguf; \
	fi
	@ls -la models/engram-IQ4_NL

link-engram: ## hard-link the shared engram into models/$(QUANT) as file2 (dedup: same LFS sha256)
	@if [ ! -s models/engram-IQ4_NL/engram-IQ4_NL.gguf ]; then \
	  $(MAKE) --no-print-directory download-engram; fi
	@if [ ! -s models/$(QUANT)/$(QUANT)-00002-of-00002.gguf ]; then \
	  ln models/engram-IQ4_NL/engram-IQ4_NL.gguf models/$(QUANT)/$(QUANT)-00002-of-00002.gguf; \
	  echo "linked engram -> models/$(QUANT)/$(QUANT)-00002-of-00002.gguf"; fi

download-omlx: ## download oMLX model (oQ3e-mtp) into models/
	@mkdir -p models/oq3e-mtp
	@python3 - <<'PYEOF'
import json, urllib.request, os
repo = "$(OMLX_M)"
api = "https://huggingface.co/api/models/" + repo + "?blobs=true"
d = json.load(urllib.request.urlopen(api))
outdir = "models/oq3e-mtp"
os.makedirs(outdir, exist_ok=True)
for s in d.get("siblings", []):
    fn, sz = s["rfilename"], s.get("size") or 0
    if sz == 0: continue
    dst = os.path.join(outdir, os.path.basename(fn))
    if os.path.exists(dst) and os.path.getsize(dst) == sz:
        print(f"skip {fn}"); continue
    url = f"https://huggingface.co/{repo}/resolve/main/{fn}"
    print(f">> {fn} ({sz/1e9:.2f} GB)")
    urllib.request.urlretrieve(url, dst + ".part")
    os.rename(dst + ".part", dst)
PYEOF

serve: serve-llama ## alias for serve-llama

serve-llama: ## llama.cpp server for QUANT (MTP $(SPEC) depth $(DRAFT_N), engram lazy-SSD)
	@bash scripts/serve-llama.sh "$(QUANT)" "$(PORT)" "$(CTX)" "$(NP)" "$(SPEC)" "$(DRAFT_N)"

serve-omlx: ## oMLX server for oQ3e-mtp (SSD n-gram offload)
	@bash scripts/serve-omlx.sh "$(PORT)"

stop: ## stop any server on $(PORT) (llama.cpp or omlx)
	@bash scripts/stop.sh "$(PORT)"

status: ## server status, memory, swap
	@bash scripts/status.sh "$(PORT)"

test: ## smoke test against the running server
	@bash scripts/serve_test.py "$(PORT)"

bench: ## bench QUANT via the running server; OUT=... SPEC=... ENGINE=... MODEL=... override
	@python3 scripts/bench.py --port "$(PORT)" --quant "$(QUANT)" --engine "$(ENGINE)" \
	  --spec "$(SPEC)" --out "$(OUT)" --model "$(MODEL)" \
	  --api-key "$(shell python3 -c 'import json;print(json.load(open("$(HOME)/.omlx/settings.json")).get("auth",{}).get("api_key",""))' 2>/dev/null)"

bench-all: ## bench every downloaded quant: MTP d2 pass + no-spec pass, backup after each
	@for q in $(Q3Q4); do \
	  if [ -d models/$$q/ ]; then \
	    for spec in draft-mtp none; do \
	      tag=mtp2; [ $$spec = none ] && tag=none; \
	      $(MAKE) --no-print-directory serve-llama QUANT=$$q SPEC=$$spec CTX=16384 NP=1 || break; \
	      sleep 2; \
	      $(MAKE) --no-print-directory bench QUANT=$$q SPEC=$$tag OUT=logs/bench-$$q-$$tag.json || break; \
	      $(MAKE) --no-print-directory stop >/dev/null; sleep 3; \
	    done; \
	    $(MAKE) --no-print-directory backup QUANT=$$q; \
	  fi; \
	done; $(MAKE) --no-print-directory table

backup: ## rsync QUANT (or oq3e-mtp with QUANT=oq3e-mtp) to $(BACKUP)
	@bash scripts/backup.sh "$(QUANT)" "$(BACKUP)"

backup-all: ## backup every downloaded quant dir
	@for q in $(Q3Q4) oq3e-mtp engram-IQ4_NL; do \
	  [ -d models/$$q ] && $(MAKE) --no-print-directory backup QUANT=$$q; done

table: ## regenerate results/quants.md from logs/bench-*.json
	@python3 scripts/make_table.py

commit: ## stage + commit (MSG="...")
	@git add -A && git commit -m "$(MSG)" || true

push: ## push to origin
	@git push origin $(shell git branch --show-current)

sync: commit push ## commit + push
