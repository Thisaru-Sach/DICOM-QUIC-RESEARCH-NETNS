#!/usr/bin/env python3
"""T2 vs T3 store-and-forward (T3-SF) vs T3 cut-through (T3-CT), 50 MiB."""
import csv, math, os, re, statistics
from datetime import datetime

ts = lambda x: datetime.fromisoformat(x).timestamp()
rd = lambda p: list(csv.DictReader(open(p)))
rx = rd("results/raw/quic_results.csv")
for r in rx:
    r["t"] = ts(r["timestamp"])

out, used = [], set()
text = open(os.path.expanduser("~/cutthrough_raw.log"), errors="replace").read()
for block in re.split(r"^##### (?=.*round=)", text, flags=re.M)[1:]:
    h = re.search(r"round=(\d+) cond=(\S+) T(\d) cut=(\d)", block.splitlines()[0])
    rnd, cond, tier, cut = h.groups()
    variant = "T2" if tier == "2" else ("T3-CT" if cut == "1" else "T3-SF")
    s_log = re.search(r"sender-confirmed trials:.*\(log: (\S+?)\)", block).group(1)
    for tr in rd(s_log):
        s, e = ts(tr["utc_start"]), ts(tr["utc_end"])
        m = [i for i, r in enumerate(rx) if r["tier"] == tier and s <= r["t"] <= e + 1.5]
        assert len(m) <= 1 and not used.intersection(m), f"ambiguous match in {s_log}"
        used.update(m)
        r = rx[m[0]] if m else None
        done = bool(r) and r["completion"] == "1" and r["sha256_match"] == "1"
        lat = float(r["latency_ms"]) if done else None
        gap = lat - float(r["transfer_only_ms"]) if done else None
        out.append(dict(cond=cond, variant=variant, round=rnd, trial=tr["trial"], completed=int(done),
                        sender_ok=tr["ok"], latency_ms=lat,
                        gap_ms=None if gap is None else round(gap, 3), trial_log=s_log))

def save(name, rows):
    with open("results/analysis/" + name, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)

summary = []
for cond, variant in sorted({(o["cond"], o["variant"]) for o in out}):
    g = [o for o in out if (o["cond"], o["variant"]) == (cond, variant)]
    x = sorted(o["latency_ms"] / 1000 if o["completed"] else math.inf for o in g)
    summary.append(dict(cond=cond, variant=variant, n=len(g), ok=sum(o["completed"] for o in g),
                        median_s=round(statistics.median(x), 2), p95_s=round(x[math.ceil(0.95 * len(x)) - 1], 2),
                        gap_s=round(statistics.median(o["gap_ms"] for o in g if o["completed"]) / 1000, 2)))
save("cutthrough_trials.csv", out)
save("cutthrough_summary.csv", summary)
for row in summary:
    print(*row.values(), sep="\t")
print("trials", len(out), "completed", sum(o["completed"] for o in out),
      "disagreements", sum(o["completed"] != (o["sender_ok"] == "1") for o in out))
