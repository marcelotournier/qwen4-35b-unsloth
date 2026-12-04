#!/bin/bash
# backup.sh QUANT BACKUP_DIR — rsync a models/ subdir to the SanDisk SSD after each experiment
set -u
cd "$(dirname "$0")/.."
Q="${1:?quant}"; BACKUP="${2:-/Volumes/SANDISK_SSD/models/qwen4_35}"
[ -d "models/$Q" ] || { echo "no models/$Q"; exit 1; }
[ -d /Volumes/SANDISK_SSD ] || { echo "SANDISK SSD not mounted"; exit 1; }
mkdir -p "$BACKUP"
rsync -aH "models/$Q" "$BACKUP/" || { echo 'rsync FAILED'; exit 1; }
echo "backed up models/$Q -> $BACKUP/$Q"
echo "backed up models/$Q -> $BACKUP/$Q"
