#!/usr/bin/env bash
# pilot_timing.sh: timing pilot for the full matrix (50 MiB, loss5/10/20, T1-T4, TRIALS=3, TIMEOUT_SCALE=5).
# Usage: sudo bash scripts/pilot_timing.sh     Output goes to results/smoke
set -u
cd "$(dirname "$0")/.."
TRIALS=${TRIALS:-3}; SCALE=${SCALE:-5}
for C in ${CONDS:-loss5 loss10 loss20}; do
  for T in 1 2 3 4; do
    echo "##### T$T  $C  $(date +%H:%M:%S)"
    bash scripts/exp.sh "$T" "$C" --sizes small --trials "$TRIALS" --timeout-scale "$SCALE" --out smoke \
      || echo "run failed: T$T $C"
  done
done
echo "##### timing pilot finished $(date +%H:%M:%S)"
