#!/usr/bin/env python3
"""blackout_watch.py: fire a path blackout once per trial, at a fixed transfer progress.

Run as root in the main namespace. Polls the veth byte counters with
`ip -n NS -s -j link show`, so it leaves no process inside the namespaces.
Per trial: wait until the sender's veth-s TX counter has grown by frac*bytes since
the link was last idle, run blackout.sh for --secs, measure how long until traffic
flows again (sender TX, receiver RX), then wait for the link to go idle before
re-arming. One row per blackout is appended to --log.
"""
import argparse, collections, csv, datetime, json, os, signal, subprocess, sys, time

NS_S, IF_S = "sender", "veth-s"
NS_R, IF_R = "receiver", "veth-r"
BLACKOUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "blackout.sh")
FIELDS = ["trial", "utc_trigger", "tx_at_trigger", "utc_bo_start", "utc_bo_end", "secs",
          "utc_first_tx", "resume_tx_s", "utc_first_rx", "resume_rx_s", "status"]


def utc():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds")


def counters(ns, ifc):
    r = subprocess.run(["ip", "-n", ns, "-s", "-j", "link", "show", "dev", ifc],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"ip failed for {ns}/{ifc}: {r.stderr.strip()}")
    st = json.loads(r.stdout)[0].get("stats64")
    if not st:
        raise RuntimeError("no stats64 in ip -j output (iproute2 too old?)")
    return st["tx"]["bytes"], st["rx"]["bytes"]


def bo(cmd):
    r = subprocess.run(["bash", BLACKOUT, cmd], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"blackout.sh {cmd} failed: {r.stderr.strip()}")


def fire(a, trial, tx_trig, w, logf):
    row = {"trial": trial, "utc_trigger": utc(), "tx_at_trigger": tx_trig, "secs": a.secs}
    try:
        bo("start")
        row["utc_bo_start"] = utc()
        time.sleep(a.secs)
    finally:
        bo("stop")
    t_end = time.monotonic()
    row["utc_bo_end"] = utc()
    tx0, _ = counters(NS_S, IF_S)
    _, rx0 = counters(NS_R, IF_R)
    got_tx = got_rx = False
    while not (got_tx and got_rx) and time.monotonic() - t_end < a.resume_timeout:
        time.sleep(a.poll)
        tx, _ = counters(NS_S, IF_S)
        _, rx = counters(NS_R, IF_R)
        t = time.monotonic()
        if not got_tx and tx - tx0 >= a.resume_bytes:
            got_tx = True
            row["utc_first_tx"] = utc()
            row["resume_tx_s"] = round(t - t_end, 3)
        if not got_rx and rx - rx0 >= a.resume_bytes:
            got_rx = True
            row["utc_first_rx"] = utc()
            row["resume_rx_s"] = round(t - t_end, 3)
    row["status"] = "ok" if (got_tx and got_rx) else "no_resume"
    w.writerow(row)
    logf.flush()
    print(f"[watch] trial {trial}: {row['status']}  resume_tx={row.get('resume_tx_s', '-')}s  "
          f"resume_rx={row.get('resume_rx_s', '-')}s", flush=True)


def main():
    ap = argparse.ArgumentParser(description="Fire a path blackout once per trial at fixed progress")
    ap.add_argument("--bytes", type=int, required=True, help="file size of one trial in bytes")
    ap.add_argument("--frac", type=float, default=0.30, help="fraction of --bytes sent before the blackout")
    ap.add_argument("--secs", type=float, default=10.0, help="blackout duration")
    ap.add_argument("--log", required=True, help="CSV file to append to")
    ap.add_argument("--poll", type=float, default=0.05)
    ap.add_argument("--idle-s", type=float, default=1.0)
    ap.add_argument("--idle-bytes", type=int, default=50000)
    ap.add_argument("--resume-bytes", type=int, default=10000)
    ap.add_argument("--resume-timeout", type=float, default=120.0)
    a = ap.parse_args()
    if os.geteuid() != 0:
        sys.exit("Run with sudo")
    if not 0 < a.frac < 1:
        sys.exit("--frac must be between 0 and 1")
    thresh = int(a.bytes * a.frac)

    os.makedirs(os.path.dirname(os.path.abspath(a.log)), exist_ok=True)
    new = not os.path.exists(a.log) or os.path.getsize(a.log) == 0
    logf = open(a.log, "a", newline="")
    w = csv.DictWriter(logf, fieldnames=FIELDS, restval="")
    if new:
        w.writeheader()
        logf.flush()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    print(f"[watch] armed: blackout {a.secs}s after {thresh} bytes of veth-s TX per trial -> {a.log}", flush=True)

    hist = collections.deque()
    state, base, trial = "ARMED", None, 0
    try:
        while True:
            now = time.monotonic()
            tx, _ = counters(NS_S, IF_S)
            hist.append((now, tx))
            while now - hist[0][0] > a.idle_s + 2 * a.poll:
                hist.popleft()
            idle = (now - hist[0][0] >= 0.9 * a.idle_s) and (tx - hist[0][1] < a.idle_bytes)
            if state == "WAIT_IDLE":
                if idle:
                    state, base = "ARMED", tx
            elif base is None or idle:
                base = tx
            elif tx - base >= thresh:
                trial += 1
                fire(a, trial, tx, w, logf)
                hist.clear()
                state = "WAIT_IDLE"
            time.sleep(a.poll)
    finally:
        try:
            bo("stop")
        except Exception:
            pass
        logf.close()


if __name__ == "__main__":
    main()
