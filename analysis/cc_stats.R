suppressMessages(library(ARTool))
set.seed(2026); B <- 10000
d <- read.csv("results/analysis/cc_trials.csv")
d$variant <- factor(d$variant, levels = c("t1", "t2reno", "t2cubic"))
d$cond <- factor(d$cond, levels = c("uni5", "uni10"))
stopifnot(nrow(d) == 180, all(table(d$variant, d$cond) == 30))
d$z <- qnorm((rank(d$latency_ms) - 3/8) / (nrow(d) + 1/4))
cat("\n== INT ANOVA ==\n"); a <- anova(lm(z ~ variant * cond, d))
a$eta_p <- a$`Sum Sq` / (a$`Sum Sq` + a["Residuals", "Sum Sq"]); print(a)
cat("\n== ART ANOVA ==\n"); print(anova(art(latency_ms ~ variant * cond, data = d)))
dl <- function(x, y) mean(sign(outer(x, y, "-")))
res <- NULL
for (C in levels(d$cond)) {
  x <- split(d$latency_ms[d$cond == C], d$variant[d$cond == C])
  r <- do.call(rbind, combn(names(x), 2, function(k) {
    u <- x[[k[1]]]; v <- x[[k[2]]]
    ci <- quantile(replicate(B, dl(sample(u, replace = TRUE), sample(v, replace = TRUE))), c(.025, .975), names = FALSE)
    data.frame(cond = C, a = k[1], b = k[2], p = wilcox.test(u, v, exact = FALSE)$p.value,
               delta = dl(u, v), lo95 = ci[1], hi95 = ci[2])
  }, simplify = FALSE))
  r$p_holm <- p.adjust(r$p, "holm"); res <- rbind(res, r)
}
write.csv(res, "results/analysis/cc_pairwise_bootci.csv", row.names = FALSE)
cat("\n== Pairwise ==\n"); print(res, row.names = FALSE, digits = 3)
