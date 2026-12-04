#!/bin/bash
# pi-smoke-qwen4.sh — smoke-test pi against the champion (oMLX oq4e-mtp).
# Writes logs/pi-smoke-qwen4.log. Run inside tmux: bash scripts/pi-smoke-qwen4.sh
set -u
cd "$(dirname "$0")/.."
mkdir -p logs
{
  echo "=== pi smoke @ $(date) — provider omlx, model oq4e-mtp ==="
  echo "--- test 1: exact reply"
  pi --provider omlx --model oq4e-mtp -p 'Reply with exactly: qwen4 pi champion ok' --no-session 2>&1
  echo "--- test 2: thinking + longer answer"
  pi --provider omlx --model oq4e-mtp -p 'Two-sentence answer: why is a mixture-of-experts model fast at decode?' --no-session 2>&1
  echo "=== done @ $(date) ==="
} | tee logs/pi-smoke-qwen4.log
