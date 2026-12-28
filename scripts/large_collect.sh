#!/usr/bin/env bash
# large_collect.sh: 250 MiB plus 50 MiB control, uni5 and uni10, 5 configs, 6 rounds of 5 (n=30). Resumable.
# Stop cleanly after the current batch: touch /tmp/stop_large
set -u
cd "$(dirname "$0")/.."
DONE=results/raw/large_done.csv
[ -f "$DONE" ] || echo "key,round,size,cond,tier,rs_n,rs_k,seed_s,trial_log" > "$DONE"
trap 'echo "##### interrupted"; exit 130' INT TERM
rm -f /tmp/stop_large
cfg=("1 6 4" "2 6 4" "3 6 4" "4 4 4" "4 6 4")
re='trials: [0-9]+/5 \(log: ([^)]+)\)'
TMP=$(mktemp)
for r in $(seq 1 6); do
  z=0
  for size in small medium; do
    z=$((z + 1)); c=0
    for cond in uni5 uni10; do
      c=$((c + 1))
      for j in $(seq 0 4); do
        read -r T n k <<< "${cfg[$(( (r - 1 + j) % 5 ))]}"
        key="r$r-$size-$cond-T$T-$n-$k"
        grep -q "^$key," "$DONE" && continue
        [ -e /tmp/stop_large ] && { echo "##### stopped on request"; exit 0; }
        seed=$((20000 + r * 100 + z * 10 + c))
        echo "##### $(date '+%F %T') $key"
        SEED_S=$seed SEED_R=$((seed + 1000)) PROXY_CUT_THROUGH=0 bash scripts/exp.sh "$T" "$cond" \
          --sizes "$size" --trials 5 --timeout-scale 20 --rs-configs "$n $k" --out raw 2>&1 | tee "$TMP"
        line=$(grep -a "sender-confirmed trials:" "$TMP" | tail -n 1)
        if [[ $line =~ $re ]]; then
          echo "$key,$r,$size,$cond,$T,$n,$k,$seed,${BASH_REMATCH[1]}" >> "$DONE"
        else
          echo "##### BATCH FAILED $key"
        fi
      done
    done
  done
done
rm -f "$TMP"
echo "##### large finished $(date '+%F %T')"
