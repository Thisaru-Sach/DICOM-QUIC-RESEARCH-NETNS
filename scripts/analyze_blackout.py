#!/usr/bin/env python3
"""analyze_blackout.py: resume times from a receiver-side pcap plus the blackout watcher log.

tcpdump taps veth-r BEFORE the nft ingress drop, so the capture also contains packets the blackout
dropped. Data frames are therefore split by time: inside [bo_start, bo_end) they are probes or
retransmissions that never arrived; the first data frame at or after bo_end is the resume.
Uncertainty: bo_start/bo_end are logged by the watcher a few tens of ms after the rules change.
Usage: python3 scripts/analyze_blackout.py RUN.pcap RUN_watch.csv [--src 10.10.0.11] [--min-len 1000]
"""
import argparse, csv, datetime, os, subprocess, sys


def tshark(pcap, flt, fields):
    cmd = ["tshark", "-r", pcap, "-Y", flt, "-T", "fields"]
    for f in fields:
        cmd += ["-e", f]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"tshark failed: {r.stderr.strip()}")
    return [ln.split("\t") for ln in r.stdout.splitlines() if ln.strip()]


def ts(s):
    return datetime.datetime.fromisoformat(s).timestamp()


def main():
    ap = argparse.ArgumentParser(description="Resume times from a blackout pcap + watcher log")
    ap.add_argument("pcap")
    ap.add_argument("watch_csv")
    ap.add_argument("--src", default="10.10.0.11", help="data sender IP (default sender namespace)")
    ap.add_argument("--min-len", type=int, default=1000, help="min frame length counted as data")
    a = ap.parse_args()

    data = sorted(float(r[0]) for r in tshark(
        a.pcap, f"ip.src=={a.src} && frame.len>={a.min_len}", ["frame.time_epoch"]))
    syns = len(tshark(a.pcap, "tcp.flags.syn==1 && tcp.flags.ack==0", ["frame.time_epoch"]))
    rows = list(csv.DictReader(open(a.watch_csv)))

    out = []
    for r in rows:
        t0, t1 = ts(r["utc_bo_start"]), ts(r["utc_bo_end"])
        before = [t for t in data if t < t0]
        after = [t for t in data if t >= t1]
        row = {"trial": r["trial"], "blackout_s": round(t1 - t0, 3),
               "probe_frames_in_window": sum(1 for t in data if t0 <= t < t1)}
        if before and after:
            row["last_data_before_s"] = round(t0 - before[-1], 3)
            row["resume_after_end_s"] = round(after[0] - t1, 3)
            row["stall_s"] = round(after[0] - before[-1], 3)
            row["status"] = "ok"
        else:
            row["status"] = "no_data_before" if not before else "no_data_after"
        out.append(row)

    cols = ["trial", "blackout_s", "last_data_before_s", "probe_frames_in_window",
            "resume_after_end_s", "stall_s", "status"]
    for row in out:
        print({c: row.get(c, "") for c in cols})
    print(f"tcp_syn_frames={syns}  trials={len(rows)}  (T1: one SYN per trial means no reconnect)")
    dest = os.path.splitext(a.pcap)[0] + "_analysis.csv"
    with open(dest, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=cols, restval="")
        w.writeheader()
        w.writerows(out)
    print("wrote", dest)


if __name__ == "__main__":
    main()
