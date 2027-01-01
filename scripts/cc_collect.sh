#!/usr/bin/env bash
# cc_collect.sh: T1, T2 reno, T2 cubic; uni5 and uni10; 50 MiB; 6 rounds of 5 (n=30). Resumable.
# Run with sudo. Stop cleanly after the current batch: touch /tmp/stop_cc
set -u
cd "$(dirname "$0")/.."
mkdir -p results/cc
DONE=results/cc/cc_done.csv
[ -f "$DONE" ] || echo "key,round,cond,variant,seed_s,trial_log" > "$DONE"
trap 'echo "##### interrupted"; exit 130' INT TERM
rm -f /tmp/stop_cc
var=("1 reno t1" "2 reno t2reno" "2 cubic t2cubic")
re='trials: [0-9]+/5 \(log: ([^)]+)\)'
TMP=$(mktemp)
for r in $(seq 1 6); do
  c=0
  for cond in uni5 uni10; do
    c=$((c + 1))
    for j in 0 1 2; do
      read -r T cc name <<< "${var[$(( (r - 1 + j) % 3 ))]}"
      key="r$r-$cond-$name"
      grep -q "^$key," "$DONE" && continue
      [ -e /tmp/stop_cc ] && { echo "##### stopped on request"; exit 0; }
      seed=$((30000 + r * 100 + c))
      echo "##### $(date '+%F %T') $key"
      QUIC_CC=$cc SEED_S=$seed SEED_R=$((seed + 1000)) PROXY_CUT_THROUGH=0 bash scripts/exp.sh "$T" "$cond" \
        --sizes small --trials 5 --timeout-scale 20 --out cc 2>&1 | tee "$TMP"
      line=$(grep -a "sender-confirmed trials:" "$TMP" | tail -n 1)
      if [[ $line =~ $re ]]; then
        echo "$key,$r,$cond,$name,$seed,${BASH_REMATCH[1]}" >> "$DONE"
      else
        echo "##### BATCH FAILED $key"
      fi
    done
  done
done
rm -f "$TMP"
echo "##### cc finished $(date '+%F %T')"
