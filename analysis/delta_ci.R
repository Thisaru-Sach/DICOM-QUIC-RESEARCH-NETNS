suppressMessages(library(effsize))
add_ci <- function(file, get) {
  r <- read.csv(file)
  ci <- t(sapply(seq_len(nrow(r)), function(i) {
    v <- get(r[i, ])
    e <- suppressWarnings(cliff.delta(v[[1]], v[[2]]))
    c(est = unname(e$estimate), lo95 = unname(e$conf.int[1]), hi95 = unname(e$conf.int[2]))
  }))
  stopifnot(all(abs(ci[, "est"] - r$delta) < 1e-9))   # must reproduce the stored delta
  r$lo95 <- ci[, "lo95"]; r$hi95 <- ci[, "hi95"]
  write.csv(r, sub("\\.csv$", "_ci.csv", file), row.names = FALSE)
  cat("\n=====", file, nrow(r), "comparisons =====\n")
  print(r[, intersect(c("size","cond","a","b","delta","lo95","hi95","p_holm"), names(r))],
        row.names = FALSE, digits = 3)
}
m <- read.csv("results/analysis/trials.csv")
m$y <- ifelse(m$completed, m$latency_ms, 1200000)
add_ci("results/analysis/pairwise_latency_ms.csv", function(w)
  list(m$y[m$cond == w$cond & m$config == w$a], m$y[m$cond == w$cond & m$config == w$b]))
l <- read.csv("results/analysis/large_trials.csv")
add_ci("results/analysis/large_pairwise.csv", function(w) {
  s <- l[l$size == w$size & l$cond == w$cond, ]
  list(s$latency_ms[s$config == w$a], s$latency_ms[s$config == w$b])
})
