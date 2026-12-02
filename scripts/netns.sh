#!/usr/bin/env bash
# netns.sh — create / destroy the two-namespace QUIC/DICOM testbed
# Usage: sudo bash scripts/netns.sh up|down|status
set -euo pipefail

NS_S=sender;   IF_S=veth-s; IP_S=10.10.0.11/24
NS_R=receiver; IF_R=veth-r; IP_R=10.10.0.12/24

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo"; exit 1; }

up() {
  if [ -e "/run/netns/$NS_S" ] || [ -e "/run/netns/$NS_R" ]; then
    echo "Namespaces already exist. Run: sudo bash $0 down"; exit 1
  fi
  ip netns add "$NS_S"
  ip netns add "$NS_R"
  # veth pair is created directly inside the namespaces
  ip -n "$NS_S" link add "$IF_S" type veth peer name "$IF_R" netns "$NS_R"
  ip -n "$NS_S" addr add "$IP_S" dev "$IF_S"
  ip -n "$NS_R" addr add "$IP_R" dev "$IF_R"
  ip -n "$NS_S" link set lo up
  ip -n "$NS_R" link set lo up
  ip -n "$NS_S" link set "$IF_S" up
  ip -n "$NS_R" link set "$IF_R" up
  echo "Testbed up: $NS_S($IP_S) <-> $NS_R($IP_R)"
}

down() {
  ip netns del "$NS_S" 2>/dev/null || true
  ip netns del "$NS_R" 2>/dev/null || true
  echo "Testbed removed"
}

status() {
  for ns in "$NS_S" "$NS_R"; do
    echo "== $ns =="
    ip netns exec "$ns" ip -br addr 2>/dev/null || echo "(missing)"
  done
}

case "${1:-}" in
  up) up ;; down) down ;; status) status ;;
  *) echo "Usage: sudo bash $0 up|down|status"; exit 1 ;;
esac
