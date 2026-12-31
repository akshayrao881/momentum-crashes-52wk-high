# paper_style_figures.R -- Figures 1, 2 and 3 of Byun & Jeon (2023) from the replication output, in the paper's style
# (black lines on white, green title banner). Needs results_v5/<tag>/series.rds (Figure 2) and, written by scripts/replicate_v5.R section 16c,
# figure1_data_near_minus_far.csv (Figure 1) and figure3_daily_drawdowns.csv (Figure 3).
# Usage (from Byun_Jeon_2023):  Rscript scripts_support/paper_style_figures.R v5_4  -> results_v5/v5_4/figure{1,2,3}*.png and paper_style_figures.html
suppressPackageStartupMessages(library(data.table))
tag <- { a <- commandArgs(TRUE); if (length(a)) a[1] else "v5_4" }; dir <- file.path("results_v5", tag)
MINUS <- "\u2212"
ylab_pct <- function(v) gsub("-", MINUS, paste0(v, "%"))
png_ <- function(f, w, h) png(file.path(dir, f), width = w, height = h, res = 130, type = "cairo")
par_ <- function() par(family = "serif", mar = c(4.2, 4.8, 1, 1), las = 1, cex.axis = 0.85)

# ---- Figure 1: average cumulative return of near-minus-far after market rebounds (k = 1..12 months) -----------------------------------------
f1 <- file.path(dir, "figure1_data_near_minus_far.csv")
if (file.exists(f1)) { d <- fread(f1); png_("figure1_near_minus_far.png", 1000, 560); par_()
  plot(NA, xlim = c(0.6, 12.4), ylim = c(-12, 2), xaxt = "n", yaxt = "n", xlab = "", ylab = "", bty = "o")
  abline(h = 0); lines(d$k, d$mean_pct, lwd = 2.5); arrows(d$k, d$lo, d$k, d$hi, angle = 90, code = 3, length = 0.05, lwd = 1.2)
  axis(1, at = 1:12); axis(2, at = seq(-12, 2, 2), labels = ylab_pct(seq(-12, 2, 2))); dev.off() }

# ---- Figure 2: cumulative return of WML, WML*, V-WML (monthly, log scale). Paper window to March 2022, and an extended version to the end of our data -----------------------
S <- readRDS(file.path(dir, "series.rds")); g <- S$grid; ENDM <- 2022 * 12 + 2
fig2 <- function(file, ext) { keep <- g$ym >= 1930 * 12 & (ext | g$ym <= ENDM) & !is.na(S$wml); lastm <- max(g$ym[keep]); xmax <- 1930 + (lastm - 1930 * 12) / 12 + 0.3
  dt <- 1930 + (g$ym[keep] - 1930 * 12) / 12; cm <- function(x) cumprod(1 + ifelse(is.na(x[keep]), 0, x[keep]))
  png_(file, 1000, 620); par_(); par(mar = c(5.2, 5.6, 1, 1))
  plot(NA, xlim = c(1930, xmax), ylim = c(0.1, 1e7), log = "y", xaxt = "n", yaxt = "n", xlab = "", ylab = "", bty = "o")
  lines(dt, cm(S$wml), lwd = 2.2, lty = 1); lines(dt, cm(S$wmls), lwd = 2.2, lty = 2); lines(dt, cm(S$vwml), lwd = 2.2, lty = 3)
  if (ext) { abline(v = 2022 + 2 / 12, col = "grey40", lty = 4); text(2022 + 2 / 12, 0.15, "paper sample ends Mar 2022", pos = 2, cex = 0.7, col = "grey30") }
  axis(2, at = 10^(-1:7), labels = sprintf("1.E%+d", -1:7), las = 1)
  xs <- seq(1930, if (ext) 2025 else 2020, 5); axis(1, at = xs, labels = FALSE); text(xs, 10^(-1.45), labels = xs, srt = 45, adj = 1, xpd = TRUE, cex = 0.85)
  legend("bottom", horiz = TRUE, bty = "n", legend = c("WML", "WML*", "V-WML"), lty = c(1, 2, 3), lwd = 2.2, inset = -0.19, xpd = TRUE); dev.off() }
fig2("figure2_cumulative_returns.png", FALSE); fig2("figure2_cumulative_returns_extended.png", TRUE)

# ---- Figure 3: daily drawdowns of WML, WML*, V-WML (paper window and extended) --------------------------------------------------------------------------------------------
f3 <- file.path(dir, "figure3_daily_drawdowns.csv")
fig3 <- function(D, file, ext) { D <- if (ext) D else D[date <= as.Date("2022-03-31")]; xe <- if (ext) as.Date("2025-12-31") else as.Date("2022-03-31")
  png_(file, 900, 1500); par(mfrow = c(3, 1), family = "serif", las = 1, cex.axis = 0.85, oma = c(0, 0, 0, 0))
  for (nm in list(c("dd_wml", "WML"), c("dd_wmls", "WML*"), c("dd_vwml", "V-WML"))) { par(mar = c(5.5, 4.8, 1.2, 1))
    plot(D$date, 100 * D[[nm[1]]], type = "l", lwd = 0.8, xlim = c(as.Date("1930-01-01"), xe), ylim = c(-100, 0), xaxt = "n", yaxt = "n", xlab = "", ylab = "", bty = "o")
    if (ext) abline(v = as.Date("2022-03-31"), col = "grey40", lty = 4)
    axis(2, at = seq(0, -100, -10), labels = ylab_pct(seq(0, -100, -10)), cex.axis = 0.8); xs <- as.Date(paste0(seq(1930, if (ext) 2025 else 2020, 5), "-01-01")); axis(1, at = xs, labels = FALSE)
    text(xs, par("usr")[3] - 6, labels = format(xs, "%Y"), srt = 45, adj = 1, xpd = TRUE, cex = 0.8); legend("bottom", legend = nm[2], lty = 1, lwd = 1.2, bty = "n", inset = -0.34, xpd = TRUE) }
  dev.off() }
if (file.exists(f3)) { D <- fread(f3); D[, date := as.Date(date)]; fig3(D, "figure3_daily_drawdowns.png", FALSE); fig3(D, "figure3_daily_drawdowns_extended.png", TRUE) }

# ---- HTML page with the paper's green banners ---------------------------------------------------------------------------------------------------------
img <- function(f) if (file.exists(file.path(dir, f))) paste0("<img src='", f, "' style='max-width:100%'>") else "<p><i>not available for this version</i></p>"
card <- function(title, f, note) paste0("<div class='tab'><div class='ttl'>", title, "</div>", img(f), "<div class='note'><i>Notes:</i> ", note, "</div></div>")
css <- "body{font-family:Lato,Calibri,'Segoe UI',Arial,sans-serif;margin:24px 40px}h1{font-size:16px;color:#2a7f62}.tab{margin:30px 0;max-width:1000px}.ttl{background:#4aa582;color:#fff;font-weight:bold;font-size:16px;padding:7px 10px;margin-bottom:6px}.note{font-size:12px;line-height:1.35;margin-top:6px;border-top:4px solid #4aa582;padding-top:4px}"
html <- paste0("<!DOCTYPE html><html><head><meta charset=utf-8><title>Figures (", tag, ")</title><style>", css, "</style></head><body><h1>Byun &amp; Jeon (2023): replication figures in the paper's style (", tag, ")</h1>",
  card("Figure 1.  Long-Run Average Cumulative Return of Near Minus Far Portfolio after Market Rebounds", "figure1_near_minus_far.png", "Average cumulative return (value-weighted Nearhigh decile 10 minus decile 1) up to 12 months after formation, for formation months followed by a market rebound; stocks held buy-and-hold for 12 months. Error bars: 95% confidence interval."),
  card("Figure 2.  Cumulative Return of WML and WML*", "figure2_cumulative_returns.png", "Cumulative monthly returns of the conventional momentum strategy (WML, solid), the Nearhigh-neutral strategy (WML*, dashed) and the volatility-managed strategy (V-WML, dotted), January 1930 to March 2022, log scale."),
  card("Figure 2 (extended, not in the paper).  Cumulative Return of WML, WML* and V-WML to December 2025", "figure2_cumulative_returns_extended.png", "Same as Figure 2 with the months after the paper sample (April 2022 to December 2025) added; the dashed vertical line marks the end of the paper sample."),
  card("Figure 3.  Daily Drawdowns of WML and WML*", "figure3_daily_drawdowns.png", "Daily drawdowns (loss from the previous peak of the cumulative return) of WML, WML* and V-WML, January 1930 to March 2022. Daily returns use the monthly formation portfolios held with formation-date value weights."),
  card("Figure 3 (extended, not in the paper).  Daily Drawdowns to December 2025", "figure3_daily_drawdowns_extended.png", "Same as Figure 3 with daily data through December 2025; the dashed vertical line marks the end of the paper sample (March 2022)."), "</body></html>")
writeLines(html, file.path(dir, "paper_style_figures.html")); cat("written figures for", tag, "\n")
