#!/usr/bin/env python3
"""250 MiB (medium) with 50 MiB (small) control, from the batches in large_done.csv."""
import csv, math, statistics
from datetime import datetime

ts = lambda x: datetime.fromisoformat(x).timestamp()
rd = lambda p: list(csv.DictReader(open(p)))
BYTES = {"small": 52429588, "medium": 262144788}
rx = rd("results/raw/tcp_results.csv") + rd("results/raw/quic_results.csv")
for r in rx:
    r["t"] = ts(r["timestamp"])

out, used = [], set()
for b in rd("results/raw/large_done.csv"):
    for tr in rd(b["trial_log"]):
        s, e = ts(tr["utc_start"]), ts(tr["utc_end"])
        m = [i for i, r in enumerate(rx) if all(r[k] == tr[k] for k in ("tier", "rs_n", "rs_k"))
             and r["file_size_class"] == b["size"] and s <= r["t"] <= e + 1.5]
        assert len(m) <= 1 and not used.intersection(m), f"ambiguous match in {b['trial_log']}"
        used.update(m)
        r = rx[m[0]] if m else None
        done = bool(r) and r["completion"] == "1" and r["sha256_match"] == "1"
        lat = float(r["latency_ms"]) if done else None
        cfg = f"T4 RS({tr['rs_n']},{tr['rs_k']})" if tr["tier"] == "4" else "T" + tr["tier"]
        out.append(dict(size=b["size"], cond=b["cond"], config=cfg, round=b["round"], trial=tr["trial"],
                        completed=int(done), sender_ok=tr["ok"], latency_ms=lat,
                        goodput_mbps=round(BYTES[b["size"]] * 8 / lat / 1000, 3) if done else 0,
                        trial_log=b["trial_log"]))

def save(name, rows):
    with open("results/analysis/" + name, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)

fmt = lambda v: "fail" if v == math.inf else round(v, 2)
summary = []
for key in sorted({(o["size"], o["cond"], o["config"]) for o in out}, key=lambda k: (k[0] != "small", k[1] != "uni5", k[2])):
    g = [o for o in out if (o["size"], o["cond"], o["config"]) == key]
    x = sorted(o["latency_ms"] / 1000 if o["completed"] else math.inf for o in g)
    summary.append(dict(size=key[0], cond=key[1], config=key[2], n=len(g), ok=sum(o["completed"] for o in g),
                        median_s=fmt(statistics.median(x)), p95_s=fmt(x[math.ceil(0.95 * len(x)) - 1]),
                        goodput_mbps=round(statistics.median(o["goodput_mbps"] for o in g), 2)))
save("large_trials.csv", out)
save("large_summary.csv", summary)
for row in summary:
    print(*row.values(), sep="\t")
print("trials", len(out), "completed", sum(o["completed"] for o in out),
      "disagreements", sum(o["completed"] != (o["sender_ok"] == "1") for o in out))
