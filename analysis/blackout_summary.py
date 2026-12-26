# blackout_summary.py: analyse every completed 10 s blackout batch in the raw manifest
import csv, math, re, statistics, subprocess
rows, syn = [], [0, 0]
for m in csv.DictReader(open("results/raw/run_manifest.csv")):
    if m["blackout_s"] != "10" or m["exit_code"] != "0" or m["sender_ok"] != "5/5":
        continue
    pcap = m["capture_file"]
    out = subprocess.run(["python3", "scripts/analyze_blackout.py", pcap, m["blackout_log"]],
                         capture_output=True, text=True, check=True).stdout
    cfg = "T4 RS(%s)" % m["rs_configs"].replace(" ", ",") if m["tier"] == "T4" else m["tier"]
    if m["tier"] == "T1":
        s = re.search(r"tcp_syn_frames=(\d+)\s+trials=(\d+)", out)
        syn[0] += int(s[1]); syn[1] += int(s[2])
    for r in csv.DictReader(open(pcap[:-5] + "_analysis.csv")):
        rows.append({"config": cfg, "capture": pcap, **r})
with open("results/analysis/blackout_trials.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
p95 = lambda v: sorted(v)[math.ceil(0.95 * len(v)) - 1]
for c in sorted({r["config"] for r in rows}):
    g = [r for r in rows if r["config"] == c]
    ok = [r for r in g if r["status"] == "ok"]
    print(f"{c}: n={len(g)} ok={len(ok)}")
    for col in ("resume_after_end_s", "stall_s"):
        v = [float(r[col]) for r in ok]
        print(f"   {col:20s} median {statistics.median(v):.2f}  p95 {p95(v):.2f}  min {min(v):.2f}  max {max(v):.2f}")
print(f"T1 SYNs {syn[0]} for {syn[1]} trials; total trials {len(rows)}")
