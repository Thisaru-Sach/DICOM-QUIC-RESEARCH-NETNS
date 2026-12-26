#!/usr/bin/env bash
# window_collect.sh: 10 s loss window on a clean link, 40% and 60%. Not resumable.
set -u
cd "$(dirname "$0")/.."
cfg=("1 6 4" "2 6 4" "3 6 4" "4 4 4" "4 6 4")
for r in $(seq 1 6); do
  for L in 40 60; do
    for j in $(seq 0 4); do
      read -r T n k <<< "${cfg[$(( (r - 1 + j) % 5 ))]}"
      echo "##### $(date '+%F %T') round=$r loss=$L T$T RS($n,$k)"
      WIN_SEED_BASE=$(( r * 1000 + L )) bash scripts/exp.sh "$T" clean --sizes small --trials 5 --timeout-scale 20 \
        --loss-window "$L" --window-secs 10 --rs-configs "$n $k" --out raw || echo "##### BATCH FAILED"
    done
  done
done
echo "##### window finished $(date '+%F %T')"
