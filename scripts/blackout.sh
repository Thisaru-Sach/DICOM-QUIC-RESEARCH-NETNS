#!/usr/bin/env bash
# blackout.sh — full path blackout on the veth pair (both directions) via nft in each namespace.
# Usage: sudo bash scripts/blackout.sh start | stop | status
#        sudo bash scripts/blackout.sh run SECONDS
# Drops packets ARRIVING on veth-s / veth-r (ingress), so senders see silent path loss, not a local send error. Loopback and eth0 untouched.
set -euo pipefail
die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "Run with sudo"

NS_S=sender;   IF_S=veth-s
NS_R=receiver; IF_R=veth-r
for ns in "$NS_S" "$NS_R"; do [ -e "/run/netns/$ns" ] || die "Namespace $ns missing"; done

now() { date -u +%Y-%m-%dT%H:%M:%S.%NZ; }

start_side() {  # ns ifc
  ip netns exec "$1" nft delete table netdev blackout 2>/dev/null || true
  ip netns exec "$1" nft -f - <<NFT
table netdev blackout {
  chain in {
    type filter hook ingress device "$2" priority -500; policy accept;
    counter drop
  }
}
NFT
}
stop_side()  { ip netns exec "$1" nft delete table netdev blackout 2>/dev/null || true; }
stats_side() { echo "  $1: $(ip netns exec "$1" nft list table netdev blackout 2>/dev/null | grep -o 'counter packets [0-9]* bytes [0-9]*' || echo '(no blackout table)')"; }
start_both() { start_side "$NS_S" "$IF_S"; start_side "$NS_R" "$IF_R"; }
stop_both()  { stop_side "$NS_S"; stop_side "$NS_R"; }

case "${1:-}" in
  start)  start_both; echo "BLACKOUT_START $(now)";;
  stop)   stats_side "$NS_S"; stats_side "$NS_R"; stop_both; echo "BLACKOUT_STOP $(now)";;
  status) stats_side "$NS_S"; stats_side "$NS_R";;
  run)
    secs=${2:-}; [[ "$secs" =~ ^[0-9]+([.][0-9]+)?$ ]] || die "usage: run SECONDS"
    trap stop_both EXIT
    start_both; echo "BLACKOUT_START $(now)"
    sleep "$secs"
    echo "BLACKOUT_END   $(now)"
    stats_side "$NS_S"; stats_side "$NS_R"
    stop_both; trap - EXIT ;;
  *) sed -n '2,5p' "$0"; exit 1;;
esac
