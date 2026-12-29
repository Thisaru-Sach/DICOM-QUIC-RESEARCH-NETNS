suppressMessages(library(effsize))
d <- read.csv("results/analysis/large_trials.csv")
stopifnot(nrow(d) == 600, all(d$completed == 1))
test <- function(a, b) c(p = wilcox.test(a, b, exact = FALSE)$p.value,
  delta = unname(suppressWarnings(cliff.delta(a, b))$estimate))
all <- NULL
for (S in c("small", "medium")) for (C in c("uni5", "uni10")) {
  s <- d[d$size == S & d$cond == C, ]
  x <- split(s$latency_ms, s$config)
  cat("\n=====", S, C, " Kruskal-Wallis p =", signif(kruskal.test(x)$p.value, 3), "=====\n")
  r <- do.call(rbind, combn(names(x), 2, function(k) data.frame(size = S, cond = C, a = k[1], b = k[2],
    t(test(x[[k[1]]], x[[k[2]]]))), simplify = FALSE))
  r$p_holm <- p.adjust(r$p, "holm")
  print(r[, -(1:2)], row.names = FALSE, digits = 3)
  all <- rbind(all, r)
}
write.csv(all, "results/analysis/large_pairwise.csv", row.names = FALSE)
cat("\n===== goodput, 50 MiB (a) vs 250 MiB (b) =====\n")
g <- do.call(rbind, lapply(split(d, list(d$config, d$cond)), function(s) data.frame(
  config = s$config[1], cond = s$cond[1],
  t(test(s$goodput_mbps[s$size == "small"], s$goodput_mbps[s$size == "medium"])))))
g$p_holm <- p.adjust(g$p, "holm")
write.csv(g, "results/analysis/large_size_goodput.csv", row.names = FALSE)
print(g, row.names = FALSE, digits = 3)
