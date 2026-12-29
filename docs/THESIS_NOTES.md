# Thesis notes (running log; update at each milestone)

Status of the numbers: everything under "Observations" comes from smoke runs and pilots with n = 1 to 3 per cell.
It is NOT thesis data. The formal runs (>= 30 trials per cell) have not been done yet.

## Method decisions (state these in the thesis)
- Completion: a trial counts as completed when the RECEIVER recorded the file (completion=1 and sha256_match=1 in
  tcp_results.csv / quic_results.csv). The sender-side ACK outcome is kept separately in sender_trials_*.csv.
  In one pilot trial the receiver finished 1.5 s after the sender gave up, so the two views can disagree.
- Timeouts: base ack timeouts are 60 / 180 / 600 s per size class; loss experiments use a scale factor
  (--timeout-scale) so that slow trials are not recorded as failures. Scale to be fixed after the timing pilot.
- Loss model: Gilbert-Elliott via tc netem (loss gemodel), loss only in the bad state, burst lengths 2/3/5 packets
  for 5/10/20% long-run loss, both directions independently, fixed seeds 1001 and 2002. The old inject_loss.sh was
  mislabeled (about 17/33/56% real loss) and its results are not comparable.
- Loss window (proposal 5.4): 40-60% loss on both interfaces for a fixed window (burst 3), clean background first,
  5% background later. Starts when 30% of the trial's bytes have crossed veth-s; netem seeds are 1001+trial and
  2002+trial. The proposal gives no window length; chosen empirically with pilots.
- Blackout (proposal 5.3/5.7): 10 s total path drop in both directions (nft ingress drop on veth-s and veth-r),
  started at 30% transfer progress. Timing is measured from a header-only tcpdump on veth-r, not from the
  watcher's polling (polling floor about 0.06 s).
- For T3/T4 the sender-to-proxy leg is loopback and unimpaired; netem and blackouts hit only proxy-to-receiver.
  transfer_only_ms is not comparable across tiers for T3/T4 (store-and-forward proxy); use latency_ms.
- Monitoring: pidstat -C python and mpstat on CPUs 2/4/6 run for every exp.sh run (CPU-starvation check).

## Deviations from the proposal (decide how to document each)
- Namespaces + veth instead of two VirtualBox VMs (no nested virtualization on the Hyper-V host).
- Proxy is a custom aioquic stream relay, not quiche with HTTP/3 CONNECT-UDP. Do not claim CONNECT-UDP.
- T1 baseline is custom TLS-over-TCP with the same framing as the QUIC tiers, not DIMSE or STOW-RS.
- Dataset is synthetic multi-frame CT-style DICOM (50 / 250 / 1024 MiB), not TCIA files (50 / 300 / 1000 MB).
- RS notation: proposal 5.3 writes RS(4,6), RS(6,9) (k,n) while 5.4 writes RS(n,k). Pick one convention.
- Tiers 2 and 3 are "conditional on time" in proposal 5.7; tiers 1 and 4 are the minimum comparison.
- Proposal mentions Gilbert-Elliott "alongside uniform random loss"; uniform loss is not implemented yet.
- Proposal says "QUIC via Connection ID migration" after a blackout; a blackout with unchanged addresses does not
  migrate the connection. What is measured is time to resume. Ask the supervisor what is intended.

## Observations (smoke / pilot, n = 1 to 3; confirm with 30 trials)
- 10 s blackout, 50 MiB, clean link (capture-based): QUIC T2 resumed 0.479 s after the path returned (stall 10.55 s,
  7 probe frames in the window, n=1); T4 RS(6,4) 1.781 s (stall 11.86 s, n=1); TCP T1 3.10 s and 3.17 s (stall about
  13.2 s, n=2). TCP did not reconnect (2 SYNs for 2 trials). TCP in-window retransmits at about 0.18, 0.59, 1.44, 3.1,
  6.37 s after blackout start, i.e. exponential backoff. One blackout is one point on a backoff sawtooth.
- RS cannot shorten a total blackout (all fragments share one connection and the path is fully down).
- CPU: on a clean link the 50 MiB T2 receiver reached 97% of one core and the sender 91%; latency on a clean link is
  CPU-bound in the Python QUIC stack. Report CPU next to latency. (n=1)
- 60% loss window, T4, 50 MiB, clean background, base 60 s timeout:
  20 s window: 6 of 6 trials completed (RS(6,4) mean 41 s; RS(4,4) mean 36 s)
  30 s window: 6 of 6 completed (RS(6,4) 47 s; RS(4,4) 44 s)
  40 s window: 1 of 2 completed (RS(4,4)); RS(6,4) 0 of 1 within the sender timeout
  50 s window: 0 of 4 within the sender timeout (RS(4,4) 0 of 4, RS(6,4) finished at 61.5 s, receiver-side only)
  RS(6,4) showed no sign of completing from fewer than all 6 fragments: fragments share one connection and tend to
  finish together. If this holds with more trials, parity over reliable QUIC streams adds bytes without helping
  against a burst. Raise with the supervisor.
- Failed trials originally left no record and stopped the run; fixed (per-trial sender log, KEEP_GOING, drain wait).

## Commits so far on NETNS main
dc19b4f RS configs selectable (k == n allowed) | 3109e80 blackout scripts | ac359c8 exp.sh --blackout |
c835daf tcpdump capture | b058324 analyze_blackout.py | d42039b pidstat/mpstat | 4c57592 loss window |
ec5b9d2 failure-tolerant runs + sender trial log + pilot_window.sh

## Open questions for the supervisor
1. Is "time to resume" an acceptable reading of Session Recovery Elasticity, given TCP did not renegotiate?
2. Accept receiver-confirmed completion plus a deadline analysis (latency_ms <= D) for the 40-60% window experiment?
3. Accept a scaled timeout for the loss experiments?
4. Accept synthetic DICOM, a custom proxy and a custom TLS baseline as documented deviations?

## Timing pilot and probes (smoke runs, 50 MiB; n = 1 to 3; not thesis data)
- 5% loss, 3 trials each, timeout scale 5, all completed: T1 median 141 s, T2 47 s, T3 49 s, T4 67 s
  (RS(6,4) and RS(9,6) pooled). Whole-run durations 439 / 182 / 151 / 535 s (T4: six trials).
- 10% and 20% loss at scale 5 (300 s): 0 of 3 completed in T1, T2 and T3, and 0 of 6 in T4.
  Sender and receiver agreed (no rows on either side).
- Shaper check from tc counters: the drop rate per direction matched the label for T2-T4
  (about 5.0%, 9.8-10.0%, 15-21%).
- T2 at 10%, one trial, scale 20: completed in 419 s, hash OK. T1 at 10%, one trial, scale 20: not completed,
  sender stopped at 1114.5 s (cause not yet identified). T2 at 20%, one trial, scale 60: not completed in 3600 s.
- T1 at 20%: two of three trials in the first run failed within seconds with "No route to host". After permanent
  neighbour entries were set by hand, the rerun gave three ordinary timeouts. Cause (ARP probes crossing the lossy
  link) is plausible but not confirmed. The hand-set entries are lost when the namespaces are recreated.
- Timeout semantics differ by tier: the QUIC sender's ack timeout is a total deadline, while the TCP sender uses a
  socket timeout, which restarts on every read (inactivity limit). One T1 trial ran 994 s against a 300 s limit.
  Make them comparable before reporting T1 against T2-T4.
- Consequence: at 10% a trial takes minutes (T2 419 s), at 20% bursty loss nothing completed in an hour.
  A 30-trial design at these levels needs either very long runs, a different loss model (the proposal also mentions
  uniform random loss), smaller files, or non-completion reported as a result. Decision pending.

## 2026-12-22: sender timeouts
- tcp_sender.py now enforces a total per-trial deadline across send and ACK (commit de199f7). Trials run before this used a per-operation timeout.
- The T1 bursty-10% scale-20 trial (2026-12-19 run) ended at 1114.5 s, below its 1200 s limit, logged as TIMEOUT. Likely a kernel ETIMEDOUT (tcp_retries2=15): inferred, errno was not logged.
- The log now separates "app deadline" from "kernel errno N". App deadline path verified with one smoke trial (60 s); the kernel path has not been observed since.

## 2026-12-22: harness bug, 300 s cap on QUIC paths
- masque_proxy.py held the outer tunnel with asyncio.sleep(300), closing it mid-transfer; the silent inner leg also hit idle_timeout=300 s.
- T3/T4 runs from before this fix that needed more than about 300 s are invalid as protocol results (includes bursty and uni20 pilot failures). Rerun them.
- Fix: outer tunnel waits until closed and is closed when the sender disconnects; idle_timeout raised to 14400 s in proxy, QUIC sender and QUIC receiver (T2-T4). The ACK deadline is the effective limit.
- Check (n=1-2, smoke): T3 uni5 2/2 (29.2, 29.7 s); T3 uni20 completed in 340.6 s. T4 not yet rechecked.

## 2026-12-24: why bursty 10% T2 stalls (smoke, n=2 qlog runs)
- qlog (QLOG_DIR, off by default): ACKs stop, sender probes once per PTO with doubling intervals until the 180 s deadline. In the two-ended run none of the sender's last 17 packets reached the receiver; netem and receiver counts agree (no socket buffer errors).
- Standalone netem test (200k UDP packets, seed 1001): loss 10.05%, mean burst 3.04, bursts >=9/17/20: 264/13/6 (theory 258/10/3). netem behaves as configured.
- Interpretation: Gilbert-Elliott bursts are counted in packets, not time; a burst longer than the flight leaves only probes, each waiting about twice as long. Not shown for every earlier failure.
- Open: report as finding (completion within deadline) vs change loss model; ask supervisor. Full collection must vary and record netem seeds.

## 2026-12-24: collection design (50 MB, block 1)
- drive.sh: conditions clean, uni5, uni10, loss5; 6 rounds x 5 trials = 30 per tier/config; tier order rotates by round; RS(4,4), (5,4), (6,4), (8,4), (9,6); deadline 1200 s; netem seed per condition and round, shared across tiers.
- Only trial logs listed in results/raw/driver_done.csv count.
- netns.sh now recreates permanent neighbour entries on every namespace setup.

## 2026-12-26: uni20 block and updated analysis (50 MB)
- uni20, 30 per config: T1 0/30 within 1200 s (25 app deadline, 5 kernel errno 110), T2 30/30, T3 30/30, RS(4,4) 29/30, RS(6,4) 30/30.
- Total 1110 trials, 1077 completed. Holm families now span five conditions; use this run's p-values. loss5 T1 vs T3 is p=0.053 (was 0.040 with four conditions).
- uni20 has only RS(4,4) and RS(6,4). T1 median there is ">1200 s".

## 2026-12-26: 10 s blackout, clean link, 50 MB (30 per config)
- T1, T2, T3, RS(4,4), RS(6,4): 150/150 completed. Blackout once per trial at 30% of bytes sent.
- Resume after blackout end, median/p95 s: T1 3.14/3.22, T2 5.65/9.74, T3 1.73/9.38, RS(4,4) 2.27/9.38, RS(6,4) 5.03/9.39.
- Kruskal-Wallis p=0.017; only T1 vs T3 significant after Holm (p=0.020, delta 0.47). T1: one SYN per trial (no reconnect).
- Wide QUIC spread may be due to probe backoff timing: interpretation, not verified.

## 2026-12-27: loss-window watcher bug
- The watcher re-armed during QUIC backoff silence, firing several windows per trial (5 for 2 trials). Now re-arms only after the sender logs the trial. Earlier window pilots are not usable.
- 10 s blackout data checked: 30/30 batches had exactly one blackout per trial.
- Collection: 40% and 60% (burst 3, both directions), 10 s, clean background, 30 per config; netem seeds differ per round and level, recorded in the watcher log.

## 2026-12-27: T1 loss-window rerun
- In the first run, T1 trials could finish while the 10 s window was still on, so the next trial started under loss (2 s gap). Timing check: 38/60 T1 trials spanned a full window; 240/240 QUIC trials did.
- All 60 T1 trials are rerun with a 15 s gap, as a separate block (not interleaved with the other tiers). The first-run T1 window data is not used.
- Trials that finish before the window can act are kept and counted.

## 2026-12-27: loss-window analysis (10 s, 40%/60% loss, trigger at 30%, 50 MB, n=30)
- 300/300 completed. T1 from the rerun (separate block), T2-T4 from the first run. Window missed 3 (40%) and 6 (60%) T1 trials; all kept.
- Holm within level: T1 faster than all QUIC configs; RS(6,4) slower than all; T3 vs RS(4,4) not significant; T2 vs T3 significant at 40%, not at 60% (p=0.058). Offset adjustment changes no significance result.
- Scripts: analysis/window_summary.py, analysis/window_stats.R. Both read the two window logs or their output.

## 2026-12-27: consolidated points for the thesis

### Architecture (important)
- T3/T4 use a custom STORE-AND-FORWARD QUIC relay on the sender side (proxy/masque_proxy.py). It terminates QUIC and buffers each data stream until complete before forwarding; only control stream 0 is relayed incrementally.
- It is not MASQUE CONNECT-UDP (RFC 9298), which forwards UDP datagrams as they arrive. Do not word results as MASQUE overhead.
- Sender-to-relay is a loss-free local hop; only relay-to-receiver is impaired. T3 minus T2 includes buffering delay AND relay processing cost (see cut-through results).
- 50 MB median (latency - transfer_only), all raw runs pooled (diagnostic only): T2 about 0.25 s, T3 about 3.7-4.1 s, T4 about 3.9-7.7 s (rises with n).
- T3 vs RS configs use the same relay. Any comparison of T3/T4 with T1/T2 includes relay buffering.
- Decision: keep the data, describe it as above, and add a cut-through T3 comparison (clean, uni5, 50 MB, n=30, interleaved with T2 and store-and-forward T3). Cut-through is still not real MASQUE. Tell supervisor, since it affects RQ1 wording.

### Main results (50 MB; block 1 + uniform 20%; 1110 trials, 1077 completed, deadline 1200 s)
Median latency (s), order: T1, T2, T3, RS(4,4), RS(5,4), RS(6,4), RS(8,4), RS(9,6)
- clean: 0.18, 3.66, 7.25, 7.18, 8.84, 10.76, 14.45, 11.05
- uniform 5%: 5.94, 25.80, 29.14, 29.94, 37.16, 44.43, 59.85, 45.24
- uniform 10%: 69.20, 62.03, 66.17, 65.41, 81.93, 97.86, 132.14, 100.21
- uniform 20%: >1200 (0/30), 357.73, 370.25, 374.49 (29/30), not run, 563.39, not run, not run
- bursty 5%: 105.30, 50.45, 53.31, 67.95, 68.91, 85.02, 133.57, 79.24 (28/30)
- Bursty 5%: T2 vs T1 significant (p=0.036, delta 0.40); T3 vs T1 not (p=0.053); T2 vs T3 not.
- Uniform 10%: T2 beat T1 and T3; T1 vs T3 no difference. Uniform 20%: T2 vs T3 p=0.053.
- RS(4,4) (no parity) had the best goodput among RS configs; under bursty 5% RS(5,4) did not differ significantly from it. All fragments share one QUIC connection (limitation).
- T1 uniform 20% failures: 25 application deadline, 5 kernel errno 110.

### 10 s blackout (30 each, 150/150 completed, one blackout per trial verified)
- Resume after blackout end, median/P95 (s): T1 3.14/3.22, T2 5.65/9.74, T3 1.73/9.38, RS(4,4) 2.27/9.38, RS(6,4) 5.03/9.39.
- Kruskal-Wallis p=0.017; only T1 vs T3 significant after Holm (p=0.020, delta 0.47). No TCP reconnect (30 SYNs for 30 trials).
- QUIC spread attributed to probe backoff: interpretation, not verified.

### 10 s loss window (trigger at 30% of bytes, scaled by n/k for RS; loss 40% and 60%)
- Median/P95 (s) at 40%: T1 13.26/27.05, T2 17.16/22.42, T3 21.92/25.41, RS(4,4) 21.30/26.45, RS(6,4) 25.80/30.17.
- Median/P95 (s) at 60%: T1 13.25/28.60, T2 19.73/22.70, T3 20.01/26.23, RS(4,4) 23.00/27.30, RS(6,4) 27.09/31.49.
- T1 faster than all QUIC configs (delta -0.76 to -0.90). T2 faster than T3 at 40%, not significant at 60% (p=0.058). T3 vs RS(4,4) not significant (not proof of equivalence). RS(6,4) slower than all.
- T1 window missed 3 (40%) and 6 (60%) trials: at 50 MB TCP can finish before the interruption takes effect. Kept in the analysis. Derived from the deltas: T1 vs T2 without them is still about -0.76 (40%) and -0.71 (60%).
- T1 is a separate rerun block with a 15 s gap (first run contaminated: trials started inside the previous window).

### Large files (smoke, uniform 5%, n=1, NOT thesis data)
- Actual sizes: small 52,429,588 B (50 MiB), medium 262,144,788 B (250 MiB), large 1,073,742,612 B (1 GiB).
- Latency (s), T1, T2, T3, RS(4,4), RS(6,4): medium 30.6, 139.7, 165.1, 172.1, 250.0; large 139.3, 585.3, 685.8, 714.4, 1005.8.
- prepare.R and stats.R do not separate by size, and the 208.7 ms offset is for 50 MB only: fix before any large-file analysis.

### Method and deviations
- latency = sender start to all required bytes received. QUIC includes sender read + SHA-256 (208.7 ms at 50 MB) and RS encode; TCP excludes read/hash; RS decode and receiver hash not counted. The offset adjustment changed no significance result.
- Netem seed differs per condition and round, shared across tiers (the T1 window rerun reused its seeds).
- Invalidated by harness bugs, then fixed: 300 s cap on QUIC paths; loss-window watcher firing several times per trial.
- Bursty Gilbert-Elliott bursts are counted in packets; long bursts plus QUIC probe backoff can stall a transfer.
- Not run: bursty 10% and 20% (pilot: little or no completion), some RS configs at uniform 20%.
- aioquic 1.3.0 is patched (ACK frame capacity and ranges).

## 2026-12-28: cut-through comparison (50 MiB, n=30, interleaved, 180/180 completed)
- Median s (T2, T3 store-and-forward, T3 cut-through): clean 4.13, 7.99, 10.72; uni5 28.56, 32.41, 29.65.
- All pairs differ after Holm in both conditions (clean p=9.1e-11; uni5 p<=1.5e-06). CT vs SF delta: clean +0.99, uni5 -0.98.
- Median latency - transfer_only: T2 0.25, T3-SF 4.09, T3-CT 0.26 s.
- Proxy CPU s/trial, clean: CT 10.1, SF 6.1; full-core share of busy samples 53% vs 25%. Consistent with a proxy CPU bottleneck, not proof.
- Clean QUIC is partly CPU-limited (T2 receiver at full core in 48% of busy samples): limitation.
- T2 and T3-SF medians are about 10% above block 1: compare variants within this run only.
- Cut-through rows are stored as tier 3 in quic_results.csv; the mode is in ~/cutthrough_raw.log.

## 2026-12-28: large-file plan
- 250 MiB (medium) with a 50 MiB control in the same session; uni5 and uni10; T1, T2, T3 (store-and-forward), RS(4,4), RS(6,4); n=30 as 6 rounds of 5 with rotating config order and shared netem seeds.
- Deadlines: 1200 s (50 MiB), 3600 s (250 MiB). 1 GiB is reported only as single-trial feasibility timings.
- Compare sizes by goodput, and only within this session.

## 2026-12-29: large-file results (250 MiB + 50 MiB control, 600/600 completed, n=30)
- Median s (T1, T2, T3, RS(4,4), RS(6,4)):
  50 MiB uni5: 5.07, 24.61, 28.44, 28.64, 42.77
  250 MiB uni5: 31.04, 122.58, 139.92, 142.35, 215.66
  50 MiB uni10: 71.05, 60.47, 64.54, 62.76, 94.42
  250 MiB uni10: 366.24, 298.79, 322.07, 317.13, 478.93
- Holm within size and loss: uni5 T1 faster than all QUIC, T2 faster than T3 and RS(4,4); uni10 T2 fastest, T1 slower than T2/T3/RS(4,4), faster than RS(6,4). RS(6,4) slowest QUIC config everywhere.
- T3 vs RS(4,4) significant only at 250 MiB uni5 (T3 faster).
- Goodput 50 vs 250 MiB: only T1 uni5 differs (82.76 vs 67.56 Mbit/s, p=0.046). Non-significance is not equivalence.
- Block 1 found no T1 vs T3 difference at uni10; this session finds T3 faster. Do not pool sessions.
- latency includes sender read+hash for QUIC; its size at 250 MiB was not measured.
