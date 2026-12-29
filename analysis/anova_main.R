library(ARTool)
d <- read.csv("results/analysis/trials.csv")
d <- d[d$cond %in% c("clean","uni5","uni10","loss5"), ]
d$config <- factor(d$config)
d$cond <- factor(d$cond, levels=c("clean","uni5","uni10","loss5"))
stopifnot(nrow(d)==960, all(table(d$config,d$cond)==30), sum(!d$completed)==2,
          max(d$latency_ms[d$completed]) < 1200000, max(d$latency_adj_ms[d$completed]) < 1200000)
for (col in c("latency_ms","latency_adj_ms")) {
  d$y <- ifelse(d$completed, d[[col]], 1200000)   # failures = deadline, tied slowest
  stopifnot(!anyNA(d$y))
  d$z <- qnorm((rank(d$y) - 3/8) / (nrow(d) + 1/4))
  cat("\n=====", col, ": INT + factorial ANOVA (primary) =====\n")
  a <- anova(lm(z ~ config*cond, data=d))
  a$eta_p <- a$`Sum Sq` / (a$`Sum Sq` + a["Residuals","Sum Sq"])
  a["Residuals","eta_p"] <- NA
  print(a)
  cat("\n=====", col, ": ART ANOVA (beside it) =====\n")
  b <- anova(art(y ~ config*cond, data=d))
  b$eta_p <- b$`Sum Sq` / (b$`Sum Sq` + b$`Sum Sq.res`)
  print(b)
}
