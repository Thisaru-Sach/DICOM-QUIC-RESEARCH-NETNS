#!/usr/bin/env bash
# cutthrough.sh: T2 vs T3 store-and-forward vs T3 cut-through. 50 MiB, clean and uni5, 30 each.
# The mode is recorded only in this script's output (cut=0/1) and the proxy logs.
set -u
cd "$(dirname "$0")/.."
v=("2 0" "3 0" "3 1")
for r in $(seq 1 6); do
  c=0
  for cond in clean uni5; do
    c=$((c + 1))
    for j in 0 1 2; do
      read -r T CT <<< "${v[$(( (r - 1 + j) % 3 ))]}"
      echo "##### $(date '+%F %T') round=$r cond=$cond T$T cut=$CT"
      SEED_S=$((1001 + r * 1000 + c)) SEED_R=$((2002 + r * 1000 + c)) PROXY_CUT_THROUGH=$CT \
        bash scripts/exp.sh "$T" "$cond" --sizes small --trials 5 --timeout-scale 20 --out raw || echo "##### BATCH FAILED"
    done
  done
done
echo "##### cutthrough finished $(date '+%F %T')"
