#!/usr/bin/env python3
"""Loss-window summary: T1 from the rerun log, T2-T4 from the first run."""
import csv, math, os, re, statistics
from datetime import datetime

OFFSET_MS = 208.7  # sender read+SHA-256, 50 MB, QUIC tiers only (as in prepare.R)
ts = lambda x: datetime.fromisoformat(x).timestamp()
rd = lambda p: list(csv.DictReader(open(p)))
rx = rd("results/raw/tcp_results.csv") + rd("results/raw/quic_results.csv")
for r in rx:
    r["t"] = ts(r["timestamp"])

out, used = [], set()
for path, want_t1 in (("~/window_t1_raw.log", True), ("~/window_raw.log", False)):
    text = open(os.path.expanduser(path), errors="replace").read()
    for block in re.split(r"^##### (?=.*round=)", text, flags=re.M)[1:]:
        head = block.splitlines()[0]
        if (re.search(r" T([1-4])\b", head).group(1) == "1") != want_t1:
            continue
        loss = int(re.search(r"loss=(\d+)", head).group(1))
        rnd = int(re.search(r"round=(\d+)", head).group(1))
        s_log = re.search(r"sender-confirmed trials:.*\(log: (\S+?)\)", block).group(1)
        w_log = re.search(r"blackout fired.*\(log: (\S+?)\)", block).group(1)
        wins = [ts(w["utc_bo_start"]) for w in rd(w_log)]
        for tr in rd(s_log):
            s, e = ts(tr["utc_start"]), ts(tr["utc_end"])
            m = [i for i, r in enumerate(rx) if all(r[k] == tr[k] for k in ("tier", "rs_n", "rs_k"))
                 and s <= r["t"] <= e + 1.5]
            assert len(m) <= 1 and not used.intersection(m), f"ambiguous match in {s_log}"
            used.update(m)
            r = rx[m[0]] if m else None
            done = bool(r) and r["completion"] == "1" and r["sha256_match"] == "1"
            lat = float(r["latency_ms"]) if done else None
            hit = [w for w in wins if s <= w < e]
            timing = "no_window" if not hit else ("too_late" if e - hit[0] < 1 else "hit")
            cfg = f"T4 RS({tr['rs_n']},{tr['rs_k']})" if tr["tier"] == "4" else "T" + tr["tier"]
            out.append(dict(loss=loss, config=cfg, round=rnd, trial=tr["trial"], completed=int(done),
                            sender_ok=tr["ok"], latency_ms=lat,
                            latency_adj_ms=None if lat is None else round(lat - (OFFSET_MS if tr["tier"] != "1" else 0), 3),
                            timing=timing, trial_log=s_log))

def save(name, rows):
    with open("results/analysis/" + name, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)

summary = []
for loss, cfg in sorted({(o["loss"], o["config"]) for o in out}):
    g = [o for o in out if (o["loss"], o["config"]) == (loss, cfg)]
    x = sorted(o["latency_ms"] / 1000 if o["completed"] else math.inf for o in g)
    summary.append(dict(loss=loss, config=cfg, n=len(g), ok=sum(o["completed"] for o in g),
                        median_s=round(statistics.median(x), 2), p95_s=round(x[math.ceil(0.95 * len(x)) - 1], 2),
                        too_late=sum(o["timing"] != "hit" for o in g)))
save("window_trials.csv", out)
save("window_summary.csv", summary)
for row in summary:
    print(*row.values(), sep="\t")
print("trials", len(out), "completed", sum(o["completed"] for o in out),
      "disagreements", sum(o["completed"] != (o["sender_ok"] == "1") for o in out))
