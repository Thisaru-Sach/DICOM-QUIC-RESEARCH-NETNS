#!/usr/bin/env bash
# window_t1.sh: rerun of T1 loss-window trials, 15 s gap so no trial starts inside a window.
set -u
cd "$(dirname "$0")/.."
for r in $(seq 1 6); do
  for L in 40 60; do
    echo "##### $(date '+%F %T') round=$r loss=$L T1"
    WIN_SEED_BASE=$(( r * 1000 + L )) bash scripts/exp.sh 1 clean --sizes small --trials 5 --timeout-scale 20 \
      --loss-window "$L" --window-secs 10 --delay 15 --out raw || echo "##### BATCH FAILED"
  done
done
echo "##### window finished $(date '+%F %T')"
