#!/usr/bin/env bash
# netem.sh — apply / clear named network conditions on the veth pair
# Usage:
#   sudo bash scripts/netem.sh list
#   sudo bash scripts/netem.sh apply <name> [key=value ...]   (extras override the preset)
#   sudo bash scripts/netem.sh custom key=value ...
#   sudo bash scripts/netem.sh show | clear
# Keys: rtt(ms) jitter(ms, per direction) loss(% long-run) burst(avg pkts)
#       rate(tc rate, e.g. 10mbit) dir(both|s2r|r2s) limit(pkts) model(gemodel|random)
set -euo pipefail

NS_S=sender;   IF_S=veth-s; SEED_S=${SEED_S:-1001}
NS_R=receiver; IF_R=veth-r; SEED_R=${SEED_R:-2002}

declare -A PRESETS=(
  [clean]=""
  [loss5]="loss=5 burst=2"
  [loss10]="loss=10 burst=3"
  [loss20]="loss=20 burst=5"
  [uni5]="loss=5 model=random"
  [uni10]="loss=10 model=random"
  [uni20]="loss=20 model=random"
  [wan50]="rtt=50 jitter=5"
  [wan50-loss5]="rtt=50 jitter=5 loss=5 burst=2"
  [lowbw]="rtt=50 rate=10mbit"
  [lossy-wan]="rtt=100 jitter=10 loss=10 burst=3 rate=20mbit"
)

usage() { sed -n '2,10p' "$0"; exit 1; }
die()   { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "Run with sudo"
for ns in "$NS_S" "$NS_R"; do
  [ -e "/run/netns/$ns" ] || die "Namespace $ns missing. Run: sudo bash scripts/netns.sh up"
done

num() { [[ "$1" =~ ^[0-9]+([.][0-9]+)?$ ]] || die "Not a number: $1"; }
gt0() { awk -v x="$1" 'BEGIN{exit !(x>0)}'; }

parse() {
  RTT=0; JITTER=0; LOSS=0; BURST=3; RATE=""; DIR=both; LIMIT=""; MODEL=gemodel
  local kv
  for kv in "$@"; do
    case "$kv" in
      rtt=*)    RTT=${kv#*=};;
      jitter=*) JITTER=${kv#*=};;
      loss=*)   LOSS=${kv#*=};;
      burst=*)  BURST=${kv#*=};;
      rate=*)   RATE=${kv#*=};;
      dir=*)    DIR=${kv#*=};;
      limit=*)  LIMIT=${kv#*=};;
      model=*)  MODEL=${kv#*=};;
      *) die "Unknown parameter: $kv";;
    esac
  done
  num "$RTT"; num "$JITTER"; num "$LOSS"; num "$BURST"
  [ "$MODEL" = gemodel ] || [ "$MODEL" = random ] || die "model must be gemodel or random"
  awk -v l="$LOSS" 'BEGIN{exit !(l<100)}' || die "loss must be < 100"
  awk -v b="$BURST" 'BEGIN{exit !(b>=1)}' || die "burst must be >= 1"
  if gt0 "$JITTER" && ! gt0 "$RTT"; then die "jitter needs rtt > 0"; fi
  if [ -z "$LIMIT" ]; then
    if [ -n "$RATE" ]; then LIMIT=1000; else LIMIT=100000; fi
  fi
}

build_args() {
  ARGS=(limit "$LIMIT")
  if gt0 "$RTT"; then
    ARGS+=(delay "$(awk -v r="$RTT" 'BEGIN{printf "%.3fms", r/2}')")
    if gt0 "$JITTER"; then
      ARGS+=("$(awk -v j="$JITTER" 'BEGIN{printf "%.3fms", j}')")
    fi
  fi
  if gt0 "$LOSS"; then
    local P R
    read -r P R < <(awk -v l="$LOSS" -v b="$BURST" \
      'BEGIN{L=l/100; r=1/b; p=L*r/(1-L); printf "%.4f %.4f\n", p*100, r*100}')
    if [ "$MODEL" = random ]; then ARGS+=(loss random "${LOSS}%"); else ARGS+=(loss gemodel "${P}%" "${R}%" 100% 0%); fi
  fi
  if [ -n "$RATE" ]; then ARGS+=(rate "$RATE"); fi
}

set_side() {  # ns ifc seed impaired(0|1)
  if [ "$4" = 1 ]; then
    ip netns exec "$1" tc qdisc replace dev "$2" root netem "${ARGS[@]}" seed "$3"
  else
    ip netns exec "$1" tc qdisc del dev "$2" root 2>/dev/null || true
  fi
}

clear_all() {
  set_side "$NS_S" "$IF_S" 0 0
  set_side "$NS_R" "$IF_R" 0 0
  echo "All netem rules cleared"
}

show() {
  echo "== $NS_S / $IF_S =="; ip netns exec "$NS_S" tc qdisc show dev "$IF_S"
  echo "== $NS_R / $IF_R =="; ip netns exec "$NS_R" tc qdisc show dev "$IF_R"
}

apply_params() {
  parse "$@"; build_args
  local s r
  case "$DIR" in
    both) s=1; r=1;; s2r) s=1; r=0;; r2s) s=0; r=1;;
    *) die "dir must be both|s2r|r2s";;
  esac
  set_side "$NS_S" "$IF_S" "$SEED_S" "$s"
  set_side "$NS_R" "$IF_R" "$SEED_R" "$r"
  echo "Applied (dir=$DIR): $*"
  show
}

case "${1:-}" in
  list)
    for k in $(printf '%s\n' "${!PRESETS[@]}" | sort); do
      printf '%-14s %s\n' "$k" "${PRESETS[$k]:-(no impairment)}"
    done ;;
  apply)
    name=${2:-}; [ -n "$name" ] || usage
    [[ -v PRESETS[$name] ]] || die "Unknown condition '$name'. Try: list"
    shift 2
    if [ -z "${PRESETS[$name]}" ] && [ $# -eq 0 ]; then clear_all
    else apply_params ${PRESETS[$name]} "$@"; fi ;;
  custom) shift; [ $# -gt 0 ] || usage; apply_params "$@" ;;
  show)   show ;;
  clear)  clear_all ;;
  *) usage ;;
esac
