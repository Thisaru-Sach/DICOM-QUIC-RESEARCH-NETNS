d <- read.csv("results/analysis/trials.csv"); g <- read.csv("results/analysis/goodput.csv")
conds <- c(clean = "Clean link", uni5 = "Uniform loss 5%", uni10 = "Uniform loss 10%", uni20 = "Uniform loss 20%", loss5 = "Bursty loss 5%")
cfg <- c("T1", "T2", "T3", sprintf("T4 RS(%s)", c("4,4", "5,4", "6,4", "8,4", "9,6")))
png("results/analysis/fig_latency.png", width = 3000, height = 3600, res = 300)
par(mfrow = c(3, 2), mar = c(6.5, 4.5, 2.5, 0.5))
for (k in names(conds)) {
  s <- d[d$cond == k & d$completed, ]
  boxplot(s$latency_ms / 1000 ~ factor(s$config, cfg), log = "y", las = 2, xlab = "",
          ylab = "Latency (s, log scale)", main = conds[k])
}
invisible(dev.off())
png("results/analysis/fig_goodput.png", width = 3000, height = 3600, res = 300)
par(mfrow = c(3, 2), mar = c(6.5, 4.5, 2.5, 0.5))
for (k in names(conds)) {
  s <- g[g$cond == k, ]; s <- s[order(s$overhead_pct, s$rs_n), ]
  barplot(s$mbit, names.arg = sprintf("RS(%d,%d) +%.0f%%", s$rs_n, s$rs_k, s$overhead_pct), las = 2,
          ylab = "Median goodput (Mbit/s)", main = conds[k])
}
invisible(dev.off())
