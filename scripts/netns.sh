#!/usr/bin/env bash
# netns.sh — create / destroy / verify the two-namespace QUIC/DICOM testbed
# Usage: sudo bash scripts/netns.sh up|down|status|check
#   up      create namespaces sender (10.10.0.11/24) and receiver (10.10.0.12/24),
#           joined by a veth pair, with tso/gso/gro/udp-segmentation offloads disabled
#   down    remove both namespaces
#   status  show addresses in both namespaces
#   check   verify the whole testbed (exit 0 only if every check passes)
set -euo pipefail

NS_S=sender;   IF_S=veth-s; IP_S=10.10.0.11/24
NS_R=receiver; IF_R=veth-r; IP_R=10.10.0.12/24
OFFLOADS="tso off gso off gro off tx-udp-segmentation off"

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo"; exit 1; }

down() {
  local ns
  for ns in "$NS_S" "$NS_R"; do
    if [ -e "/run/netns/$ns" ] && [ -n "$(ip netns pids "$ns" 2>/dev/null)" ]; then
      echo "WARNING: processes are still running in namespace $ns"
    fi
  done
  ip netns del "$NS_S" 2>/dev/null || true
  ip netns del "$NS_R" 2>/dev/null || true
  echo "Testbed removed"
}

step() { "$@" || { echo "FAILED: $*  (rolling back)" >&2; down; exit 1; }; }

up() {
  if [ -e "/run/netns/$NS_S" ] || [ -e "/run/netns/$NS_R" ]; then
    echo "Namespaces already exist. Run: sudo bash $0 down"; exit 1
  fi
  step ip netns add "$NS_S"
  step ip netns add "$NS_R"
  # the veth pair is created directly inside the namespaces, never in the main one
  step ip -n "$NS_S" link add "$IF_S" type veth peer name "$IF_R" netns "$NS_R"
  step ip -n "$NS_S" addr add "$IP_S" dev "$IF_S"
  step ip -n "$NS_R" addr add "$IP_R" dev "$IF_R"
  step ip -n "$NS_S" link set lo up
  step ip -n "$NS_R" link set lo up
  step ip -n "$NS_S" link set "$IF_S" up
  step ip -n "$NS_R" link set "$IF_R" up
  # no TSO/GSO/GRO/UDP-GSO: netem must see MTU-sized packets, not 64 KB aggregates
  step ip netns exec "$NS_S" ethtool -K "$IF_S" $OFFLOADS
  step ip netns exec "$NS_R" ethtool -K "$IF_R" $OFFLOADS
  local i
  for i in $(seq 1 30); do
    if ip -n "$NS_S" link show "$IF_S" | grep -q LOWER_UP && ip -n "$NS_R" link show "$IF_R" | grep -q LOWER_UP; then break; fi
    sleep 0.1
  done
  # permanent neighbour entries: MACs change on every recreation, so read them now
  local mac_s mac_r
  mac_s=$(ip netns exec "$NS_S" cat "/sys/class/net/$IF_S/address")
  mac_r=$(ip netns exec "$NS_R" cat "/sys/class/net/$IF_R/address")
  step ip -n "$NS_S" neigh replace "${IP_R%/*}" lladdr "$mac_r" dev "$IF_S" nud permanent
  step ip -n "$NS_R" neigh replace "${IP_S%/*}" lladdr "$mac_s" dev "$IF_R" nud permanent
  echo "Testbed up: $NS_S($IP_S) <-> $NS_R($IP_R), offloads disabled"
}

status() {
  local ns
  for ns in "$NS_S" "$NS_R"; do
    echo "== $ns =="
    ip netns exec "$ns" ip -br addr 2>/dev/null || echo "(missing)"
  done
}

check() {
  set +e   # keep going and report every problem; do not abort on the first failing command
  local fail=0 ns ifc addr f v pair
  ok()   { printf '  PASS  %s\n' "$*"; }
  bad()  { printf '  FAIL  %s\n' "$*"; fail=1; }
  info() { printf '  INFO  %s\n' "$*"; }
  for pair in "$NS_S:$IF_S:${IP_S%/*}" "$NS_R:$IF_R:${IP_R%/*}"; do
    IFS=: read -r ns ifc addr <<< "$pair"
    if [ -e "/run/netns/$ns" ]; then ok "namespace $ns exists"; else bad "namespace $ns is missing"; continue; fi
    if ip -n "$ns" -br addr show dev "$ifc" 2>/dev/null | grep -q "$addr/24"; then ok "$ns: $ifc has $addr/24"; else bad "$ns: $ifc does not have $addr/24"; fi
    if ip -n "$ns" link show dev "$ifc" 2>/dev/null | grep -q LOWER_UP; then ok "$ns: $ifc link is up"; else bad "$ns: $ifc link is down"; fi
    for f in tcp-segmentation-offload generic-segmentation-offload generic-receive-offload tx-udp-segmentation; do
      v=$(ip netns exec "$ns" ethtool -k "$ifc" 2>/dev/null | awk -v k="$f:" '$1==k {print $2}')
      if [ "$v" = off ]; then ok "$ns: $f is off"; else bad "$ns: $f is '${v:-unknown}', expected off"; fi
    done
  done
  if [ -e "/run/netns/$NS_S" ] && [ -e "/run/netns/$NS_R" ]; then
    if ip netns exec "$NS_S" ping -c 2 -W 1 -q "${IP_R%/*}" > /dev/null 2>&1; then ok "ping sender -> receiver"; else bad "ping sender -> receiver failed"; fi
    if ip netns exec "$NS_R" ping -c 2 -W 1 -q "${IP_S%/*}" > /dev/null 2>&1; then ok "ping receiver -> sender"; else bad "ping receiver -> sender failed"; fi
    for pair in "$NS_S:$IF_S" "$NS_R:$IF_R"; do
      IFS=: read -r ns ifc <<< "$pair"
      v=$(ip netns exec "$ns" tc qdisc show dev "$ifc" 2>/dev/null | head -n1)
      case "$v" in
        *netem*) info "netem is ACTIVE on $ns/$ifc: ${v#qdisc }";;
        *)       info "no netem on $ns/$ifc (${v:-no qdisc info})";;
      esac
      v=$(ip netns pids "$ns" 2>/dev/null | tr '\n' ' ')
      if [ -n "${v// /}" ]; then info "processes running in $ns: $v"; fi
    done
  fi
  if ip -br link | grep -qE "$IF_S|$IF_R"; then bad "a testbed veth leaked into the main namespace"; else ok "no testbed interfaces in the main namespace"; fi
  v=$(ip route show default | head -n1)
  if [ -n "$v" ]; then ok "main default route untouched: $v"; else bad "main namespace has no default route"; fi
  if [ "$fail" = 0 ]; then echo "RESULT: all checks passed"; else echo "RESULT: FAILED"; fi
  return "$fail"
}

case "${1:-}" in
  up) up ;; down) down ;; status) status ;; check) check ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
