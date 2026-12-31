# paper_style_tables.R -- renders the replication's tables in the look of Byun & Jeon (2023), FAJ 79(2):
# green title banner, italic Momentum/Nearhigh, true minus signs, same panels / rows / columns / number formats / stars.
# No colour coding, no comparison. Notes are our own wording (the paper's notes are not reproduced).
# Usage (from the Byun_Jeon_2023 folder):  Rscript scripts_support/paper_style_tables.R v5_4   -> results_v5/v5_4/paper_style_tables.html
suppressPackageStartupMessages({ library(data.table); library(moments) })
tag <- { a <- commandArgs(TRUE); if (length(a)) a[1] else "v5_4" }
dir <- file.path("results_v5", tag); rd <- function(f) fread(file.path(dir, f), colClasses = "character", na.strings = c("", "NA"))
MINUS <- "\u2212"; DASH <- "\u2013"; NB <- "\u00a0"
esc <- function(x) { x <- gsub("&", "&amp;", x, fixed = TRUE); x <- gsub("<", "&lt;", x, fixed = TRUE); gsub(">", "&gt;", x, fixed = TRUE) }
# label formatter: escape, italic Momentum/Nearhigh, sub/superscripts, <br> from "|"
fl <- function(x) { x <- esc(x); x <- gsub("(Momentum|Nearhigh)", "<i>\\1</i>", x)
  x <- gsub("Mkt\\[t-11,t\\]", paste0("Mkt<sub>[t", MINUS, "11,t]</sub>"), x); x <- gsub("Mkt\\[t\\+1\\]", "Mkt<sub>t+1</sub>", x)
  x <- gsub("I_January", "I<sub>January</sub>", x, fixed = TRUE); x <- gsub("Mktret2", "Mktret<sup>2</sup>", x, fixed = TRUE); x <- gsub("R2", "R<sup>2</sup>", x, fixed = TRUE)
  x <- gsub("r\\[t-([0-9]+),t-([0-9]+)\\]", paste0("r<sub>[t", MINUS, "\\1,t", MINUS, "\\2]</sub>"), x); x <- gsub("\\|", "<br>", x); x }
nm <- function(x) gsub("^-", MINUS, gsub("^\\(-", paste0("(", MINUS), esc(x)))   # numeric cell: true minus sign
n2 <- function(x, d = 2) ifelse(is.na(x) | x == "", "", sprintf(paste0("%.", d, "f"), as.numeric(x)))
st <- function(x) ifelse(is.na(x), "", x)

# ---- table engine --------------------------------------------------------------------------------------------------------
# row types: H panel (bold) | P panel (plain) | S sub-panel (italic) | HN centred header row | R data row (indented label) | R0 data row | RB bold row
tbl <- function(title, header = NULL, rows, notes = NULL, groups = NULL, cls = "") {
  nc <- if (!is.null(header)) length(header) else { k <- which(vapply(rows, function(z) !is.null(z[["r"]]) || !is.null(z[["r0"]]) || !is.null(z[["hn"]]), TRUE))[1]; length(rows[[k]][[1]]) }
  gh <- if (!is.null(groups)) paste0("<tr class='g'>", paste0(vapply(groups, function(g) paste0("<td colspan='", g[[2]], "' class='", if (g[[1]] == "") "" else "gl", "'>", fl(g[[1]]), "</td>"), ""), collapse = ""), "</tr>") else ""
  th <- if (!is.null(header)) paste0("<tr class='h'>", paste0("<th", c(" class='l'", rep("", nc - 1)), ">", fl(header), "</th>", collapse = ""), "</tr>") else ""
  body <- vapply(rows, function(x) {
    if (!is.null(x[["h"]])) paste0("<tr class='panel'><td colspan='", nc, "'>", fl(x[["h"]]), "</td></tr>")
    else if (!is.null(x[["p"]])) paste0("<tr class='plain'><td colspan='", nc, "'>", fl(x[["p"]]), "</td></tr>")
    else if (!is.null(x[["s"]])) paste0("<tr class='sub'><td colspan='", nc, "'>", fl(x[["s"]]), "</td></tr>")
    else if (!is.null(x[["hn"]])) paste0("<tr class='hn'><td class='l'>", fl(x[["hn"]][1]), "</td>", paste0("<td>", fl(x[["hn"]][-1]), "</td>", collapse = ""), "</tr>")
    else if (!is.null(x[["rb"]])) paste0("<tr class='rb'><td class='l'>", fl(x[["rb"]][1]), "</td>", paste0("<td>", fl(x[["rb"]][-1]), "</td>", collapse = ""), "</tr>")
    else { r <- if (!is.null(x[["r"]])) x[["r"]] else x[["r0"]]; paste0("<tr><td class='l", if (!is.null(x[["r"]])) " in" else "", "'>", fl(r[1]), "</td>", paste0("<td>", nm(r[-1]), "</td>", collapse = ""), "</tr>") }
  }, "")
  paste0("<div class='tab ", cls, "'><div class='ttl'>", fl(title), "</div><table>", gh, th, paste(body, collapse = ""), "</table>",
         if (!is.null(notes)) paste0("<div class='note'><i>Notes:</i> ", paste(esc(notes), collapse = "<br>"), "</div>") else "", "</div>")
}
H <- function(x) list(h = x); P <- function(x) list(p = x); S <- function(x) list(s = x); HN <- function(...) list(hn = c(...)); RB <- function(...) list(rb = c(...))
R <- function(...) list(r = c(...)); R0 <- function(...) list(r0 = c(...)); RR <- function(v) do.call(R, as.list(v)); RR0 <- function(v) do.call(R0, as.list(v))
out <- list()

# ---- Table 1 ---------------------------------------------------------------------------------------------------------------
t1 <- rd("table1_univariate_sort.csv"); hd1 <- c("", "1 (Loser)", 2:9, "10 (Winner)", paste0("10 ", DASH, " 1")); rows <- list()
for (pp in list(c("A. Momentum Decile Portfolio", "A1. Market Rebounds", "A2. Non-Rebounds"), c("B. Nearhigh Decile Portfolio", "B1. Market Rebounds", "B2. Non-Rebounds"))) {
  rows <- c(rows, list(H(pp[1]))); for (p in pp[2:3]) { rows <- c(rows, list(S(p))); for (m in c("MAR", "CAPM", "FF")) rows <- c(rows, list(RR(c(m, unlist(t1[Panel == p & Metric == m, 3:13]))))) } }
out$t1 <- tbl("Table 1.  Return Predictability of Momentum and Nearhigh: Univariate Sort", hd1, rows,
  "Value-weighted decile portfolios held for one month. Market-adjusted (MAR), CAPM-adjusted and Fama-French three-factor (FF) returns, in percent per month, for market-rebound and other months. Statistical significance at 5% and 1% (White standard errors) is shown as * and **.")

# ---- Table 2 ---------------------------------------------------------------------------------------------------------------
t2 <- rd("table2_bivariate_sort.csv"); IND <- paste(rep(NB, 14), collapse = "")
mk <- function(panel, lab) { d <- t2[Panel == panel]; nl <- c("1 (Far)", "2", "3", "4", "5 (Near)"); l <- list(S(lab))
  for (i in seq_len(nrow(d))) l <- c(l, list(RR0(c(paste0(if (i == 1) paste0("Nearhigh", NB, NB) else IND, nl[i]), DASH, n2(unlist(d[i, 2:7])))))); l }
mkB <- function(panel, lab) { d <- t2[Panel == panel]; ml <- c("1 (Loser)", "2", "3", "4", "5 (Winner)"); l <- list(S(lab))
  for (i in seq_len(nrow(d))) l <- c(l, list(RR0(c(paste0(if (i == 1) paste0("Momentum", NB, NB) else IND, ml[i]), DASH, n2(unlist(d[i, c("NH_Q1", "NH_Q2", "NH_Q3", "NH_Q4", "NH_Q5")])), n2(d[["5 - 1"]][i]))))); l }
dashrows <- function(lab) { l <- list(S(lab)); nl <- c("1 (Far)", "2", "3", "4", "5 (Near)"); for (i in 1:5) l <- c(l, list(RR0(c(paste0(if (i == 1) paste0("Nearhigh", NB, NB) else IND, nl[i]), rep(DASH, 7))))); l }
x2f <- file.path(dir, "table2_extras_long.csv"); HAVE2 <- file.exists(x2f)
if (HAVE2) {   # full Table 2 incl. A1/A2 averages, the 'All' column and significance stars (written by replicate_v5.R section 16c)
  x2 <- fread(x2f, colClasses = list(character = c("panel", "col", "stars")), na.strings = c("", "NA")); x2[is.na(stars), stars := ""]
  cell2 <- function(p, r, cname) { z <- x2[panel == p & row == r & col == cname]; if (!nrow(z) || is.na(z$value)) DASH else paste0(sprintf("%.2f", z$value), z$stars) }
  rowsX <- function(p, lab, word, nl, cols) { l <- list(S(lab)); for (i in 1:5) l <- c(l, list(RR0(c(paste0(if (i == 1) paste0(word, NB, NB) else IND, nl[i]), sapply(cols, function(cn) cell2(p, i, cn)))))); l }
  NL <- c("1 (Far)", "2", "3", "4", "5 (Near)"); ML <- c("1 (Loser)", "2", "3", "4", "5 (Winner)"); CC <- c("All", "1", "2", "3", "4", "5", "5-1")
  mk <- function(panel, lab) rowsX(sub("-.*", "", panel), lab, "Nearhigh", NL, CC)
  mkB <- function(panel, lab) rowsX(sub("-.*", "", panel), lab, "Momentum", ML, CC)
  dashrows <- function(lab) rowsX(if (grepl("Momentum", lab)) "A1" else "A2", lab, "Nearhigh", NL, CC) }
rows <- c(list(H("A. Sort on Nearhigh-Momentum")), dashrows("A1. Average Momentum: Market Rebound Months"), dashrows("A2. Average Nearhigh: Market Rebound Months"),
  mk("A3-Reb", "A3. Average Returns: Market Rebound Months"), mk("A4-NonReb", "A4. Average Returns: Non-Rebound Months"),
  list(HN("", "", "", "", "Nearhigh", "", "", ""), HN("", "All", "1 (Far)", 2, 3, 4, "5 (Near)", paste0("5 ", DASH, " 1")), H("B. Sort on Momentum-Nearhigh")),
  mkB("B1-Reb", "B1. Average Returns: Market Rebound Months"), mkB("B2-NonReb", "B2. Average Returns: Non-Rebound Months"))
out$t2 <- tbl("Table 2.  Return Predictability of Momentum and Nearhigh: Bivariate Sort", c("", "All", "1 (Loser)", 2, 3, 4, "5 (Winner)", paste0("5 ", DASH, " 1")), rows,
  c("Monthly market-adjusted returns (percent) of 25 portfolios from sequential quintile sorts. Panel A sorts on Nearhigh first and then Momentum; panel B reverses the order.", if (HAVE2) "Panels A1 and A2 report the average Momentum (%) and Nearhigh (%) of the stocks in each portfolio. 'All' is the portfolio of all stocks in that row's quintile. * and ** denote 5% and 1% significance (White standard errors)." else paste0("A ", DASH, " in a cell means this version's output does not contain that number (the 'All' column, panels A1 and A2, and the significance stars).")),
  groups = list(list("", 1), list("Momentum", 7)), cls = "w8")

# ---- Table 3 ---------------------------------------------------------------------------------------------------------------
t3 <- rd("table3_wmlstar_detail.csv"); hd3 <- c("", "1 (Loser*)", 2:9, "10 (Winner*)", "WML*"); rows <- list()
for (pp in list(c("A. Market Rebound Months", "A. Market Rebounds", "A1. Average Measure", "A2. Average Return"), c("B. Non-Rebound Months", "B. Non-Rebounds", "B1. Average Measure", "B2. Average Return"))) {
  rows <- c(rows, list(H(pp[1]), S(pp[3]))); for (m in c("Nearhigh", "Momentum")) rows <- c(rows, list(RR(c(m, unlist(t3[Panel == pp[2] & Metric == m, 3:13]))))); rows <- c(rows, list(S(pp[4])))
  for (m in c("MAR", "CAPM", "FF")) rows <- c(rows, list(RR(c(m, unlist(t3[Panel == pp[2] & Metric == m, 3:13]))))) }
out$t3 <- tbl("Table 3.  The Nearhigh-Neutral Momentum Portfolio", hd3, rows,
  "Stocks are sorted into Nearhigh quintiles and then into Momentum deciles within each quintile (50 value-weighted portfolios); the five portfolios in the same Momentum decile are equal-weighted. WML* is decile 10* minus decile 1*. Numbers are percentages; * and ** denote 5% and 1% significance (White standard errors).")

# ---- Table 4 (single table, panels A, B, C) -----------------------------------------------------------------------------------
t4 <- fread(file.path(dir, "table4_fama_macbeth.csv"), na.strings = c("", "NA")); t4c <- fread(file.path(dir, "table4_panelC_difference.csv"), na.strings = c("", "NA"))
pan4 <- function(label, models, pn) { d <- t4[Panel == pn]; g <- function(m, v) { x <- d[Model == m & var == v]; if (!nrow(x) || is.na(x$coef_pct)) "" else paste0(sprintf("%.2f", x$coef_pct), st(x$stars)) }; m1 <- function(m, col) d[Model == m][[col]][1]
  list(P(label), HN("", paste0("(", models, ")")), RR0(c("Momentum", sapply(models, g, v = "mom"))), RR0(c("Nearhigh", sapply(models, g, v = "nearhigh"))),
       RR0(c("Controls", sapply(models, function(m) ifelse(m1(m, "controls") %in% c("y", "Y", "TRUE", "yes", "Yes"), "Y", "N")))), RR0(c("N. Obs.", sapply(models, function(m) format(round(m1(m, "avg_N")), big.mark = ",")))),
       RR0(c("Adj. R2 (%)", sapply(models, function(m) sprintf("%.2f", m1(m, "adjR2_pct")))))) }
dC <- function(v) c(paste0(sprintf("%.2f", t4c[var == v]$rebound_minus_non_no_jan), st(t4c[var == v]$stars1)), paste0(sprintf("%.2f", t4c[var == v]$rebound_minus_non_jan_dummy), st(t4c[var == v]$stars2)))
rows <- c(pan4("A. Market Rebound Months", 1:4, "Rebound"), pan4("B. Non-Rebound Months", 5:8, "Non-rebound"),
  list(P("C. Difference"), HN("", paste0("(8)", MINUS, "(4) w/o Jan dummy"), "", paste0("(8)", MINUS, "(4) w/ Jan dummy"), ""), RR0(c("Momentum", dC("mom")[1], "", dC("mom")[2], "")), RR0(c("Nearhigh", dC("nearhigh")[1], "", dC("nearhigh")[2], ""))))
out$t4 <- tbl("Table 4.  Return Predictability of Momentum and Nearhigh: Fama-Macbeth Regression", NULL, rows,
  "Fama-MacBeth average coefficients on Momentum and Nearhigh (percent per standard deviation of the regressor). The monthly coefficients are regressed on a rebound-month dummy and a non-rebound dummy without an intercept. N. Obs. is the average number of stocks per month. Panel C is the difference between models 8 and 4. Numbers are percentages; * and ** denote 5% and 1% significance (White standard errors).", cls = "w4")

# ---- Table 5 (not replicable) -------------------------------------------------------------------------------------------------
rows <- list(HN("", "(1)", "(2)", "(3)", "(4)"), RR0(c("Momentum", rep(DASH, 4))), RR0(c("Nearhigh", rep(DASH, 4))), RR0(c("Controls", c("N", "Y", "N", "Y"))), RR0(c("N. Obs.", rep(DASH, 4))), RR0(c("Adj. R2 (%)", rep(DASH, 4))))
out$t5 <- tbl("Table 5.  Speculative Demands Related to Momentum and Nearhigh", NULL, rows,
  paste0("Not replicated: the paper builds this table from small-trade and order-imbalance measures computed from ISSM (1983", DASH, "1992) and TAQ (1993", DASH, "2001) intraday data, which this project does not have access to."), groups = list(list("", 1), list("A. Small Trades", 2), list("B. Order Imbalance", 2)), cls = "w4")

# ---- Table 6 (single table) --------------------------------------------------------------------------------------------------------
t6 <- fread(file.path(dir, "table6_time_variation.csv"), na.strings = c("", "NA"))
terms <- c("(Intercept)" = "Intercept", Mktret = "Mktret", Mktret2 = "Mktret2", Mktilliq = "Mktilliq", Mktvol = "Mktvol", I_Jan = "I_January", Div = "Div", Yld = "Yld", Term = "Term", Def = "Def")
pan6 <- function(label, strat, off) { d <- t6[Strategy == strat]; rows <- list(P(label), HN("", paste0("(", off + 1:5, ")")))
  for (tm in names(terms)) rows <- c(rows, list(RR0(c(terms[[tm]], sapply(1:5, function(m) { x <- d[Model == off + m & term == tm]; if (!nrow(x) || is.na(x$Estimate)) "" else paste0(sprintf("%.4f", x$Estimate), st(x$Stars)) })))))
  c(rows, list(RR0(c("N. obs.", sapply(1:5, function(m) as.character(d[Model == off + m]$N[1])))), RR0(c("Adj. R2 (%)", sapply(1:5, function(m) sprintf("%.2f", d[Model == off + m]$AdjR2[1])))))) }
out$t6 <- tbl("Table 6.  Time-Variations of WML and WML*", NULL, c(pan6("A. WML", "WML", 0), pan6("B. WML*", "WML*", 5)),
  "Time-series regressions of monthly WML and WML* returns (decimals) on the past-12-month market return (Mktret) and its square, last month's market illiquidity (Mktilliq), the variance of the past 126 days' market return (Mktvol), a January dummy and macro variables (Div, Yld, Term, Def). Model 5 starts in 1986. Our Mktvol is on a different scale from the paper's. * and ** denote 5% and 1% significance (White standard errors).", cls = "w4")

# ---- Table 7 and extension ----------------------------------------------------------------------------------------------------------
t7 <- fread(file.path(dir, "table7_moments.csv"), na.strings = c("", "NA"))
mrow <- function(lab, r) c(lab, sprintf("%.4f", r$Average / 100), sprintf("%.4f", r$Std_Dev / 100), sprintf("%.4f", r$Skew), sprintf("%.4f", r$Kurt), sprintf("%.4f", r$Min / 100), sprintf("%.4f", r$Max / 100), sprintf("%.4f", r$Sharpe))
t7rows <- function(suffix) { rows <- list(); for (pp in list(c("MAR", "A. Market-Adjusted Return"), c("CAPM", "B. CAPM-Adjusted Return"), c("FF", "C. FF-Adjusted Return"))) { rows <- c(rows, list(S(pp[2])))
  for (n in list(c("WML (All CRSP)", "WML"), c("WML*", "WML*"), c("V-WML", "V-WML"))) rows <- c(rows, list(RR(mrow(n[2], t7[Panel == pp[1] & Strategy == paste0(n[1], " [", suffix, "]")])))) }; rows }
hd7 <- c("", "Average", "Std. Dev.", "Skew.", "Kurt.", "Min.", "Max.", "Sharpe")
out$t7 <- tbl("Table 7.  Moments of WML and WML*", hd7, t7rows("In-Sample"), "Moments of the conventional momentum strategy (WML), the Nearhigh-neutral strategy (WML*) and the volatility-managed strategy (V-WML) from January 1930 to March 2022. Returns are monthly decimals; panels use market-adjusted, CAPM-adjusted and FF-adjusted returns.", cls = "w8")
out$t7x <- tbl("Extension (not in the paper): Table 7 out-of-sample, April 2022 to December 2025 (45 months)", hd7, t7rows("OOS"), "Same statistics on the months after the paper's sample period.", cls = "w8")

# ---- Table 8 -------------------------------------------------------------------------------------------------------------------------
t8 <- fread(file.path(dir, "table8_trading_frictions.csv"), na.strings = c("", "NA"))
r8 <- function(p, lab) { x <- t8[Portfolio == p]; R(lab, sprintf("%.4f", x$MktCap), sprintf("%.4f", x$ShareTurnover), sprintf("%.4f", x$Amihud_daily), sprintf("%.4f", x$BASpread), sprintf("%.4f", x$Turnover)) }
out$t8 <- tbl("Table 8.  Trading Frictions of WML and WML*", c("", "Market Cap.|(1B. USD)", "Stock Share|Turnover", "Amihud|Illiquidity", "Bid-Ask|Spread (%)", "Portfolio's|Monthly|Turnover"),
  list(H("A. WML"), r8("Long (Winner)", "Long (Winner)"), r8("Short (Loser)", "Short (Loser)"), H("B. WML*"), r8("Long (Winner*)", "Long (Winner*)"), r8("Short (Loser*)", "Short (Loser*)")),
  c("Median market capitalisation, stock share turnover, Amihud (2002) illiquidity, Abdi-Ranaldo (2017) bid-ask spread and monthly portfolio turnover of the long and short legs.", if (tag %in% c("v5_3", "v5_4", "v5_5")) "In this version Amihud is winsorized at 1%/99%, a choice of this replication that the paper does not state."), cls = "w8")

# ---- Table A1 ----------------------------------------------------------------------------------------------------------------------------
a1 <- fread(file.path(dir, "tableA1_crash_months.csv"), na.strings = c("", "NA")); rows <- list()
dd <- function(s) { m <- match(substr(s, 1, 3), month.abb); sprintf("%s%s%02d", substr(s, 5, 8), DASH, m) }; fm <- function(x) sprintf("%.2f", x)
for (i in seq_len(nrow(a1))) { r <- a1[i]; rows <- c(rows, list(RR0(c(if (r$Date == "Average") "Average" else as.character(i), if (r$Date == "Average") DASH else dd(r$Date), fm(r$WML_pct), fm(r$WML_star_pct), fm(r$WML_capm), fm(r$WML_star_capm), fm(r$WML_ff), fm(r$WML_star_ff))))) }
out$a1 <- tbl("Table A1.  The Nearhigh-Neutral Momentum Strategy: 10 Largest Crash Months", c("Rank", "Date", "WML", "WML*", "WML", "WML*", "WML", "WML*"), rows,
  "Returns of the conventional momentum strategy (WML) and the Nearhigh-neutral strategy (WML*) in the 10 largest crash months. The last row averages the 10 months. Numbers are percentages.", groups = list(list("", 2), list("Excess", 2), list("CAPM", 2), list("FF", 2)), cls = "w8")

# ---- Table A2 ----------------------------------------------------------------------------------------------------------------------------
a2 <- fread(file.path(dir, "tableA2_fm_crash_months.csv"), na.strings = c("", "NA")); rows <- list()
for (i in seq_len(nrow(a2))) { r <- a2[i]; rows <- c(rows, list(RR0(c(r$Rank, sub("-", DASH, r$Date), fm(r$WML_pct), fm(r$Mkt_past12_pct), fm(r$Mkt_t1_pct), paste0(sprintf("%.4f", r$Momentum / 100), st(r$Mom_stars)), paste0(sprintf("%.4f", r$Nearhigh / 100), st(r$NH_stars)))))) }
out$a2 <- tbl("Table A2.  Return Predictability of Momentum and Nearhigh: 10 Largest Crash Months", c("Rank", "Date", "WML", "Mkt[t-11,t]", "Mkt[t+1]", "Momentum", "Nearhigh"), rows,
  "Coefficients on Momentum and Nearhigh from the Fama-MacBeth regression of model 4 in Table 4, in each of the 10 largest crash months. WML is the raw return of the momentum strategy, followed by the past one-year and the contemporaneous market return. * and ** denote 5% and 1% significance.", cls = "w8")

# ---- Table A3 (two panels side by side as in the paper) -------------------------------------------------------------------------------------
a3 <- fread(file.path(dir, "tableA3_fm_robustness.csv"), na.strings = c("", "NA"))
lab3 <- function(v) { v <- sub(" \\(SIC.*$", "", v); v <- sub("^(r\\[t-[0-9]+,t-[0-9]+\\]).*$", "\\1", v); v <- sub(" \\(.*$", "", v); v <- sub(" high$", "", v)
  v <- sub("^EW market.*$", "EW", v); v <- sub("^past ([0-9])-year market$", "\\1-year", v); v <- sub("^([0-9]{4})-([0-9]{4})$", paste0("\\1", DASH, "\\2"), v); v }
cv <- function(d) paste0(sprintf("%.4f", d$Momentum / 100), st(d$Mom_stars)); cn <- function(d) paste0(sprintf("%.4f", d$Nearhigh / 100), st(d$NH_stars))
side <- function(Lp, Rp, Lt, Rt) { L <- a3[Panel == Lp]; Rr <- if (is.null(Rp)) a3[0] else a3[Panel == Rp]; n <- max(nrow(L), nrow(Rr)); rows <- list(RB(Lt, "", "", if (is.null(Rp)) "" else Rt, "", ""))
  for (i in 1:n) rows <- c(rows, list(RR0(c(if (i <= nrow(L)) lab3(L$Variant[i]) else "", if (i <= nrow(L)) cv(L[i]) else "", if (i <= nrow(L)) cn(L[i]) else "", if (i <= nrow(Rr)) lab3(Rr$Variant[i]) else "", if (i <= nrow(Rr)) cv(Rr[i]) else "", if (i <= nrow(Rr)) cn(Rr[i]) else "")))); rows }
rows <- c(side("A. Sub-samples", "B. Sub-periods", "A. Sub-Samples", "B. Sub-Periods"), side("C. Momentum definition", "D. Nearhigh definition", "C. Definitions of Momentum", "D. Definitions of Nearhigh"), side("E. Rebound definition", NULL, "E. Definitions of Market Rebounds", ""))
out$a3 <- tbl("Table A3.  Return Predictability of Momentum and Nearhigh: Robustness Test", c("", "Momentum", "Nearhigh", "", "Momentum", "Nearhigh"), rows,
  c("Fama-MacBeth coefficients on Momentum and Nearhigh from model 4 of Table 4 under alternative samples, sub-periods and definitions (coefficients in decimals). Panel E replaces the rebound definition: equal-weighted market, or the past 2- or 3-year market return. * and ** denote 5% and 1% significance.", if (tag %in% c("v5_2", "v5_3", "v5_4", "v5_5")) "In this version a regression month needs at least 30 stocks (100 in the main tables), a choice of this replication."), cls = "w6")

# ---- Table A4 ---------------------------------------------------------------------------------------------------------------------------
SER <- readRDS(file.path(dir, "series.rds")); g <- SER$grid; yr <- g$ym %/% 12; inW <- g$ym >= 1930 * 12 & g$ym <= 2022 * 12 + 2
mo <- function(x) { x <- x[!is.na(x)]; c(mean(x), sd(x), skewness(x), kurtosis(x), min(x), max(x), mean(x) / sd(x)) }
bcf <- file.path(dir, "tableA4_panelsBC_large_liquid.csv"); bc <- if (file.exists(bcf)) fread(bcf, na.strings = c("", "NA")) else NULL
bcrows <- function(p) { if (is.null(bc)) return(list(RR(c("WML", rep(DASH, 7))), RR(c("WML*", rep(DASH, 7)))))
  lapply(c("WML", "WML*"), function(s) { r <- bc[panel == p & strategy == s]; RR(c(s, sprintf("%.4f", c(r$Average / 100, r$Std_Dev / 100, r$Skew, r$Kurt, r$Min / 100, r$Max / 100, r$Sharpe)))) }) }
rows <- list(H("A. Sub-Periods")); for (pr in list(c(1930, 1949), c(1950, 1969), c(1970, 1989), c(1990, 2009), c(2010, 2022))) { idx <- inW & yr >= pr[1] & yr <= pr[2]
  rows <- c(rows, list(P(paste0(pr[1], DASH, pr[2])), RR(c("WML", sprintf("%.4f", mo(SER$wml[idx])))), RR(c("WML*", sprintf("%.4f", mo(SER$wmls[idx])))))) }
# extension beyond the paper's sample (not in the paper): the last sub-period run to the end of our data, and the post-sample period alone
last_ym <- max(g$ym[!is.na(SER$wml)]); outW <- g$ym > 2022 * 12 + 2 & g$ym <= last_ym; endY <- last_ym %/% 12
rows <- c(rows, list(P(paste0("Extension (not in the paper): 2010", DASH, endY)), RR(c("WML", sprintf("%.4f", mo(SER$wml[(inW | outW) & yr >= 2010])))), RR(c("WML*", sprintf("%.4f", mo(SER$wmls[(inW | outW) & yr >= 2010])))),
  P(paste0("Extension (not in the paper): Apr 2022", DASH, "Dec ", endY)), RR(c("WML", sprintf("%.4f", mo(SER$wml[outW])))), RR(c("WML*", sprintf("%.4f", mo(SER$wmls[outW]))))))
rows <- c(rows, list(H("B. Large Stocks Only")), bcrows("B. Large Stocks Only"), list(H("C. Liquid Stocks Only")), bcrows("C. Liquid Stocks Only"))
out$a4 <- tbl("Table A4.  Moments of WML and WML*", c("", "Average", "Std. Dev.", "Skew.", "Kurt.", "Min.", "Max.", "Sharpe"), rows,
  c("Moments of monthly market-adjusted WML and WML* returns (decimals), January 1930 to March 2022. Panel A: five sub-periods.",
    if (is.null(bc)) paste0("Panels B and C (large stocks only, liquid stocks only) are not available for this version (", DASH, ").") else "Panel B keeps stocks whose formation-month market cap is above the NYSE median; panel C keeps stocks whose formation-month Amihud illiquidity is below the NYSE median. Same WML / WML* construction on the restricted universe (our reading of the paper's description)."), cls = "w8")

css <- paste0("body{font-family:Lato,Calibri,'Segoe UI',Arial,sans-serif;margin:24px 40px;color:#111;background:#fff}h1{font-size:16px;color:#2a7f62}",
 ".tab{margin:30px 0 10px;display:block;max-width:1100px}.ttl{background:#4aa582;color:#fff;font-weight:bold;font-size:16px;padding:7px 10px}",
 "table{border-collapse:collapse;font-size:14px;width:100%;border-bottom:6px solid #4aa582}th,td{padding:1px 8px;text-align:right;white-space:nowrap}th.l,td.l{text-align:left}td.in{padding-left:22px}",
 "tr.h th{border-bottom:2px solid #4aa582;font-weight:normal;padding-top:6px;padding-bottom:3px}tr.g td{text-align:center;padding-top:6px}tr.g td.gl{border-bottom:2px solid #4aa582}",
 "tr.panel td{font-weight:bold;text-align:left;padding-top:5px}tr.plain td{text-align:left;padding-top:5px}tr.sub td{font-style:italic;text-align:left}tr.hn td{text-align:center;padding-top:5px}tr.hn td.l{text-align:left}tr.rb td{font-weight:bold;text-align:left}",
 ".note{font-size:12px;line-height:1.35;margin-top:6px}.w4{max-width:760px}.w6{max-width:900px}.w8{max-width:900px}")
order <- c("t1", "t2", "t3", "t4", "t5", "t6", "t7", "t7x", "t8", "a1", "a2", "a3", "a4")
html <- paste0("<!DOCTYPE html><html><head><meta charset=utf-8><title>Replication tables in the paper's format (", tag, ")</title><style>", css, "</style></head><body><h1>Byun &amp; Jeon (2023), Momentum Crashes and the 52-Week High: replication tables in the paper's layout (", tag, ")</h1>", paste(unlist(out[order]), collapse = ""), "</body></html>")
writeLines(html, file.path(dir, "paper_style_tables.html")); cat("written", file.path(dir, "paper_style_tables.html"), "\n")
