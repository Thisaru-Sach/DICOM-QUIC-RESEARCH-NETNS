suppressMessages(library(effsize))
d <- read.csv("results/analysis/blackout_trials.csv"); d <- d[d$status == "ok", ]
x <- split(d$resume_after_end_s, d$config)
print(kruskal.test(x))
r <- do.call(rbind, combn(names(x), 2, function(p) data.frame(a = p[1], b = p[2],
  p = wilcox.test(x[[p[1]]], x[[p[2]]], exact = FALSE)$p.value,
  delta = unname(cliff.delta(x[[p[1]]], x[[p[2]]])$estimate)), simplify = FALSE))
r$p_holm <- p.adjust(r$p, "holm")
write.csv(r, "results/analysis/blackout_pairwise.csv", row.names = FALSE)
print(r, row.names = FALSE, digits = 3)
