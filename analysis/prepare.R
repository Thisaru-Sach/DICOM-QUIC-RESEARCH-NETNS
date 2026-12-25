# prepare.R: one row per trial from the batches in driver_done.csv
OFFSET_MS <- 208.7   # sender read+SHA-256, 50 MB, inside the QUIC timer only
ts <- function(x) as.numeric(as.POSIXct(sub("\\+00:00$", "", x), format = "%Y-%m-%dT%H:%M:%OS", tz = "UTC"))
done <- read.csv("results/raw/driver_done.csv")
tr <- do.call(rbind, lapply(seq_len(nrow(done)), function(i) {
  t <- read.csv(done$trial_log[i])
  t$cond <- done$cond[i]; t$round <- done$round[i]; t$seed <- done$seed_s[i]; t }))
cols <- c("timestamp", "tier", "rs_n", "rs_k", "latency_ms", "completion", "sha256_match")
rx <- rbind(read.csv("results/raw/tcp_results.csv")[cols], read.csv("results/raw/quic_results.csv")[cols])
rx$t <- ts(rx$timestamp); start <- ts(tr$utc_start); end <- ts(tr$utc_end)
hit <- sapply(seq_len(nrow(tr)), function(i) {
  k <- which(rx$tier == tr$tier[i] & rx$rs_n == tr$rs_n[i] & rx$rs_k == tr$rs_k[i] &
             rx$t >= start[i] & rx$t <= end[i] + 1.5)
  if (length(k) > 1) stop("ambiguous match, trial row ", i)
  if (length(k) == 1) k else NA_integer_ })
stopifnot(!anyDuplicated(hit[!is.na(hit)]))
tr$completed <- !is.na(hit) & rx$completion[hit] %in% 1 & rx$sha256_match[hit] %in% 1
tr$latency_ms <- ifelse(tr$completed, rx$latency_ms[hit], NA)
tr$latency_adj_ms <- tr$latency_ms - ifelse(tr$tier > 1, OFFSET_MS, 0)
tr$config <- ifelse(tr$tier == 4, sprintf("T4 RS(%d,%d)", tr$rs_n, tr$rs_k), paste0("T", tr$tier))
dir.create("results/analysis", showWarnings = FALSE)
write.csv(tr, "results/analysis/trials.csv", row.names = FALSE)
s <- do.call(rbind, lapply(split(tr, list(tr$config, tr$cond), drop = TRUE), function(d) {
  x <- ifelse(d$completed, d$latency_ms / 1000, Inf)
  data.frame(cond = d$cond[1], config = d$config[1], n = nrow(d), ok = sum(d$completed),
             median_s = round(median(x), 2), p95_s = round(unname(quantile(x, 0.95, type = 1)), 2)) }))
write.csv(s, "results/analysis/summary.csv", row.names = FALSE)
print(s, row.names = FALSE)
cat("trials", nrow(tr), " completed", sum(tr$completed), " sender ok", sum(tr$ok),
    " disagreements", sum(tr$completed != (tr$ok == 1)), "\n")
