#!/usr/bin/env bash
# exp.sh — run one tier under one named network condition in the namespace testbed.
# Usage: sudo bash scripts/exp.sh <tier 1-4> <condition> [options]
#   --trials N        trials per size class (default 30)
#   --sizes "a b"     size classes to run (default "small medium large")
#   --delay S         seconds between trials (default 2)
#   --out smoke|raw   results folder under results/ (default smoke; raw = real data)
#   --timeout-scale N multiply the per-size ack timeouts (60/180/600 s) by N (default 1)
#   --plan            print what would run and change nothing
# Conditions come from scripts/netem.sh (list them: sudo bash scripts/netem.sh list)
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
PY="$ROOT/.venv/bin/python"
CPU_S=${CPU_S:-2}; CPU_R=${CPU_R:-4}; CPU_P=${CPU_P:-6}
export CPU_S CPU_R
NS_S=sender; NS_R=receiver; IF_S=veth-s; IF_R=veth-r

die() { echo "ERROR: $*" >&2; exit 1; }

TIER=${1:-}; COND=${2:-}
if ! [[ "$TIER" =~ ^[1-4]$ ]] || [ -z "$COND" ]; then sed -n '2,10p' "$0"; exit 1; fi
shift 2
TRIALS=30; SIZES="small medium large"; DELAY=2; OUT=smoke; PLAN=0; SCALE=1; RSCFG="6 4,9 6"; BO_ON=0; BO_SECS=0; WIN_LOSS=0; WIN_SECS=10
while [ $# -gt 0 ]; do
  case "$1" in
    --plan) PLAN=1; shift; continue;;
    --trials|--sizes|--delay|--out|--timeout-scale|--rs-configs|--blackout|--loss-window|--window-secs) [ $# -ge 2 ] || die "missing value for $1";;
  esac
  case "$1" in
    --trials) TRIALS=$2;;
    --sizes)  SIZES=$2;;
    --delay)  DELAY=$2;;
    --out)    OUT=$2;;
    --timeout-scale) SCALE=$2;;
    --rs-configs) RSCFG=$2;;
    --blackout) BO_SECS=$2; BO_ON=1;;
    --loss-window) WIN_LOSS=$2; BO_ON=1;;
    --window-secs) WIN_SECS=$2;;
    *) die "Unknown option: $1";;
  esac
  shift 2
done
[[ "$TRIALS" =~ ^[0-9]+$ ]] && [ "$TRIALS" -ge 1 ] || die "--trials must be a positive integer"
[[ "$DELAY" =~ ^[0-9]+([.][0-9]+)?$ ]] || die "--delay must be a number of seconds"
[ "$OUT" = smoke ] || [ "$OUT" = raw ] || [ "$OUT" = cc ] || die "--out must be smoke, raw or cc"
[[ "$SCALE" =~ ^[1-9][0-9]*$ ]] || die "--timeout-scale must be a positive integer"
for s in $SIZES; do case "$s" in small|medium|large) ;; *) die "bad size class: $s";; esac; done
[ -n "$SIZES" ] || die "--sizes is empty"
[[ "$RSCFG" =~ ^[0-9]+\ [0-9]+(,[0-9]+\ [0-9]+)*$ ]] || die "--rs-configs must look like '6 4,9 6' (n k pairs, comma-separated)"
IFS=, read -ra _RSL <<< "$RSCFG"
for _c in "${_RSL[@]}"; do read -r _n _k <<< "$_c"; { [ "$_k" -ge 1 ] && [ "$_k" -le "$_n" ] && [ "$_n" -le 256 ]; } || die "bad RS config '$_c' (need 1 <= k <= n <= 256)"; done

if [ "$BO_ON" = 1 ]; then
  if [ "$WIN_LOSS" != 0 ]; then
    [ "$BO_SECS" = 0 ] || die "use either --blackout or --loss-window, not both"
    [[ "$WIN_LOSS" =~ ^[0-9]+([.][0-9]+)?$ ]] && awk -v x="$WIN_LOSS" 'BEGIN{exit !(x>0 && x<100)}' || die "--loss-window must be a loss percentage between 0 and 100"
    BO_SECS=$WIN_SECS
  fi
  [[ "$BO_SECS" =~ ^[0-9]+([.][0-9]+)?$ ]] && awk -v x="$BO_SECS" 'BEGIN{exit !(x>0)}' || die "--blackout (or --window-secs) must be a positive number of seconds"
  [ "$(wc -w <<< "$SIZES")" = 1 ] || die "--blackout needs exactly one size class in --sizes"
  if [ "$TIER" = 4 ] && [ "${#_RSL[@]}" != 1 ]; then die "--blackout with T4 needs exactly one RS config in --rs-configs"; fi
fi
[ "$(id -u)" -eq 0 ] || die "Run with sudo"
RUN_USER=${SUDO_USER:-}
{ [ -n "$RUN_USER" ] && [ "$RUN_USER" != root ]; } || die "Run through sudo from your normal user, so files stay yours"
as_user() { sudo -u "$RUN_USER" "$@"; }

# --- condition -> loss label (read from the same preset netem.sh applies) ---
LIST=$(bash "$ROOT/scripts/netem.sh" list 2>&1) || die "netem.sh failed: $LIST"
LINE=$(awk -v c="$COND" '$1==c {print}' <<< "$LIST")
[ -n "$LINE" ] || die "Unknown condition '$COND'. List them: sudo bash scripts/netem.sh list"
PARAMS=$(sed -E 's/^[^ ]+ +//' <<< "$LINE")
LOSS_RAW=$(grep -oE 'loss=[0-9.]+' <<< "$PARAMS" | head -n1 | cut -d= -f2 || true)
LOSS_LABEL=${LOSS_RAW%%.*}; LOSS_LABEL=${LOSS_LABEL:-0}

if [ "$TIER" = 1 ]; then RECV=tcp_receiver.py;  PORT=9000; SSF=-ltn; CSVN=tcp_results.csv
else                     RECV=quic_receiver.py; PORT=4433; SSF=-lun; CSVN=quic_results.csv; fi
NSZ=$(wc -w <<< "$SIZES"); MULT=1; RS_FIELD=NA
if [ "$TIER" = 4 ]; then MULT=$(tr ',' '\n' <<< "$RSCFG" | wc -l); RS_FIELD=${RSCFG//,/;}; fi
EXPECTED=$((TRIALS * NSZ * MULT))
WIN_FIELD=NA; if [ "$WIN_LOSS" != 0 ]; then WIN_FIELD=$WIN_LOSS; fi
BO_S_FIELD=NA; BO_BYTES=NA; BO_LOG=NA; BO_FIRED=NA; BO_CAP=NA; PS_FILE=NA; MP_FILE=NA; TL_FILE=NA; TL_OK=NA
if [ "$BO_ON" = 1 ]; then
  BO_S_FIELD=$BO_SECS
  read -r _bs <<< "$SIZES"; _bf="data/dicom/$_bs/ct_$_bs.dcm"; [ -f "$_bf" ] || die "missing test file $_bf"
  BO_BYTES=$(stat -c %s "$_bf")
  if [ "$TIER" = 4 ]; then read -r _bn _bk <<< "${_RSL[0]}"; BO_BYTES=$((BO_BYTES * _bn / _bk)); fi
fi
CSVF="$ROOT/results/$OUT/$CSVN"

NEED=0
for s in $SIZES; do
  f="data/dicom/$s/ct_$s.dcm"; [ -f "$f" ] || die "missing test file $f"
  [ "$TIER" = 1 ] && NEED=$((NEED + TRIALS * $(stat -c %s "$f")))   # TCP receiver keeps every received file until the run ends
done
AVAIL=$(df --output=avail -B1 "$ROOT" | tail -n1 | tr -d ' ')
[ $((NEED + 5 * 1024 * 1024 * 1024)) -le "$AVAIL" ] || die "not enough free disk: need about $((NEED / 1048576)) MiB plus 5 GiB headroom"

echo "Plan: T$TIER  condition=$COND  netem=[$PARAMS]  loss_label=$LOSS_LABEL"
echo "      trials=$TRIALS  sizes=[$SIZES]  delay=${DELAY}s  expected_rows=$EXPECTED  timeout_scale=$SCALE  rs_configs=[$RS_FIELD]"
if [ "$BO_ON" = 1 ]; then
  if [ "$WIN_LOSS" != 0 ]; then
    echo "      loss window: ${WIN_LOSS}% (burst 3, both directions) for ${BO_SECS}s once per trial at 30% of ${BO_BYTES} bytes (veth-s TX), background=$COND"
  else
    echo "      blackout: ${BO_SECS}s once per trial at 30% of ${BO_BYTES} bytes (veth-s TX)"
  fi
  if [ "$SCALE" = 1 ]; then echo "      note: --timeout-scale is 1, so the ${BO_SECS}s blackout eats into the base ack timeout of every trial"; fi
fi
echo "      results -> results/$OUT/$CSVN   CPUs sender/receiver/proxy = $CPU_S/$CPU_R/$CPU_P"
echo "      disk: need ~$((NEED / 1048576)) MiB during the run, $((AVAIL / 1048576)) MiB free"
[ "$PLAN" = 1 ] && exit 0

# --- pre-flight ---
[ -e "/run/netns/$NS_S" ] && [ -e "/run/netns/$NS_R" ] || die "Namespaces missing. Run: sudo bash scripts/netns.sh up"
STALE=$( { ip netns pids "$NS_S"; ip netns pids "$NS_R"; } 2>/dev/null | tr '\n' ' ')
[ -z "${STALE// /}" ] || die "processes still running in the namespaces (pids: $STALE). Stop them first (Ctrl+C the old receiver)"
for f in certs/ca.crt certs/receiver.crt certs/receiver.key certs/proxy.crt certs/proxy.key certs/sender.crt certs/sender.key; do
  [ -f "$f" ] || die "missing $f (run scripts/gen_certs.sh)"
done
[ -x "$PY" ] || die "venv python not found at $PY"
if [ "$BO_ON" = 1 ]; then
  [ -f scripts/blackout.sh ] && [ -f scripts/blackout_watch.py ] || die "blackout scripts missing in scripts/"
  for ns in "$NS_S" "$NS_R"; do
    if ip netns exec "$ns" nft list table netdev blackout > /dev/null 2>&1; then die "stale blackout rules in $ns (run: sudo bash scripts/blackout.sh stop)"; fi
  done
fi
AQ=$(as_user "$PY" -c 'import aioquic,os;print(os.path.dirname(aioquic.__file__))') || die "cannot import aioquic"
if grep -qE 'ACK_FRAME_CAPACITY *= *1024' "$AQ/quic/connection.py" && grep -q 'max_ranges' "$AQ/quic/packet.py"; then
  AQ_PATCH=ok
else
  die "aioquic patch is NOT applied in the venv (see step 1e)"
fi

# --- run state and cleanup ---
STARTED=0; CLEANED=0; RC=1; ROWS_BEFORE=-1
START_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ); TS=$(date +%Y%m%d_%H%M%S)
q() { local s=${1//\"/\"\"}; printf '"%s"' "$s"; }

write_manifest() {
  local f="$ROOT/results/$OUT/run_manifest.csv" line="" v
  if [ ! -s "$f" ]; then
    echo 'start_utc,end_utc,tier,condition,loss_label,netem_params,trials,sizes,delay_s,expected_rows,rows_added,rows_bad,exit_code,git_commit,git_dirty_files,cpu_sender,cpu_receiver,cpu_proxy,kernel,python,aioquic_patch,netem_sender,netem_receiver,tc_stats_sender,tc_stats_receiver,timeout_scale,rs_configs,blackout_s,blackout_bytes,blackout_fired,blackout_log,capture_file,pidstat_file,mpstat_file,window_loss,trial_log,sender_ok' > "$f"
  fi
  local -a F=("$START_UTC" "$END_UTC" "T$TIER" "$COND" "$LOSS_LABEL" "$PARAMS" "$TRIALS" "$SIZES" "$DELAY" "$EXPECTED" "$ROWS_ADDED" "$ROWS_BAD" "$RC" "$GIT_COMMIT" "$GIT_DIRTY" "$CPU_S" "$CPU_R" "$CPU_P" "$(uname -r)" "$("$PY" --version 2>&1)" "$AQ_PATCH" "$NETEM_S" "$NETEM_R" "$TC_S" "$TC_R" "$SCALE" "$RS_FIELD" "$BO_S_FIELD" "$BO_BYTES" "$BO_FIRED" "$BO_LOG" "$BO_CAP" "$PS_FILE" "$MP_FILE" "$WIN_FIELD" "$TL_FILE" "$TL_OK")
  for v in "${F[@]}"; do line+="$(q "$v"),"; done
  echo "${line%,}" >> "$f"
}

cleanup() {
  [ "$CLEANED" = 1 ] && return
  CLEANED=1
  [ "$STARTED" = 1 ] || return
  set +e
  if [ -n "${WATCH_PID:-}" ]; then kill "$WATCH_PID" 2>/dev/null; wait "$WATCH_PID" 2>/dev/null; fi
  if [ -n "${CAP_PID:-}" ]; then sleep 1; kill "$CAP_PID" 2>/dev/null; wait "$CAP_PID" 2>/dev/null; fi
  for _m in "${PS_PID:-}" "${MP_PID:-}"; do [ -n "$_m" ] && { kill "$_m" 2>/dev/null; wait "$_m" 2>/dev/null; }; done
  if [ "$BO_ON" = 1 ]; then
    bash "$ROOT/scripts/blackout.sh" stop > /dev/null 2>&1
    if [ -f "$BO_LOG" ]; then BO_FIRED=$(( $(wc -l < "$BO_LOG") - 1 )); else BO_FIRED=0; fi
    echo "[exp] blackout fired $BO_FIRED/$TRIALS times (log: $BO_LOG)"
  fi
  END_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  if [ "$TL_FILE" != NA ] && [ -f "$TL_FILE" ]; then
    TL_OK=$(awk -F, 'NR>1{n++; if($8==1)k++} END{printf "%d/%d", k+0, n+0}' "$TL_FILE")
    echo "[exp] sender-confirmed trials: $TL_OK (log: $TL_FILE)"
  fi
  NETEM_S=$(ip netns exec "$NS_S" tc qdisc show dev "$IF_S" 2>/dev/null | head -n1)
  NETEM_R=$(ip netns exec "$NS_R" tc qdisc show dev "$IF_R" 2>/dev/null | head -n1)
  TC_S=$(ip netns exec "$NS_S" tc -s qdisc show dev "$IF_S" 2>/dev/null | tr '\n' ' ' | tr -s ' ')
  TC_R=$(ip netns exec "$NS_R" tc -s qdisc show dev "$IF_R" 2>/dev/null | tr '\n' ' ' | tr -s ' ')
  for ns in "$NS_S" "$NS_R"; do ip netns pids "$ns" 2>/dev/null | xargs -r kill 2>/dev/null; done
  sleep 1
  for ns in "$NS_S" "$NS_R"; do ip netns pids "$ns" 2>/dev/null | xargs -r kill -9 2>/dev/null; done
  [ -n "${RECV_JOB:-}" ] && wait "$RECV_JOB" 2>/dev/null
  bash "$ROOT/scripts/netem.sh" clear > /dev/null 2>&1
  ROWS_ADDED=0; ROWS_BAD=0
  if [ "$ROWS_BEFORE" -ge 0 ] && [ -f "$CSVF" ]; then
    ROWS_ADDED=$(( $(wc -l < "$CSVF") - ROWS_BEFORE ))
    [ "$ROWS_ADDED" -gt 0 ] && ROWS_BAD=$(tail -n "$ROWS_ADDED" "$CSVF" | awk -F, '$12!=1 || $13!=1' | wc -l)
  fi
  find data/scratch -mindepth 1 -type d -empty -delete 2>/dev/null
  find data/recv -mindepth 1 -delete 2>/dev/null
  GIT_COMMIT=$(as_user git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)
  GIT_DIRTY=$(as_user git -C "$ROOT" status --porcelain --untracked-files=no 2>/dev/null | wc -l)
  write_manifest
  chown -R "$RUN_USER": "$ROOT/logs" "$ROOT/results" "$ROOT/data/recv" "$ROOT/data/scratch" 2>/dev/null
  echo "[exp] done: exit_code=$RC  rows_added=$ROWS_ADDED/$EXPECTED  rows_bad=$ROWS_BAD  (manifest: results/$OUT/run_manifest.csv)"
}
trap cleanup EXIT
trap 'RC=130; exit 130' INT TERM

# --- go ---
STARTED=1
as_user mkdir -p data/recv data/scratch "results/$OUT" logs
bash "$ROOT/scripts/netem.sh" apply "$COND" || die "could not apply condition '$COND'"

bash "$ROOT/scripts/nsrun.sh" receiver -- env QLOG_DIR="${QLOG_DIR:-}" "$PY" "$ROOT/receiver/$RECV" --port "$PORT" \
  --cert certs/receiver.crt --key certs/receiver.key --ca certs/ca.crt \
  --out-dir data/recv --csv "results/$OUT/$CSVN" --log-dir logs \
  > "logs/exp_${TS}_receiver.out" 2>&1 &
RECV_JOB=$!

ok=0
for i in $(seq 1 30); do
  if ip netns exec "$NS_R" ss "$SSF" 2>/dev/null | grep -q ":$PORT "; then ok=1; break; fi
  sleep 0.5
done
[ "$ok" = 1 ] || { tail -n 15 "logs/exp_${TS}_receiver.out"; die "receiver did not start listening on port $PORT"; }

PINNED=0
for p in $(ip netns pids "$NS_R"); do
  [ "$(cat "/proc/$p/comm" 2>/dev/null)" = python ] || continue
  aff=$(taskset -pc "$p" | sed 's/.*: //')
  echo "[exp] receiver python pid=$p affinity=$aff"
  [ "$aff" = "$CPU_R" ] && PINNED=1
done
[ "$PINNED" = 1 ] || die "receiver is not pinned to CPU $CPU_R"

ROWS_BEFORE=$(wc -l < "$CSVF" 2>/dev/null || echo 0)
TL_FILE="results/$OUT/sender_trials_${TS}_t${TIER}_${COND}.csv"
if [ "$BO_ON" = 1 ]; then DRAIN_S=$(awk -v s="$BO_SECS" 'BEGIN{printf "%d", s+10}'); else DRAIN_S=15; fi
if [ "$BO_ON" = 1 ]; then
  BO_LOG="results/$OUT/blackout_${TS}_t${TIER}_${COND}.csv"
  WIN_ARGS=(); if [ "$WIN_LOSS" != 0 ]; then WIN_ARGS=(--window-loss "$WIN_LOSS" --window-restore "$COND"); fi
  taskset -c 0 python3 "$ROOT/scripts/blackout_watch.py" --bytes "$BO_BYTES" --secs "$BO_SECS" --log "$BO_LOG" --trial-log "$TL_FILE" ${WIN_ARGS[@]+"${WIN_ARGS[@]}"} > "logs/exp_${TS}_blackout_watch.out" 2>&1 &
  WATCH_PID=$!
  sleep 1
  kill -0 "$WATCH_PID" 2>/dev/null || { cat "logs/exp_${TS}_blackout_watch.out"; die "blackout watcher failed to start"; }
  echo "[exp] blackout watcher pid=$WATCH_PID  ${BO_SECS}s at 30% of ${BO_BYTES} bytes"
  BO_CAP="results/$OUT/blackout_${TS}_t${TIER}_${COND}.pcap"
  taskset -c 0 ip netns exec "$NS_R" tcpdump -i "$IF_R" -n -s 128 -U -Z root -w "$ROOT/$BO_CAP" > "logs/exp_${TS}_tcpdump.out" 2>&1 &
  CAP_PID=$!
  sleep 1
  kill -0 "$CAP_PID" 2>/dev/null || { cat "logs/exp_${TS}_tcpdump.out"; die "tcpdump failed to start"; }
  echo "[exp] capture pid=$CAP_PID -> $BO_CAP"
fi
PS_FILE="results/$OUT/pidstat_${TS}_t${TIER}_${COND}.txt"
MP_FILE="results/$OUT/mpstat_${TS}_t${TIER}_${COND}.txt"
taskset -c 0 stdbuf -oL pidstat -u -h -H -C python 1 > "$ROOT/$PS_FILE" 2> "logs/exp_${TS}_pidstat.err" &
PS_PID=$!
S_TIME_FORMAT=ISO taskset -c 0 stdbuf -oL mpstat -P 2,4,6 1 > "$ROOT/$MP_FILE" 2> "logs/exp_${TS}_mpstat.err" &
MP_PID=$!
sleep 1
{ kill -0 "$PS_PID" 2>/dev/null && kill -0 "$MP_PID" 2>/dev/null; } || { cat "logs/exp_${TS}_pidstat.err" "logs/exp_${TS}_mpstat.err" 2>/dev/null; die "pidstat/mpstat failed to start"; }
echo "[exp] monitors: pidstat pid=$PS_PID, mpstat pid=$MP_PID"
echo "[exp] T$TIER  condition=$COND  loss_label=$LOSS_LABEL  trials=$TRIALS  sizes=[$SIZES]"
bash "$ROOT/scripts/nsrun.sh" sender -- env QLOG_DIR="${QLOG_DIR:-}" LOSS="$LOSS_LABEL" TRIALS="$TRIALS" DELAY="$DELAY" TIMEOUT_SCALE="$SCALE" \
  SIZES="$SIZES" PROXY_CPU="$CPU_P" PROXY_CUT_THROUGH="${PROXY_CUT_THROUGH:-0}" QUIC_CC="${QUIC_CC:-reno}" SENDER_CA=certs/ca.crt RS_CONFIGS="$RSCFG" TRIAL_LOG="$TL_FILE" KEEP_GOING=1 DRAIN_S="$DRAIN_S" \
  bash "$ROOT/scripts/run_t${TIER}.sh" 2>&1 | tee "logs/exp_${TS}_t${TIER}_${COND}.log"
RC=${PIPESTATUS[0]}
exit "$RC"
