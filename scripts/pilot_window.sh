#!/usr/bin/env bash
# pilot_window.sh: short pilot to choose the loss-window length (T4, 60% loss, clean background).
# Usage: sudo bash scripts/pilot_window.sh     (TRIALS=3 by default; output goes to results/smoke)
set -u
cd "$(dirname "$0")/.."
TRIALS=${TRIALS:-3}
for W in ${WINDOWS:-20 30}; do
  for RS in "6 4" "4 4"; do
    echo "##### window=${W}s  loss=60%  RS(${RS})"
    bash scripts/exp.sh 4 clean --sizes small --trials "$TRIALS" --rs-configs "$RS" \
      --loss-window 60 --window-secs "$W" --out smoke || echo "run failed: W=$W RS=$RS"
  done
done
echo "##### pilot finished"
