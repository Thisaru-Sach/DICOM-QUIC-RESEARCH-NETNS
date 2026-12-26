suppressMessages({library(ARTool); library(effsize)})
d <- read.csv("results/analysis/trials.csv")
conds <- c("clean", "uni5", "uni10", "uni20", "loss5")
pairs <- rbind(data.frame(family = "RQ1", a = c("T1", "T1", "T2"), b = c("T2", "T3", "T3")),
  data.frame(family = "RQ2", a = sprintf("T4 RS(%s)", c("5,4", "6,4", "8,4", "9,6")), b = "T4 RS(4,4)"))
run <- function(col) {
  d$y <- ifelse(d$completed, d[[col]], 1200000)   # non-completion = deadline (slowest rank)
  q <- d[d$tier < 4, ]; q$config <- factor(q$config); q$cond <- factor(q$cond, conds)
  cat("\n== ART-ANOVA T1-T3,", col, "==\n"); print(anova(art(y ~ config * cond, data = q)))
  r <- do.call(rbind, lapply(conds, function(k) do.call(rbind, lapply(seq_len(nrow(pairs)), function(i) {
    x <- d$y[d$cond == k & d$config == pairs$a[i]]; z <- d$y[d$cond == k & d$config == pairs$b[i]]
    if (!length(x) || !length(z)) return(NULL)
    data.frame(family = pairs$family[i], cond = k, a = pairs$a[i], b = pairs$b[i],
      med_a_s = median(x) / 1000, med_b_s = median(z) / 1000,
      p = wilcox.test(x, z, exact = FALSE)$p.value, delta = unname(cliff.delta(x, z)$estimate)) }))))
  r$p_holm <- ave(r$p, r$family, FUN = function(p) p.adjust(p, "holm"))
  write.csv(r, sprintf("results/analysis/pairwise_%s.csv", col), row.names = FALSE); r
}
raw <- run("latency_ms"); adj <- run("latency_adj_ms")
cat("\n== Pairwise, raw latency ==\n")
print(format(raw[, -7], digits = 3), row.names = FALSE)
flip <- (raw$p_holm < 0.05) != (adj$p_holm < 0.05)
cat("\nComparisons whose significance changes after adjustment:", sum(flip), "\n")
if (any(flip)) print(adj[flip, ], row.names = FALSE)
t4 <- d[d$tier == 4, ]
t4$mbit <- ifelse(t4$completed, 52429588 * 8 / (t4$latency_ms / 1000) / 1e6, 0)
g <- aggregate(mbit ~ config + rs_n + rs_k + cond, t4, median)
g$overhead_pct <- 100 * (g$rs_n / g$rs_k - 1)
write.csv(g, "results/analysis/goodput.csv", row.names = FALSE)
cat("\n== T4 median goodput (Mbit/s) ==\n"); print(g[, c("cond", "config", "overhead_pct", "mbit")], row.names = FALSE, digits = 3)
