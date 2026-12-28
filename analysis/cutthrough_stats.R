suppressMessages(library(effsize))
d <- read.csv("results/analysis/cutthrough_trials.csv")
stopifnot(nrow(d) == 180, all(d$completed == 1))
for (C in c("clean", "uni5")) {
  s <- d[d$cond == C, ]
  x <- split(s$latency_ms, s$variant)
  cat("\n=====", C, "=====\n")
  print(kruskal.test(x))
  r <- do.call(rbind, combn(names(x), 2, function(p) data.frame(a = p[1], b = p[2],
    p = wilcox.test(x[[p[1]]], x[[p[2]]], exact = FALSE)$p.value,
    delta = unname(cliff.delta(x[[p[1]]], x[[p[2]]])$estimate)), simplify = FALSE))
  r$p_holm <- p.adjust(r$p, "holm")
  write.csv(r, sprintf("results/analysis/cutthrough_pairwise_%s.csv", C), row.names = FALSE)
  print(r, row.names = FALSE, digits = 3)
}
