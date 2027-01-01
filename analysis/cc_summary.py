#!/usr/bin/env python3
"""Congestion control comparison: match trial logs to receiver rows (same rule as large_summary.py)."""
import csv, statistics
from datetime import datetime
ts = lambda x: datetime.fromisoformat(x).timestamp()
rd = lambda p: list(csv.DictReader(open(p)))
rx = rd("results/cc/tcp_results.csv") + rd("results/cc/quic_results.csv")
for r in rx:
    r["t"] = ts(r["timestamp"])
out, used = [], set()
for b in rd("results/cc/cc_done.csv"):
    for tr in rd(b["trial_log"]):
        s, e = ts(tr["utc_start"]), ts(tr["utc_end"])
        m = [i for i, r in enumerate(rx) if all(r[k] == tr[k] for k in ("tier", "rs_n", "rs_k"))
             and r["file_size_class"] == "small" and s <= r["t"] <= e + 1.5]
        assert len(m) <= 1 and not used.intersection(m), f"ambiguous match in {b['trial_log']}"
        used.update(m)
        r = rx[m[0]] if m else None
        done = bool(r) and r["completion"] == "1" and r["sha256_match"] == "1"
        out.append(dict(cond=b["cond"], variant=b["variant"], round=b["round"], trial=tr["trial"],
                        completed=int(done), sender_ok=tr["ok"],
                        latency_ms=float(r["latency_ms"]) if done else 1200000))
with open("results/analysis/cc_trials.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(out[0])); w.writeheader(); w.writerows(out)
for c in ("uni5", "uni10"):
    for v in ("t1", "t2reno", "t2cubic"):
        g = [o for o in out if o["cond"] == c and o["variant"] == v]
        x = sorted(o["latency_ms"] / 1000 for o in g)
        print(c, v, "n", len(g), "ok", sum(o["completed"] for o in g),
              "median_s", round(statistics.median(x), 2), "p95_s", round(x[int(-(-0.95 * len(x) // 1)) - 1], 2))
print("trials", len(out), "completed", sum(o["completed"] for o in out),
      "disagreements", sum(o["completed"] != int(o["sender_ok"] == "1") for o in out))
