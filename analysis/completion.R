library(logistf)
d <- read.csv("results/analysis/trials.csv")
d$done <- as.integer(d$completed)
stopifnot(nrow(d)==1110, sum(d$done==0)==33,
          setequal(unique(d$cond[d$done==0]), c("uni20","loss5")))
for (cnd in c("uni20","loss5")) {
  s <- d[d$cond==cnd, ]
  s$config <- relevel(factor(s$config), ref="T1")
  cat("\n=====", cnd, "=====\n")
  print(table(s$config, s$done))
  m <- logistf(done ~ config, data=s, control=logistf.control(maxit=1000),
               plcontrol=logistpl.control(maxit=1000))
  cat("\n-- Firth logistic regression, odds ratios vs T1 --\n")
  print(data.frame(OR=exp(coef(m)), lo95=exp(m$ci.lower), hi95=exp(m$ci.upper), p=m$prob)[-1, ])
  cat("\n-- Overall config effect (penalised LR test) --\n")
  print(logistftest(m))
  others <- setdiff(levels(s$config), "T1")
  p <- sapply(others, function(g) {
    x <- s[s$config %in% c("T1", g), ]
    fisher.test(table(droplevels(x$config), factor(x$done, levels=0:1)))$p.value
  })
  cat("\n-- Fisher exact vs T1, Holm-adjusted p --\n")
  print(p.adjust(p, "holm"))
}
