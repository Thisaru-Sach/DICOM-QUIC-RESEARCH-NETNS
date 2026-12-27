suppressMessages(library(effsize))
d <- read.csv("results/analysis/window_trials.csv")
stopifnot(nrow(d) == 300, all(d$completed == 1))
for (col in c("latency_ms", "latency_adj_ms")) for (L in c(40, 60)) {
  s <- d[d$loss == L, ]
  x <- split(s[[col]], s$config)
  cat("\n=====", col, " loss", L, "=====\n")
  print(kruskal.test(x))
  r <- do.call(rbind, combn(names(x), 2, function(p) data.frame(a = p[1], b = p[2],
    p = wilcox.test(x[[p[1]]], x[[p[2]]], exact = FALSE)$p.value,
    delta = unname(cliff.delta(x[[p[1]]], x[[p[2]]])$estimate)), simplify = FALSE))
  r$p_holm <- p.adjust(r$p, "holm")
  write.csv(r, sprintf("results/analysis/window_pairwise_%s_%d.csv", col, L), row.names = FALSE)
  print(r, row.names = FALSE, digits = 3)
}
