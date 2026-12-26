#!/usr/bin/env bash
# blackout_collect.sh: 10 s blackout, 6 rounds x 5 trials per config, order rotated. Not resumable.
set -u
cd "$(dirname "$0")/.."
cfg=("1 6 4" "2 6 4" "3 6 4" "4 4 4" "4 6 4")   # tier n k (n k only matter for T4)
for r in $(seq 1 6); do
  for j in $(seq 0 4); do
    read -r T n k <<< "${cfg[$(( (r - 1 + j) % 5 ))]}"
    echo "##### $(date '+%F %T') round=$r T$T RS($n,$k)"
    bash scripts/exp.sh "$T" clean --sizes small --trials 5 --timeout-scale 20 --blackout 10 --rs-configs "$n $k" --out raw \
      || echo "##### BATCH FAILED"
  done
done
echo "##### blackout finished $(date '+%F %T')"
