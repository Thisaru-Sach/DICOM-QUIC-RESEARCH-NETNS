#!/usr/bin/env bash
# nsrun.sh — run a command inside a testbed namespace, pinned to one CPU, as your user
# Usage: sudo bash scripts/nsrun.sh sender|receiver [--cpu N] -- command args...
# Defaults: sender -> CPU 2, receiver -> CPU 4 (override with CPU_S / CPU_R or --cpu)
# Use absolute paths for the command (sudo resets PATH).
set -euo pipefail
CPU_S=${CPU_S:-2}; CPU_R=${CPU_R:-4}
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo"; exit 1; }
ns=${1:-}; shift || true
case "$ns" in
  sender) cpu=$CPU_S;; receiver) cpu=$CPU_R;;
  *) echo "Usage: sudo bash $0 sender|receiver [--cpu N] -- cmd ..."; exit 1;;
esac
if [ "${1:-}" = "--cpu" ]; then cpu=$2; shift 2; fi
if [ "${1:-}" = "--" ]; then shift; fi
[ $# -gt 0 ] || { echo "No command given"; exit 1; }
exec ip netns exec "$ns" taskset -c "$cpu" sudo -u "${SUDO_USER:-root}" -H "$@"
