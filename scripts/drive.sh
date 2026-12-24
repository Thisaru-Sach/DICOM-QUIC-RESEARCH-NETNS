#!/usr/bin/env bash
# drive.sh: resumable collection. sudo bash scripts/drive.sh [--dry-run]
# Stop after the current batch: touch STOP_DRIVER
set -u
cd "$(dirname "$0")/.."
OUT=${OUT:-raw}; CONDS=${CONDS:-clean uni5 uni10 loss5}; SIZE=${SIZE:-small}
ROUNDS=${ROUNDS:-6}; BATCH=${BATCH:-5}; SCALE=${SCALE:-20}
RS=${RS:-4 4,5 4,6 4,8 4,9 6}
DONE=results/$OUT/driver_done.csv; MAN=results/$OUT/run_manifest.csv
DRY=0; [ "${1:-}" = --dry-run ] && DRY=1
if [ "$DRY" = 0 ]; then
  [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] || { echo "Run with sudo"; exit 1; }
  sudo -u "$SUDO_USER" mkdir -p "results/$OUT"
  [ -f "$DONE" ] || echo "cond,size,tier,round,trials,scale,seed_s,rs_configs,trial_log" > "$DONE"
fi
IFS=, read -ra RSL <<< "$RS"; fails=0
for R in $(seq 1 "$ROUNDS"); do
  for C in $CONDS; do
    seed=$(printf '%s' "$C|$SIZE|$R" | cksum | cut -d' ' -f1)
    for j in 0 1 2 3; do
      T=$(( (R - 1 + j) % 4 + 1 ))
      grep -q "^$C,$SIZE,$T,$R," "$DONE" 2>/dev/null && continue
      [ -f STOP_DRIVER ] && { echo "STOP_DRIVER found, stopping"; exit 0; }
      want=$BATCH; [ "$T" = 4 ] && want=$((BATCH * ${#RSL[@]}))
      echo "##### $(date '+%F %T') round=$R $C T$T seed=$seed trials=$want"
      [ "$DRY" = 1 ] && continue
      before=0; [ -f "$MAN" ] && before=$(( $(wc -l < "$MAN") - 1 ))
      SEED_S=$seed SEED_R=$((seed + 1)) bash scripts/exp.sh "$T" "$C" --sizes "$SIZE" \
        --trials "$BATCH" --timeout-scale "$SCALE" --rs-configs "$RS" --out "$OUT"
      [ $? = 130 ] && exit 130
      log=$(python3 - "$MAN" "$before" "$want" <<'PY'
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1])))
if len(rows) > int(sys.argv[2]):
    m = rows[-1]
    if m["exit_code"] == "0" and m["sender_ok"].split("/")[-1] == sys.argv[3]:
        print(m["trial_log"])
PY
)
      if [ -n "$log" ]; then
        echo "$C,$SIZE,$T,$R,$BATCH,$SCALE,$seed,\"$RS\",$log" >> "$DONE"
        chown "$SUDO_USER": "$DONE"; fails=0
      else
        fails=$((fails + 1)); echo "##### BATCH FAILED ($fails in a row)"
        [ "$fails" -ge 3 ] && { echo "Stopping after 3 failures"; exit 1; }
      fi
    done
  done
done
echo "##### driver finished $(date '+%F %T')"
