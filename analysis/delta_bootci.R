set.seed(2026); B <- 10000
dl <- function(x, y) mean(sign(outer(x, y, "-")))
rd <- function(f) read.csv(file.path("results/analysis", f))
run <- function(file, groups) {
  r <- rd(file)
  res <- t(sapply(seq_len(nrow(r)), function(i) {
    g <- groups(r[i, ]); a <- g[[1]]; b <- g[[2]]
    stopifnot(length(a) >= 2, length(b) >= 2, !anyNA(c(a, b)))
    bs <- replicate(B, dl(sample(a, replace = TRUE), sample(b, replace = TRUE)))
    c(dl(a, b), quantile(bs, c(.025, .975), names = FALSE))
  }))
  stopifnot(all(abs(res[, 1] - r$delta) < 1e-9))
  r$lo95 <- res[, 2]; r$hi95 <- res[, 3]
  write.csv(r, file.path("results/analysis", sub("\\.csv$", "_bootci.csv", file)), row.names = FALSE)
  odd <- r[(r$lo95 > 0 | r$hi95 < 0) != (r$p_holm < 0.05), ]
  cat("\n==", file, ":", nrow(r), "comparisons; CI and Holm p disagree in", nrow(odd), "==\n")
  if (nrow(odd)) print(odd[, intersect(c("size","cond","a","b","delta","lo95","hi95","p_holm"), names(odd))], row.names = FALSE, digits = 3)
}
m <- rd("trials.csv")
for (col in c("latency_ms", "latency_adj_ms")) {
  y <- ifelse(m$completed, m[[col]], 1200000)
  run(sprintf("pairwise_%s.csv", col), function(w)
    list(y[m$cond == w$cond & m$config == w$a], y[m$cond == w$cond & m$config == w$b]))
}
l <- rd("large_trials.csv")
run("large_pairwise.csv", function(w) { s <- l[l$size == w$size & l$cond == w$cond, ]
  list(s$latency_ms[s$config == w$a], s$latency_ms[s$config == w$b]) })
d <- rd("blackout_trials.csv"); d <- d[d$status == "ok", ]
run("blackout_pairwise.csv", function(w) list(d$resume_after_end_s[d$config == w$a], d$resume_after_end_s[d$config == w$b]))
wn <- rd("window_trials.csv")
for (col in c("latency_ms", "latency_adj_ms")) for (L in c(40, 60)) {
  s <- wn[wn$loss == L, ]
  run(sprintf("window_pairwise_%s_%d.csv", col, L), function(w) list(s[[col]][s$config == w$a], s[[col]][s$config == w$b]))
}
k <- rd("cutthrough_trials.csv")
for (C in c("clean", "uni5")) {
  s <- k[k$cond == C, ]
  run(sprintf("cutthrough_pairwise_%s.csv", C), function(w) list(s$latency_ms[s$variant == w$a], s$latency_ms[s$variant == w$b]))
}
