suppressMessages(library(effsize))
add_ci <- function(file, x) {
  r <- read.csv(file)
  ci <- t(sapply(seq_len(nrow(r)), function(i) {
    e <- suppressWarnings(cliff.delta(x[[r$a[i]]], x[[r$b[i]]]))
    c(est = unname(e$estimate), lo95 = unname(e$conf.int[1]), hi95 = unname(e$conf.int[2]))
  }))
  stopifnot(all(abs(ci[, "est"] - r$delta) < 1e-9))   # must reproduce the stored delta
  r$lo95 <- ci[, "lo95"]; r$hi95 <- ci[, "hi95"]
  write.csv(r, sub("\\.csv$", "_ci.csv", file), row.names = FALSE)
  cat("\n=====", file, "=====\n")
  print(r[, c("a","b","delta","lo95","hi95","p_holm")], row.names = FALSE, digits = 3)
}
d <- read.csv("results/analysis/blackout_trials.csv"); d <- d[d$status == "ok", ]
add_ci("results/analysis/blackout_pairwise.csv", split(d$resume_after_end_s, d$config))
w <- read.csv("results/analysis/window_trials.csv")
for (col in c("latency_ms", "latency_adj_ms")) for (L in c(40, 60)) {
  s <- w[w$loss == L, ]
  add_ci(sprintf("results/analysis/window_pairwise_%s_%d.csv", col, L), split(s[[col]], s$config))
}
k <- read.csv("results/analysis/cutthrough_trials.csv")
for (C in c("clean", "uni5")) {
  s <- k[k$cond == C, ]
  add_ci(sprintf("results/analysis/cutthrough_pairwise_%s.csv", C), split(s$latency_ms, s$variant))
}
