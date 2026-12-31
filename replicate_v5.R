# =============================================================================
# replicate_v5.R (= replicate_v4_ciz.R + cumulative versions VER=0..5; VER=0 reproduces v4 'main'; outputs -> results_v5/v5_<VER>/)
#   v5.1 price-based Nearhigh | v5.2 A3 min stocks 30 | v5.3 Table 8 Amihud winsorized | v5.4 Moody's BE only before 1963 | v5.5 Mktilliq from winsorized Amihud
# (original header follows)  replicate_v4_ciz.R -- Byun & Jeon (2023), "Momentum Crashes and the 52-Week High", FAJ 79(2).
# v4: rebuild of replicate_v3.R on CRSP Flat File Format 2.0 (CIZ) data, extended to Dec 2025,
# plus Mktilliq / macro variables (Table 6) and Fama-MacBeth Tables 4, A2, A3.
#   LAST_Y=2024 LAST_M=12 OUT_TAG=recon_2024 RUN_TABLES=1 Rscript replicate_v4_ciz.R   # reconciliation vs v3
#   LAST_Y=2025 LAST_M=12 OUT_TAG=main       RUN_TABLES=1 RUN_FM=1 Rscript replicate_v4_ciz.R
# Does NOT touch replicate_v3.R, FINC671_Complete_v25.Rmd, run.Rmd or results_v3/.  Outputs -> results_v4_ciz/<OUT_TAG>/
# CRSP-derived caches live in results_v4_ciz/cache (never copied outside this folder).
# =============================================================================
suppressPackageStartupMessages({
  library(data.table); library(lubridate); library(sandwich); library(lmtest); library(moments)
})
options(width = 160)
setDTthreads(0)

# ---- 0. CONFIG --------------------------------------------------------------
LAST_Y <- as.integer(Sys.getenv("LAST_Y", "2025")); LAST_M <- as.integer(Sys.getenv("LAST_M", "12"))
VER <- as.integer(Sys.getenv("VER", "5")); OUT_TAG <- paste0("v5_", VER)
F_NH <- VER >= 1; F_A3 <- VER >= 2; F_T8 <- VER >= 3; F_BE <- VER >= 4; F_ILL <- VER >= 5
PAPER_ONLY <- Sys.getenv("PAPER_ONLY") == "1"   # only changes the paper itself specifies: price-based Nearhigh + Moody's book equity before 1963 (no A3 minN 30, no Amihud/Mktilliq winsorizing)
if (PAPER_ONLY) { OUT_TAG <- "v5_paperonly"; F_NH <- TRUE; F_BE <- TRUE; F_A3 <- FALSE; F_T8 <- FALSE; F_ILL <- FALSE }
CFG <- list(
  monthly   = "../Shared_Data/CRSP/stock_monthly_CIZ/s6cbjsbuy1ffd4fh.csv",
  delist    = "../Shared_Data/CRSP/delistings_CIZ/slmj0nmvpvwu2j9f.csv",
  daily     = "../Shared_Data/CRSP/stock_daily_CIZ/zrjvlcjwwpcioves.csv",
  ff_m      = "../Shared_Data/Ken_French_Data_Library/factors_monthly/FF3_MOM.csv",                       # FF3 factors (Mkt-RF, SMB, HML, RF); its MOM column is NOT used (corr 0.05 with UMD)
  ff_d      = "../Shared_Data/Ken_French_Data_Library/factors_daily/FF3_MOM-Daily.csv",
  mom_m     = "../Shared_Data/Ken_French_Data_Library/momentum_monthly/F-F_Momentum_Factor_CSV/F-F_Momentum_Factor.csv",
  rates     = "../Shared_Data/FRED_interest_rates/jjoexlvgryi3yejt.csv",
  cs        = "../Shared_Data/Compustat/annual_fundamentals/lpo0qjfec6h9ocbd.csv",
  link      = "../Shared_Data/CRSP_Compustat_Merged_link/ulrfts25xpmfx5d9.csv",
  dff_be    = "../Shared_Data/Ken_French_Data_Library/historical_book_equity/Historical_BE_Data/DFF_BE_With_Nonindust.txt",
  v3        = "results_v3",
  out       = file.path("results_v5", OUT_TAG),
  cache     = "results_v4_ciz/cache",
  min_price = 5, min_mom_n = 8,
  first_form = c(1926, 12), is_start = c(1930, 1), is_end = c(2022, 3), last_hold = c(LAST_Y, LAST_M),
  shumway = -0.30,
  perf_reasons = c("DELQ", "BKPY", "INSC", "FING", "MTMK", "UNAV"),   # CIZ delreasontype treated as 'performance' (legacy 500, 520-584)
  vwml_target = 0.12, vwml_window = 126L
)
RUN_TABLES <- Sys.getenv("RUN_TABLES") == "1"; RUN_FM <- Sys.getenv("RUN_FM") == "1"
dir.create(CFG$out, showWarnings = FALSE, recursive = TRUE); dir.create(CFG$cache, showWarnings = FALSE, recursive = TRUE)
LOG <- file.path(CFG$out, "sanity_log.txt"); if (file.exists(LOG)) file.remove(LOG)
say <- function(...) { s <- paste0(...); cat(s, "\n"); cat(s, "\n", file = LOG, append = TRUE) }
ymk <- function(y, m) as.integer(y) * 12L + as.integer(m) - 1L
ym2date <- function(ym) as.Date(sprintf("%d-%02d-01", ym %/% 12L, ym %% 12L + 1L)) %m+% months(1) - days(1)
num <- function(x) suppressWarnings(as.numeric(x))
wz <- function(x) { q <- quantile(x, c(0.01, 0.99), na.rm = TRUE, names = FALSE); pmin(pmax(x, q[1]), q[2]) }   # 1/99 winsorization
YM <- list(form0 = ymk(CFG$first_form[1], CFG$first_form[2]), is0 = ymk(CFG$is_start[1], CFG$is_start[2]),
           is1 = ymk(CFG$is_end[1], CFG$is_end[2]), last = ymk(CFG$last_hold[1], CFG$last_hold[2]))
say("replicate_v4_ciz.R started ", format(Sys.time()), " | R ", R.version.string, " | last holding month ", LAST_Y, "-", LAST_M, " | out ", CFG$out)

# ---- 1-4. STAGE 1 (cached): CIZ monthly + delisting + daily -----------------------
KEEP_GAP <- Sys.getenv("KEEP_GAP") == "1"       # KEEP_GAP=1: keep CIZ returns that span a price gap / first month (variant)
NH_PRICE <- F_NH       # NH_PRICE=1: Nearhigh from split-adjusted closing PRICE (paper's definition) instead of the total-return index (variant)
f_s1 <- file.path(CFG$cache, if (NH_PRICE) "stage1_nhprice.rds" else if (KEEP_GAP) "stage1_keepgap.rds" else "stage1.rds"); f_dd <- file.path(CFG$cache, "daily_dd.rds")
if (file.exists(f_s1) && file.exists(f_dd)) {
  s1 <- readRDS(f_s1); base <- s1$base; mk <- s1$mk; divm <- s1$divm; dstat <- s1$dstat; dm_raw <- s1$dm_raw
  say("\n=== loaded cached stage 1 (", format(nrow(base), big.mark = ","), " base stock-months, through ",
      format(ym2date(max(base$ym))), "); delete results_v4_ciz/cache/stage1.rds to rebuild")
} else {
  say("\n=== 1. CRSP CIZ monthly: ", CFG$monthly)
  sel <- c("PERMNO","PrimaryExch","USIncFlg","IssuerType","SecurityType","SecuritySubType","ShareType","SICCD",
           "MthCalDt","MthPrc","MthRet","MthRetx","MthVol","ShrOut","vwretd","ewretd")
  raw <- fread(CFG$monthly, select = sel, colClasses = list(character = c("PrimaryExch","USIncFlg","IssuerType","SecurityType","SecuritySubType","ShareType","SICCD")))
  setnames(raw, c("permno","ex","us","iss","st","sst","sht","siccd","date","prc","ret","retx","vol","shrout","vwretd","ewretd"))
  say("rows: ", format(nrow(raw), big.mark = ","))
  n0 <- nrow(raw); raw <- unique(raw, by = c("permno", "date"))
  say("duplicate PERMNO-month rows removed (identical copies): ", format(n0 - nrow(raw), big.mark = ","))
  raw[, `:=`(ret = num(ret), retx = num(retx), prc = num(prc), vol = num(vol), shrout = num(shrout), siccd = num(siccd))]
  raw[, ym := year(date) * 12L + month(date) - 1L]
  say("date range: ", format(min(raw$date)), " to ", format(max(raw$date)))
  mk <- unique(raw[, .(ym, vwretd = num(vwretd), ewretd = num(ewretd))]); stopifnot(!anyDuplicated(mk$ym)); setkey(mk, ym)
  # common-stock rule (CIZ analogue of SHRCD 10/11 and EXCHCD 1/2/3)
  raw[, ok := st == "EQTY" & sst == "COM" & sht == "NS" & us == "Y" & iss %in% c("ACOR", "CORP") & ex %in% c("N", "A", "Q")]
  # DATA FIX: CIZ re-labels the FINAL (delisting-month) row of most delisted stocks as unclassified (PrimaryExch 'X', SecurityType 'N/A').
  # A plain row filter would drop those delisting-month returns for ~75% of delisted common stocks, so inherit the previous month's classification.
  setorder(raw, permno, ym)
  raw[, unc := ex == "X" & st == "N/A"]
  raw[, `:=`(ok_prev = shift(ok, 1L, fill = FALSE), ex_prev = shift(ex, 1L)), by = permno]
  raw[, rescued := !ok & unc & ok_prev]
  say("final-month rows rescued by inheriting previous-month classification: ", format(sum(raw$rescued), big.mark = ","),
      " | rows passing the row-level filter: ", format(sum(raw$ok), big.mark = ","))
  raw[rescued == TRUE, `:=`(ok = TRUE, ex = ex_prev)]
  m <- raw[ok == TRUE]; rm(raw); invisible(gc())
  m[, exch := fcase(ex == "N", 1L, ex == "A", 2L, ex == "Q", 3L)]
  say("common-stock stock-months: ", format(nrow(m), big.mark = ","), " | PERMNOs: ", format(uniqueN(m$permno), big.mark = ","),
      " | exchange mix: ", paste(names(table(m$exch)), table(m$exch), sep = "=", collapse = " "))
  m[, mktcap := fifelse(!is.na(prc) & prc > 0 & !is.na(shrout) & shrout > 0, prc * shrout * 1000, NA_real_)]   # ShrOut in thousands
  vm <- m[, .(pct = 100 * mean(is.na(vol))), by = .(dec = year(date) %/% 10L * 10L)][order(dec)]
  say("MthVol missing share by decade: ", paste0(vm$dec, "s=", round(vm$pct), "%", collapse = " "))

  # ---- 2. TOTAL RETURN: CIZ MthRet already INCLUDES the delisting return (verified vs legacy RET/DLRET)
  say("\n=== 2. Delisting returns (CIZ)")
  d <- fread(CFG$delist, select = c("permno","delistingdt","delreasontype","delret","delretmisstype","delnextprc"))
  d[, `:=`(delret = num(delret), delnextprc = num(delnextprc), ym = year(delistingdt) * 12L + month(delistingdt) - 1L)]
  d <- unique(d, by = c("permno", "ym"))
  m <- merge(m, d[, .(permno, ym, delistingdt, delreasontype, delret, delretmisstype, delnextprc)], by = c("permno", "ym"), all.x = TRUE)
  setorder(m, permno, ym)
  m[, last_prc := fifelse(!is.na(prc) & prc > 0, prc, shift(prc, 1L)), by = permno]
  m[, has_dl := !is.na(delistingdt)]
  m[, perf_dl := has_dl & delreasontype %in% CFG$perf_reasons]
  # (a) delret present  -> MthRet already contains it (not compounded again)
  # (b) delret missing because of a delisting GAP ('DG') but CRSP gives the next price -> reconstruct delnextprc/last price - 1 and compound onto MthRet
  # (c) delret missing otherwise ('DM','MV','DP'): legacy file carried ~0 for these (median 0) -> leave MthRet; only if MthRet itself is NA and the
  #     delisting is performance-related apply Shumway -30%
  m[, dl_recon := fifelse(has_dl & is.na(delret) & delretmisstype == "DG" & !is.na(delnextprc) & !is.na(last_prc) & last_prc > 0,
                          pmax(delnextprc / last_prc - 1, -1), NA_real_)]
  # SANITY RULE (found in audit): two DG rows carry impossible next prices (permno 10349 Sep 1983: $13.75 -> $20,500; permno 12141 Jul 1985: $8.25 -> $625),
  # giving +136,567% / +7,476% 'returns' that added +9.1pp to the Sep 1983 loser decile.  Reject any reconstruction above +500% (next-largest legitimate one is +82% for prc >= $5).
  n_bad_dg <- sum(m$dl_recon > 5, na.rm = TRUE); m[dl_recon > 5, dl_recon := NA_real_]
  say("DG reconstructions rejected as implausible (> +500%, CRSP next-price data errors; MthRet kept): ", n_bad_dg)
  m[, ret_total := fcase(
        !is.na(dl_recon) & !is.na(ret), (1 + ret) * (1 + dl_recon) - 1,
        !is.na(dl_recon) &  is.na(ret), dl_recon,
        has_dl & is.na(delret) & is.na(dl_recon) & is.na(ret) & perf_dl, CFG$shumway,
        default = ret)]
  m[, ret_alt := fcase(has_dl & is.na(delret) & is.na(dl_recon) & perf_dl & !is.na(ret), (1 + ret) * (1 + CFG$shumway) - 1, default = ret_total)]
  say("delisting rows (common stocks): ", format(sum(m$has_dl), big.mark = ","), " | with CIZ delret: ", sum(m$has_dl & !is.na(m$delret)),
      " | delret missing: ", sum(m$has_dl & is.na(m$delret)), " [DG reconstructed from delnextprc: ", sum(!is.na(m$dl_recon)),
      " | Shumway -30% on missing MthRet & performance reason: ", sum(m$has_dl & is.na(m$delret) & is.na(m$dl_recon) & is.na(m$ret) & m$perf_dl), "]")
  say("performance reasons used: ", paste(CFG$perf_reasons, collapse = ","), " | ablation 'ret_alt' also applies -30% to DM/MV/DP performance delistings with MthRet present: ",
      sum(m$ret_alt != m$ret_total, na.rm = TRUE), " rows")
  # DATA RULE: legacy CRSP RET is missing when the previous month-end price is missing (no consecutive prior month, or prior price NA);
  # CIZ MthRet instead compounds across the gap / starts at the first trade.  Blank those returns (legacy-compatible); KEEP_GAP=1 keeps them.
  m[, `:=`(pym = shift(ym, 1L), pprc = shift(prc, 1L)), by = permno]
  m[, gap := is.na(pym) | ym - pym != 1L | is.na(pprc) | pprc <= 0]
  say("returns spanning a price gap / first month (no valid prior-month price): ", format(sum(m$gap & !is.na(m$ret)), big.mark = ","),
      " of ", format(sum(!is.na(m$ret)), big.mark = ","), " non-missing MthRet | action: ", if (KEEP_GAP) "KEPT (KEEP_GAP=1 variant)" else "set to NA (main)")
  if (!KEEP_GAP) m[gap == TRUE, `:=`(ret = NA_real_, ret_total = NA_real_, ret_alt = NA_real_)]
  # monthly dividend yield of the value-weighted common-stock universe (for Div): VW mean of (MthRet - MthRetx), lagged-cap weights
  m[, `:=`(cap_l = shift(mktcap, 1L), ym_l = shift(ym, 1L)), by = permno]
  m[ym - ym_l != 1L, cap_l := NA_real_]
  divm <- m[!is.na(cap_l) & !is.na(ret) & !is.na(retx), .(divret = sum(cap_l * (ret - retx)) / sum(cap_l)), by = ym]; setkey(divm, ym)
  base <- m[, .(permno, ym, date, exch, siccd, prc, shrout, vol, ret, ret_total, ret_alt, mktcap)]; setkey(base, permno, ym)
  rm(m, d); invisible(gc())

  # ---- 3. MOMENTUM (months t-11 .. t-1, skip t; >= 8 valid)
  say("\n=== 3. Momentum")
  lsum <- numeric(nrow(base)); cnt <- integer(nrow(base)); key_dt <- base[, .(permno, ym)]
  for (k in 1:11) {
    lag_k <- base[, .(permno, ym = ym + k, r = ret_total)]; setkey(lag_k, permno, ym)
    rr <- lag_k[key_dt, on = c("permno", "ym")]$r; ok <- !is.na(rr)
    lsum[ok] <- lsum[ok] + log1p(pmax(rr[ok], -1)); cnt[ok] <- cnt[ok] + 1L
  }
  base[, mom_n := cnt]; base[, mom := fifelse(cnt >= CFG$min_mom_n, exp(lsum) - 1, NA_real_)]
  say("valid momentum stock-months: ", format(sum(!is.na(base$mom)), big.mark = ","))

  # ---- 4. DAILY (CIZ): Nearhigh index, Amihud, max daily return
  say("\n=== 4. CIZ daily file")
  dd <- fread(CFG$daily, select = c("PERMNO","DlyCalDt","DlyRet","DlyPrc","DlyVol"))
  setnames(dd, c("permno","dlycaldt","rawr","dprc","dvol"))
dd[, `:=`(rawr = as.numeric(rawr), dprc = as.numeric(dprc), dvol = as.numeric(dvol))]   # DlyVol is read as integer64: convert (else |ret|/(prc*vol) overflows)
  say("raw daily rows: ", format(nrow(dd), big.mark = ","), " | class(date)=", class(dd$dlycaldt)[1])
  dd <- dd[permno %in% unique(base$permno)]
  n0 <- nrow(dd); dd <- unique(dd, by = c("permno", "dlycaldt")); setkey(dd, permno, dlycaldt)
  say("daily rows for common-stock PERMNOs: ", format(n0, big.mark = ","), " | duplicate PERMNO-dates removed (identical copies): ", format(n0 - nrow(dd), big.mark = ","),
      " | DlyRet NA share: ", sprintf("%.3f%%", 100 * mean(is.na(dd$rawr))))
  dd[, ym := year(dlycaldt) * 12L + month(dlycaldt) - 1L]
  # Amihud (2002) daily illiquidity |ret| / ($ volume), monthly mean (>= 10 valid days); max daily return; both with volume in shares
  dd[, ami_d := fifelse(!is.na(rawr) & !is.na(dvol) & dvol > 0 & !is.na(dprc) & dprc != 0, abs(rawr) / (abs(dprc) * dvol), NA_real_)]
  dstat <- dd[, .(ami = 1e6 * mean(ami_d, na.rm = TRUE), nd_ami = sum(!is.na(ami_d)), maxr = suppressWarnings(max(rawr, na.rm = TRUE)), nd = sum(!is.na(rawr))), by = .(permno, ym)]
  dstat[!is.finite(maxr), maxr := NA_real_]; dstat[nd_ami < 10L, ami := NA_real_]; setkey(dstat, permno, ym)
  if (NH_PRICE) {   # split-adjusted PRICE return: pure price change unless the price jump disagrees with DlyRet by > 20% (split / reverse split), then use DlyRet
    dd[, pa := abs(dprc)]; dd[, ppa := shift(pa, 1L), by = permno]
    dd[, q := pa / ppa / (1 + rawr)]
    dd[, r_nh := fifelse(!is.na(q) & is.finite(q) & abs(q - 1) < 0.2, pa / ppa - 1, fifelse(is.na(rawr), 0, rawr))]
    dd[, r_nh := pmax(fifelse(is.na(r_nh), 0, r_nh), -0.9999)]
    say("NH_PRICE variant: daily rows treated as splits (|q-1| >= 0.2): ", format(sum(!is.na(dd$q) & abs(dd$q - 1) >= 0.2), big.mark = ","))
  }
  dd[, `:=`(r = fifelse(is.na(rawr), 0, pmax(rawr, -0.9999)), ami_d = NULL, dprc = NULL, dvol = NULL)]
  ext <- dd[abs(r) > 5, .(permno, dlycaldt, dlyret = r)]
  fwrite(ext, file.path(CFG$out, "extreme_dlyret_rows_abs_gt5.csv")); say("rows with |dlyret| > 5: ", nrow(ext), " (listed; none altered)")
  if (NH_PRICE) dd[, idx := cumprod(1 + r_nh), by = permno] else dd[, idx := cumprod(1 + r), by = permno]
  dm <- dd[, .(idx_end = idx[.N], idx_max = max(idx)), by = .(permno, ym)]; setkey(dm, permno, ym)
  dm_raw <- copy(dm)
  nh_calc <- function(dm, K) {                                  # nearness to the K-month high (K=12: months t-11..t)
    hi <- dm$idx_max; nwin <- rep(1L, nrow(dm)); dkey <- dm[, .(permno, ym)]
    for (k in 1:(K - 1L)) { x <- dm[, .(permno, ym = ym + k, v = idx_max)]; setkey(x, permno, ym)
      v <- x[dkey, on = c("permno", "ym")]$v; hi <- pmax(hi, v, na.rm = TRUE); nwin <- nwin + as.integer(!is.na(v)) }
    data.table(permno = dm$permno, ym = dm$ym, nearhigh = fifelse(hi > 0, dm$idx_end / hi, NA_real_), nwin = nwin) }
  nh <- nh_calc(dm, 12L)
  say("Nearhigh stock-months: ", format(nrow(nh), big.mark = ","), " | range (", signif(min(nh$nearhigh, na.rm = TRUE), 3), ", ", max(nh$nearhigh, na.rm = TRUE), "]")
  base <- nh[base, on = c("permno", "ym")]; base <- dstat[, .(permno, ym, ami, maxr)][base, on = c("permno", "ym")]; setkey(base, permno, ym)
  saveRDS(dd[, .(permno, dlycaldt, ym, r, rawr)], f_dd, compress = FALSE)
  saveRDS(list(base = base, mk = mk, divm = divm, dstat = dstat, dm_raw = dm_raw), f_s1, compress = FALSE)
  rm(dd, dm, nh); invisible(gc())
}

# legacy cross-check of total returns (common stock-months present in both)
if (file.exists(file.path(CFG$v3, "cache/base.rds"))) {
  b3 <- readRDS(file.path(CFG$v3, "cache/base.rds"))[, .(permno, ym, rt3 = ret_total)]
  x <- merge(base[, .(permno, ym, ret_total)], b3, by = c("permno", "ym"))
  x <- x[!is.na(ret_total) & !is.na(rt3)]
  say("\ncross-check vs v3 (legacy) ret_total on ", format(nrow(x), big.mark = ","), " common stock-months: |diff| < 1e-4: ",
      sprintf("%.2f%%", 100 * mean(abs(x$ret_total - x$rt3) < 1e-4)), " | < 0.01: ", sprintf("%.2f%%", 100 * mean(abs(x$ret_total - x$rt3) < 0.01)),
      " | stock-months only in CIZ base: ", format(nrow(base[!b3, on = c("permno", "ym")]), big.mark = ","),
      " | only in v3: ", format(nrow(b3[!base, on = c("permno", "ym")]), big.mark = ","))
  rm(b3, x)
}

# ---- 5. UNIVERSE (formation month t) ----------------------------------------
say("\n=== 5. Universe")
base[, valid := !is.na(mom) & !is.na(nearhigh) & nwin >= CFG$min_mom_n & !is.na(prc) & prc >= CFG$min_price &
                !is.na(shrout) & shrout > 0 & !is.na(mktcap) & !is.na(ret_total) & ym >= YM$form0 & ym < YM$last]
U <- base[valid == TRUE]
say("valid stock-months (formation Dec 1926 .. ", format(ym2date(YM$last - 1L)), "): ", format(nrow(U), big.mark = ","))
per_month <- U[, .N, by = ym][order(ym)]
avg_paper <- mean(per_month[ym >= YM$is0 - 1L & ym <= YM$is1 - 1L]$N)
say(sprintf("average stocks per month, formation Dec 1929-Feb 2022: %.1f  [paper: 2,222; v3: 2,334.3]", avg_paper))
say(sprintf("average stocks per month, full sample: %.1f | min / max: %d / %d", mean(per_month$N), min(per_month$N), max(per_month$N)))
say(sprintf("Nearhigh == 1: %.2f%% of valid stock-months", 100 * mean(U$nearhigh >= 1 - 1e-12)))
say(sprintf("exchange mix (valid): %s", paste(names(table(U$exch)), round(100 * prop.table(table(U$exch)), 1), sep = "=", collapse = "% ")), "%")
low <- U[nearhigh < 0.01, .(permno, ym, prc, nearhigh)]; fwrite(low, file.path(CFG$out, "low_nearhigh_rows.csv"))
say("valid stock-months with Nearhigh < 0.01: ", nrow(low))

# ---- 6. MARKET REBOUND MONTHS ------------------------------------------------
say("\n=== 6. Market rebound months")
hold <- data.table(ym = YM$form0 + 1L:(YM$last - YM$form0)); hold <- mk[hold, on = "ym"]
past_mkt <- function(v, nm) sapply(seq_len(nrow(hold)), function(i) { idx <- match(hold$ym[i] - nm:1, mk$ym); if (anyNA(idx)) NA_real_ else prod(1 + mk[[v]][idx]) - 1 })
hold[, mkt_past12 := past_mkt("vwretd", 12L)]
hold[, rebound := fifelse(is.na(mkt_past12), NA, vwretd > 0 & mkt_past12 < 0)]
isw <- hold[ym >= YM$is0 & ym <= YM$is1]; n_reb <- sum(isw$rebound, na.rm = TRUE)
say(sprintf("in-sample holding months Jan 1930-Mar 2022: %d | rebound months: %d  [paper: 157 of 1,107]", nrow(isw), n_reb))
chk <- data.table(item = c("avg stocks/month (Jan1930-Mar2022)", "rebound months", "in-sample months"), paper = c(2222, 157, 1107), mine = c(avg_paper, n_reb, nrow(isw)))
chk[, pct_off := 100 * (mine / paper - 1)][, flag := ifelse(abs(pct_off) > 5, "OFF >5%", "ok")]; print(chk); fwrite(chk, file.path(CFG$out, "checkpoints.csv"))
if (!RUN_TABLES) { say("\nStopping after checkpoints (set RUN_TABLES=1 to build tables)."); quit(save = "no") }

# ---- 8. FACTORS AND HOLDING-MONTH GRID ---------------------------------------
say("\n=== 8. Factors + holding-month grid")
read_ff <- function(path, daily = FALSE) {
  x <- fread(path, skip = 5, header = TRUE, fill = TRUE, colClasses = "character"); setnames(x, 1, "date")
  x <- x[grepl(if (daily) "^[0-9]{8}$" else "^[0-9]{6}$", trimws(date))]; for (j in 2:5) set(x, j = j, value = num(x[[j]])); x }
ffm <- read_ff(CFG$ff_m); ffm[, ym := (as.integer(date) %/% 100L) * 12L + as.integer(date) %% 100L - 1L]
ffm[, `:=`(mktrf = `Mkt-RF` / 100, smb = SMB / 100, hml = HML / 100, rf = RF / 100)]; setkey(ffm, ym)
say("monthly FF3 rows: ", nrow(ffm), " | ", format(ym2date(min(ffm$ym))), " to ", format(ym2date(max(ffm$ym))))
ml <- readLines(CFG$mom_m, warn = FALSE); ml <- ml[grepl("^\\s*[0-9]{6}\\s*,", ml)]
momf <- fread(text = ml, header = FALSE, col.names = c("d", "mom")); momf[, `:=`(ym = (as.integer(d) %/% 100L) * 12L + as.integer(d) %% 100L - 1L, mom_kf = mom / 100)]
say("Ken French Mom (monthly, French website file): ", nrow(momf), " months, ", format(ym2date(min(momf$ym))), " to ", format(ym2date(max(momf$ym))))
ffd <- read_ff(CFG$ff_d, daily = TRUE); ffd[, date := as.IDate(as.character(date), format = "%Y%m%d")]
ffd[, `:=`(mktrf = `Mkt-RF` / 100, smb = SMB / 100, hml = HML / 100, rf = RF / 100)]; ffd[, mkt := mktrf + rf]
say("daily FF3 rows: ", nrow(ffd), " | ", format(min(ffd$date)), " to ", format(max(ffd$date)))
setorder(ffd, date); ffd[, v126 := frollapply(mkt, 126L, var)]; ffd[, ym := year(date) * 12L + month(date) - 1L]
mktvol_m <- ffd[, .(v126 = v126[.N]), by = ym]
grid <- data.table(ym = (YM$form0 + 1L):YM$last)
grid <- merge(grid, ffm[, .(ym, mktrf, smb, hml, rf)], by = "ym", all.x = TRUE)
grid <- merge(grid, momf[, .(ym, mom_kf)], by = "ym", all.x = TRUE)
grid <- merge(grid, hold[, .(ym, vwretd, mkt_past12, rebound)], by = "ym", all.x = TRUE)
grid <- merge(grid, mktvol_m[, .(ym = ym + 1L, mktvol = v126)], by = "ym", all.x = TRUE); setkey(grid, ym)
stopifnot(nrow(grid) == YM$last - YM$form0)
say("FF3 missing in grid: ", sum(is.na(grid$mktrf)), " months (must be 0)")
Xc <- as.matrix(grid[, .(mktrf)]); Xf <- as.matrix(grid[, .(mktrf, smb, hml)])
inW <- grid$ym >= YM$is0 & grid$ym <= YM$is1; oosW <- grid$ym > YM$is1
isReb <- inW & grid$rebound %in% TRUE; isNon <- inW & grid$rebound %in% FALSE
say("in-sample months: ", sum(inW), " (rebound ", sum(isReb), ", non-rebound ", sum(isNon), ") | OOS months: ", sum(oosW))

# ---- 9. ADJUSTED RETURNS (rolling past-36-month betas) -----------------------
adj_series <- function(y, X, win = 36L) {
  n <- length(y); out <- rep(NA_real_, n)
  for (t in (win + 1L):n) { w <- (t - win):(t - 1L); yy <- y[w]; XX <- X[w, , drop = FALSE]
    if (anyNA(yy) || anyNA(XX) || is.na(y[t]) || anyNA(X[t, ])) next
    Z <- cbind(1, XX); b <- tryCatch(solve(crossprod(Z), crossprod(Z, yy)), error = function(e) NULL)
    if (!is.null(b)) out[t] <- y[t] - sum(X[t, ] * b[-1]) }
  out }
adj <- function(r, ty) switch(ty, MAR = r - grid$vwretd, CAPM = adj_series(r - grid$rf, Xc), FF = adj_series(r - grid$rf, Xf))
adj_spread <- function(s, ty) switch(ty, MAR = s, CAPM = adj_series(s, Xc), FF = adj_series(s, Xf))
mean_hc0 <- function(v) { v <- v[!is.na(v)]; n <- length(v); if (n < 3) return(c(NA_real_, NA_real_)); m <- mean(v); c(m, m / (sqrt(sum((v - m)^2)) / n)) }
stars <- function(t) ifelse(is.na(t), "", ifelse(abs(t) >= 2.576, "**", ifelse(abs(t) >= 1.96, "*", "")))
fmtc  <- function(m, t) ifelse(is.na(m), NA_character_, paste0(sprintf("%.2f", m), stars(t)))

# ---- 10. PORTFOLIO FORMATION -------------------------------------------------
say("\n=== 10. Portfolios")
bucket <- function(rk, n, k) pmin(as.integer(floor(k * (rk - 1) / n) + 1L), k)
form_ranks <- function(D) {
  D <- copy(D); D[, N := .N, by = ym]
  D[, rk_mom := frank(mom, ties.method = "first"), by = ym]; D[, rk_nh := frank(nearhigh, ties.method = "average"), by = ym]
  D[, `:=`(mom_dec = bucket(rk_mom, N, 10L), mom_q = bucket(rk_mom, N, 5L), nh_dec = bucket(rk_nh, N, 10L), nh_q = bucket(rk_nh, N, 5L))]
  D[, mom_in := bucket(frank(mom, ties.method = "first"), .N, 10L), by = .(ym, nh_q)]
  D[, mom_q_in_nh := bucket(frank(mom, ties.method = "first"), .N, 5L), by = .(ym, nh_q)]
  D[, nh_in_q := bucket(frank(nearhigh, ties.method = "average"), .N, 5L), by = .(ym, mom_q)]
  D }
hr <- base[, .(permno, ym = ym - 1L, hret = ret_total)]; setkey(hr, permno, ym)
attach_hret <- function(D, hr) hr[D, on = c("permno", "ym")]
U <- attach_hret(U, hr)
say("formation stock-months without a holding-month return (dropped): ", format(sum(is.na(U$hret)), big.mark = ","), sprintf(" (%.2f%%)", 100 * mean(is.na(U$hret))))
vwp <- function(D, by) D[!is.na(hret), .(ret = sum(mktcap * hret) / sum(mktcap), n = .N, avg_mom = 100 * mean(mom), avg_nh = 100 * mean(nearhigh)), by = by]
mk_port <- function(D) {
  P <- list(mom = vwp(D, c("ym", "mom_dec")), nh = vwp(D, c("ym", "nh_dec")), p50 = vwp(D, c("ym", "nh_q", "mom_in")),
            p2A = vwp(D, c("ym", "nh_q", "mom_q_in_nh")), p2B = vwp(D, c("ym", "mom_q", "nh_in_q")))
  P$star <- P$p50[, .(ret = mean(ret), avg_mom = mean(avg_mom), avg_nh = mean(avg_nh), nq = .N), by = .(ym, mom_in)]; P }
ser <- function(P, col, lev, v = "ret") { x <- P[get(col) == lev]; x[[v]][match(grid$ym, x$ym + 1L)] }
U <- form_ranks(U); P <- mk_port(U)
S_mom <- lapply(1:10, function(d) ser(P$mom, "mom_dec", d)); S_nh <- lapply(1:10, function(d) ser(P$nh, "nh_dec", d)); S_star <- lapply(1:10, function(d) ser(P$star, "mom_in", d))
wml <- S_mom[[10]] - S_mom[[1]]; wmls <- S_star[[10]] - S_star[[1]]
say(sprintf("WML in-sample: mean %.3f%% sd %.3f%% | WML*: mean %.3f%% sd %.3f%%", 100 * mean(wml[inW], na.rm = TRUE), 100 * sd(wml[inW], na.rm = TRUE),
            100 * mean(wmls[inW], na.rm = TRUE), 100 * sd(wmls[inW], na.rm = TRUE)))

# ---- 11. V-WML ---------------------------------------------------------------
say("\n=== 11. V-WML")
dd <- readRDS(f_dd)
Lw <- U[mom_dec %in% c(1L, 10L), .(permno, ym = ym + 1L, side = fifelse(mom_dec == 10L, 1, -1), w = mktcap)]
dj <- dd[Lw, on = c("permno", "ym"), nomatch = 0L, .(dlycaldt, ym, r, side, w)]
dwml <- dj[, .(wml_d = sum(w[side == 1] * r[side == 1]) / sum(w[side == 1]) - sum(w[side == -1] * r[side == -1]) / sum(w[side == -1])), by = dlycaldt]
setorder(dwml, dlycaldt)
dwml[, `:=`(sd126 = frollapply(wml_d, CFG$vwml_window, sd), ym = year(dlycaldt) * 12L + month(dlycaldt) - 1L)]
sig <- dwml[, .(sd126 = sd126[.N]), by = ym][!is.na(sd126)]
sig[, `:=`(sigma_ann = sd126 * sqrt(252), weight = CFG$vwml_target / (sd126 * sqrt(252)), ym_hold = ym + 1L)]
vwml <- wml * sig$weight[match(grid$ym, sig$ym_hold)]
say(sprintf("V-WML months: %d (in-sample %d, OOS %d) | in-sample sd %.3f%% (paper 4.65%%), mean %.3f%% (paper 1.24%%)",
            sum(!is.na(vwml)), sum(!is.na(vwml[inW])), sum(!is.na(vwml[oosW])), 100 * sd(vwml[inW], na.rm = TRUE), 100 * mean(vwml[inW], na.rm = TRUE)))
rm(dj, Lw, dwml); invisible(gc())

# ---- 12. TABLES 1, 2, 3 -----------------------------------------------------
say("\n=== 12. Tables")
t1_panel <- function(S, pan) {
  rows <- list()
  for (ty in c("MAR", "CAPM", "FF")) {
    A <- lapply(1:10, function(d) 100 * adj(S[[d]], ty)); A[[11]] <- 100 * adj_spread(S[[10]] - S[[1]], ty)
    for (st in 1:2) { flag <- if (st == 1) isReb else isNon
      cells <- sapply(1:11, function(j) { r <- mean_hc0(A[[j]][flag]); fmtc(r[1], r[2]) })
      rows[[length(rows) + 1]] <- as.data.table(c(list(Panel = sprintf("%s%d. %s", pan, st, c("Market Rebounds", "Non-Rebounds")[st]), Metric = ty),
                                                  setNames(as.list(cells), c(paste0("D", 1:10), "10 - 1")), list(Definition = "10 - 1 = decile 10 minus decile 1"))) } }
  rbindlist(rows) }
t1 <- rbindlist(list(t1_panel(S_mom, "A"), t1_panel(S_nh, "B"))); t1 <- t1[order(substr(Panel, 1, 2), match(Metric, c("MAR", "CAPM", "FF")))]
fwrite(t1, file.path(CFG$out, "table1_univariate_sort.csv")); print(t1[, .(Panel, Metric, D1, D10, `10 - 1`)])
mar_state <- function(P, c1, c2, l1, l2, flag) { x <- P[get(c1) == l1 & get(c2) == l2]; y <- 100 * (x$ret[match(grid$ym, x$ym + 1L)] - grid$vwretd); mean(y[flag], na.rm = TRUE) }
t2_rows <- list()
for (st in 1:2) { flag <- if (st == 1) isReb else isNon
  for (a in 1:5) { v <- sapply(1:5, function(b) mar_state(P$p2A, "nh_q", "mom_q_in_nh", a, b, flag))
    t2_rows[[length(t2_rows) + 1]] <- data.table(NH = c("NH Q1 (Far)", paste0("NH Q", 2:4), "NH Q5 (Near)")[a], Q1 = v[1], Q2 = v[2], Q3 = v[3], Q4 = v[4], Q5 = v[5], `5 - 1` = v[5] - v[1],
      Panel = c("A3-Reb", "A4-NonReb")[st], Mom = NA_character_, NH_Q1 = NA_real_, NH_Q2 = NA_real_, NH_Q3 = NA_real_, NH_Q4 = NA_real_, NH_Q5 = NA_real_) } }
for (st in 1:2) { flag <- if (st == 1) isReb else isNon
  for (a in 1:5) { v <- sapply(1:5, function(b) mar_state(P$p2B, "mom_q", "nh_in_q", a, b, flag))
    t2_rows[[length(t2_rows) + 1]] <- data.table(NH = NA_character_, Q1 = NA_real_, Q2 = NA_real_, Q3 = NA_real_, Q4 = NA_real_, Q5 = NA_real_, `5 - 1` = v[5] - v[1],
      Panel = c("B1-Reb", "B2-NonReb")[st], Mom = c("Mom Q1 (Loser)", paste0("Mom Q", 2:4), "Mom Q5 (Winner)")[a], NH_Q1 = v[1], NH_Q2 = v[2], NH_Q3 = v[3], NH_Q4 = v[4], NH_Q5 = v[5]) } }
t2 <- rbindlist(t2_rows); t2[, (c(2:7, 10:14)) := lapply(.SD, round, 2), .SDcols = c(2:7, 10:14)]; fwrite(t2, file.path(CFG$out, "table2_bivariate_sort.csv"))
t3_rows <- list()
for (st in 1:2) { flag <- if (st == 1) isReb else isNon; pl <- c("A. Market Rebounds", "B. Non-Rebounds")[st]
  nh_v <- sapply(1:10, function(d) mean(ser(P$star, "mom_in", d, "avg_nh")[flag], na.rm = TRUE)); mo_v <- sapply(1:10, function(d) mean(ser(P$star, "mom_in", d, "avg_mom")[flag], na.rm = TRUE))
  add_chr <- function(metric, v) t3_rows[[length(t3_rows) + 1]] <<- as.data.table(c(list(Panel = pl, Metric = metric), setNames(as.list(sprintf("%.2f", v)), paste0("D", 1:10)), list(`WML*` = sprintf("%.2f", v[10] - v[1]), Definition = "WML* = D10* minus D1*")))
  add_chr("Nearhigh", nh_v); add_chr("Momentum", mo_v)
  for (ty in c("MAR", "CAPM", "FF")) { A <- lapply(1:10, function(d) 100 * adj(S_star[[d]], ty)); A[[11]] <- 100 * adj_spread(S_star[[10]] - S_star[[1]], ty)
    cells <- sapply(1:11, function(j) { r <- mean_hc0(A[[j]][flag]); fmtc(r[1], r[2]) })
    t3_rows[[length(t3_rows) + 1]] <- as.data.table(c(list(Panel = pl, Metric = ty), setNames(as.list(cells[1:10]), paste0("D", 1:10)), list(`WML*` = cells[11], Definition = "WML* = D10* minus D1*"))) } }
t3 <- rbindlist(t3_rows); fwrite(t3, file.path(CFG$out, "table3_wmlstar_detail.csv")); print(t3[, .(Panel, Metric, D1, D10, `WML*`)])

# ---- rebound summary (NOT the paper's Table 5: that one needs ISSM/TAQ) -------------
reb_row <- function(label, y) { a <- mean_hc0(100 * y[isReb]); b <- mean_hc0(100 * y[isNon])
  data.table(Strategy = label, Reb_avg_pct = round(a[1], 3), Reb_tstat = round(a[2], 2), NoReb_avg_pct = round(b[1], 3), NoReb_tstat = round(b[2], 2), Diff_pct = round(a[1] - b[1], 3)) }
t5 <- rbindlist(list(reb_row("WML All CRSP", wml), reb_row("WML* All CRSP", wmls), reb_row("V-WML All CRSP", vwml), reb_row("Ken French Mom, French website file (reference)", grid$mom_kf)))
fwrite(t5, file.path(CFG$out, "extra_rebound_summary_not_paper_table5.csv")); print(t5)
writeLines("Paper Table 5 (speculative demand: small trades / order imbalance, ISSM+TAQ 1983-2001) NOT replicated: institution has no TAQ (taq_common) or ISSM subscription.",
           file.path(CFG$out, "table5_NOT_REPLICABLE.txt"))

# ---- 13. TABLE 6 (time variation) -------------------------------------------------------
say("\n=== 13. Table 6")
# Mktilliq: VW average of Amihud illiquidity of NYSE+AMEX common stocks in month t-1 (weights: lagged market cap)
ami_src <- base[exch %in% 1:2 & !is.na(ami), .(permno, ym, exch, mktcap, ami)]; if (F_ILL) ami_src[, ami := wz(ami), by = ym]   # v5.5: winsorize Amihud 1/99 within each month
ami_x <- merge(ami_src, base[, .(permno, ym = ym + 1L, cap_l = mktcap)], by = c("permno", "ym"))
mkill <- ami_x[!is.na(cap_l), .(mktilliq = sum(cap_l * ami) / sum(cap_l), n = .N), by = ym]; setkey(mkill, ym)
say("Mktilliq: ", nrow(mkill), " months, first ", format(ym2date(min(mkill$ym))), "; months with < 200 stocks: ", sum(mkill$n < 200))
rt <- fread(CFG$rates); rt[, ym := year(date) * 12L + month(date) - 1L]
mac <- merge(rt[, .(ym, aaa, baa, tb3ms, gs10)], divm[, .(ym, divret)], by = "ym", all = TRUE); setorder(mac, ym)
mac[, Div := frollsum(divret, 12L)]                                 # dividend yield on the VW index = sum of last 12 monthly dividend returns
mac[, `:=`(Yld = tb3ms, Term = gs10 - tb3ms, Def = baa - aaa)]
t6d <- data.table(ym = grid$ym, WML = wml, WML_star_all = wmls, Mktret = grid$mkt_past12, Mktvol = grid$mktvol,
                  Mktilliq = mkill$mktilliq[match(grid$ym - 1L, mkill$ym)], I_Jan = as.numeric(month(ym2date(grid$ym)) == 1L),
                  Div = mac$Div[match(grid$ym - 1L, mac$ym)], Yld = mac$Yld[match(grid$ym - 1L, mac$ym)], Term = mac$Term[match(grid$ym - 1L, mac$ym)], Def = mac$Def[match(grid$ym - 1L, mac$ym)])
t6d[, Mktret2 := Mktret^2]
t6w <- t6d[inW]
run_t6 <- function(y, rhs, label, k, dat = t6w) {
  fm <- lm(as.formula(paste(y, "~", rhs)), data = dat); ct <- unclass(coeftest(fm, vcov = vcovHC(fm, type = "HC0")))
  st <- ifelse(ct[, 4] < 0.01, "**", ifelse(ct[, 4] < 0.05, "*", ""))
  data.frame(Strategy = label, Model = k, term = rownames(ct), Estimate = round(ct[, 1], 4), Stars = st, tstat = round(ct[, 3], 2), N = nrow(fm$model), AdjR2 = round(summary(fm)$adj.r.squared * 100, 2), stringsAsFactors = FALSE) }
t6dm <- t6d[inW & ym >= ymk(1986, 1)]
mods <- list(c("Mktret + Mktret2", ""), c("Mktilliq", ""), c("Mktvol", ""), c("I_Jan", ""), c("Div + Yld + Term + Def", "m5"))
t6 <- rbindlist(lapply(list(list("WML_star_all", "WML*", 5L), list("WML", "WML", 0L)), function(z) rbindlist(lapply(1:5, function(k)
  as.data.table(run_t6(if (z[[1]] == "WML") "WML" else "WML_star_all", mods[[k]][1], z[[2]], k + z[[3]], if (k == 5) t6dm else t6w))))))
t6[, EstStar := paste0(Estimate, Stars)]; setorder(t6, Model); fwrite(t6, file.path(CFG$out, "table6_time_variation.csv")); print(t6[, .(Strategy, Model, term, EstStar, tstat, N, AdjR2)])
say("Table 6 notes: Mktilliq = Amihud x1e6 (shares volume) VW over NYSE+AMEX; Div = 12-month sum of VW (MthRet-MthRetx) of the common-stock universe (approximation to the CRSP VW index yield);",
    " Yld/Term/Def from WRDS FRB H.15 monthly (tb3ms, gs10, baa, aaa), all lagged one month; model 5 from Jan 1986.")

# ---- 14. TABLE 7 -------------------------------------------------------------
mstats <- function(y) { y <- 100 * y[!is.na(y)]; c(Average = mean(y), Std_Dev = sd(y), Skew = skewness(y), Kurt = kurtosis(y), Min = min(y), Max = max(y), Sharpe = mean(y) / sd(y)) }
t7_rows <- list()
for (smp in c("In-Sample", "OOS")) for (ty in c("MAR", "CAPM", "FF")) { w <- if (smp == "In-Sample") inW else oosW
  for (nm in c("WML (All CRSP)", "WML*", "V-WML")) { y <- adj_spread(switch(nm, `WML (All CRSP)` = wml, `WML*` = wmls, `V-WML` = vwml), ty)[w]
    t7_rows[[length(t7_rows) + 1]] <- data.table(Strategy = sprintf("%s [%s]", nm, smp), t(round(mstats(y), 4)), N = sum(!is.na(y)), Panel = ty) } }
t7 <- rbindlist(t7_rows); fwrite(t7, file.path(CFG$out, "table7_moments.csv")); print(t7[Panel == "MAR"])

# ---- TABLE A1 / A4 --------------------------------------------------------------
wi <- which(inW & !is.na(wml)); worst <- wi[order(wml[wi])][1:10]
capm_w <- adj_spread(wml, "CAPM"); capm_s <- adj_spread(wmls, "CAPM"); ff_w <- adj_spread(wml, "FF"); ff_s <- adj_spread(wmls, "FF")
a1 <- data.table(Date = format(ym2date(grid$ym[worst]), "%b %Y"), Mkt_pct = 100 * grid$vwretd[worst], WML_pct = 100 * wml[worst], WML_star_pct = 100 * wmls[worst], VWML_pct = 100 * vwml[worst],
                 WML_capm = 100 * capm_w[worst], WML_star_capm = 100 * capm_s[worst], WML_ff = 100 * ff_w[worst], WML_star_ff = 100 * ff_s[worst])
a1 <- rbind(a1, c(list(Date = "Average"), lapply(a1[, -1], mean, na.rm = TRUE))); a1 <- cbind(a1[, 1], round(a1[, -1], 2))
fwrite(a1, file.path(CFG$out, "tableA1_crash_months.csv")); print(a1[, 1:6])
per <- list(c(1930, 1949), c(1950, 1969), c(1970, 1989), c(1990, 2009), c(2010, 2022))
a4 <- rbindlist(lapply(per, function(p) { w <- grid$ym >= ymk(p[1], 1) & grid$ym <= min(ymk(p[2], 12), YM$is1)
  f <- function(y) { y <- 100 * y[w]; y <- y[!is.na(y)]; c(mean(y), sd(y), mean(y) / sd(y)) }; a <- f(wml); b <- f(wmls); v <- f(vwml)
  data.table(Period = sprintf("%d-%d", p[1], p[2]), N = sum(w), WML_avg = a[1], WML_sd = a[2], WML_sr = a[3], WMLs_avg = b[1], WMLs_sd = b[2], WMLs_sr = b[3], VWML_avg = v[1], VWML_sd = v[2], VWML_sr = v[3]) }))
a4[, (3:11) := lapply(.SD, round, 3), .SDcols = 3:11]; fwrite(a4, file.path(CFG$out, "tableA4_subperiod.csv")); print(a4)
saveRDS(list(grid = grid, wml = wml, wmls = wmls, vwml = vwml, S_mom = S_mom, S_nh = S_nh, S_star = S_star), file.path(CFG$out, "series.rds"))

# ---- 15. TABLE 8 (trading frictions) -----------------------------------------------
say("\n=== 15. Table 8")
rm(dd); invisible(gc())
f_ar <- file.path(CFG$cache, "ar_monthly.rds")
if (file.exists(f_ar)) { arm <- readRDS(f_ar) } else {
  da <- fread(CFG$daily, select = c("PERMNO","DlyCalDt","DlyClose","DlyHigh","DlyLow","DlyRet")); setnames(da, c("permno","dlycaldt","dlyclose","dlyhigh","dlylow","dlyret"))
  da <- da[permno %in% unique(base$permno)]; da <- unique(da, by = c("permno", "dlycaldt")); setkey(da, permno, dlycaldt)
  say("daily rows for spreads: ", format(nrow(da), big.mark = ","))
  pm <- sort(unique(da$permno)); chunks <- split(pm, cut(seq_along(pm), 8, labels = FALSE)); out <- list()
  for (ch in chunks) { d <- da[.(ch)]
    d[, `:=`(hi = abs(dlyhigh), lo = abs(dlylow), cl = abs(dlyclose))]
    d[!(is.finite(hi) & is.finite(lo) & is.finite(cl) & lo > 0 & hi >= lo & cl >= lo & cl <= hi), `:=`(hi = NA_real_, lo = NA_real_, cl = NA_real_)]
    d[, `:=`(c = log(cl), eta = (log(hi) + log(lo)) / 2)]
    d[, `:=`(eta_n = shift(eta, -1L), c_n = shift(c, -1L), ret_n = shift(dlyret, -1L)), by = permno]
    d[, pr := 4 * (c - eta) * (c - eta_n)]
    d[!is.na(ret_n) & abs((c_n - c) - log1p(pmax(ret_n, -0.9999))) > 0.3, pr := NA_real_]
    d[, ym := year(dlycaldt) * 12L + month(dlycaldt) - 1L]
    out[[length(out) + 1]] <- d[, .(s2 = mean(pr, na.rm = TRUE), nd = sum(!is.na(pr))), by = .(permno, ym)][nd >= 10L] }
  arm <- rbindlist(out); arm[, spread := 100 * sqrt(pmax(s2, 0))]; arm <- arm[, .(permno, ym, spread)]; setkey(arm, permno, ym); saveRDS(arm, f_ar); rm(da, d, out); invisible(gc()) }
say("Abdi-Ranaldo stock-months: ", format(nrow(arm), big.mark = ","), " | mean spread ", round(mean(arm$spread), 3), "%")
wz <- function(x) { q <- quantile(x, c(0.01, 0.99), na.rm = TRUE, names = FALSE); pmin(pmax(x, q[1]), q[2]) }
U[, ami_w := if (F_T8) wz(ami) else ami, by = ym]
leg_def <- list(`Long (Winner)` = U[mom_dec == 10L, .(permno, w = mktcap / sum(mktcap)), by = ym], `Short (Loser)` = U[mom_dec == 1L, .(permno, w = mktcap / sum(mktcap)), by = ym],
  `Long (Winner*)` = U[mom_in == 10L, .(permno, w = 0.2 * mktcap / sum(mktcap)), by = .(ym, nh_q)][, .(permno, w = w / sum(w)), by = ym],
  `Short (Loser*)` = U[mom_in == 1L, .(permno, w = 0.2 * mktcap / sum(mktcap)), by = .(ym, nh_q)][, .(permno, w = w / sum(w)), by = ym])
turn_tbl <- function(Lg) { Lg <- merge(Lg, U[, .(permno, ym, hret)], by = c("permno", "ym"))
  a <- Lg[, .(permno, ym = ym + 1L, wd = w * (1 + fifelse(is.na(hret), 0, hret)))][, wd := wd / sum(wd), by = ym]
  j <- merge(a, Lg[, .(permno, ym, w)], by = c("permno", "ym"), all = TRUE); j[is.na(wd), wd := 0][is.na(w), w := 0]; j[, .(turn = 0.5 * sum(abs(w - wd))), by = ym][ym %in% Lg$ym] }
fw0 <- YM$is0 - 1L; fw1 <- YM$is1 - 1L
t8 <- rbindlist(lapply(names(leg_def), function(nm) { Lg <- leg_def[[nm]]
  M <- merge(Lg, U[, .(permno, ym, mktcap, vol, shrout, prc, ret, ami, ami_w)], by = c("permno", "ym")); M <- merge(M, arm, by = c("permno", "ym"), all.x = TRUE)
  mm <- M[ym >= fw0 & ym <= fw1, .(mc = median(mktcap) / 1e9, to = if (all(is.na(vol))) NA_real_ else median(vol / (shrout * 1000), na.rm = TRUE),
        ami_m = { z <- abs(ret) / (prc * vol); z[!is.finite(z)] <- NA; if (all(is.na(z))) NA_real_ else 1e6 * mean(z, na.rm = TRUE) },
        ami_d = if (all(is.na(ami_w))) NA_real_ else mean(ami_w, na.rm = TRUE), ami_d_raw = if (all(is.na(ami))) NA_real_ else mean(ami, na.rm = TRUE), ba = if (all(is.na(spread))) NA_real_ else mean(spread, na.rm = TRUE), nstk = .N), by = ym]
  tt <- turn_tbl(Lg)[ym >= fw0 & ym <= fw1]
  data.table(Portfolio = nm, MktCap = round(mean(mm$mc), 4), ShareTurnover = round(mean(mm$to, na.rm = TRUE), 4), Amihud_monthly_approx = round(mean(mm$ami_m, na.rm = TRUE), 4),
             Amihud_daily = round(mean(mm$ami_d, na.rm = TRUE), 4), Amihud_daily_raw = round(mean(mm$ami_d_raw, na.rm = TRUE), 4), BASpread = round(mean(mm$ba, na.rm = TRUE), 4), Turnover = round(mean(tt$turn), 4), avg_stocks_in_leg = round(mean(mm$nstk), 1),
             months_with_volume = sum(!is.na(mm$to)), months_with_spread = sum(!is.na(mm$ba)), months_total = nrow(mm),
             Note = "Amihud_daily (v4 new) = monthly mean of daily |ret|/$vol x1e6 (>=10 days); Amihud_monthly_approx = v3 style; volume in shares (CIZ); spread = Abdi-Ranaldo; turnover = 0.5*sum|dw|") }))
fwrite(t8, file.path(CFG$out, "table8_trading_frictions.csv")); print(t8[, 1:8])

# ---- 16. ABLATIONS ------------------------------------------------------------
say("\n=== 16. Ablations")
quick <- function(Dv, label) { Dv <- form_ranks(Dv); Dv <- if ("hret" %in% names(Dv)) Dv else attach_hret(Dv, hr); Pq <- mk_port(Dv)
  sm <- lapply(1:10, function(d) ser(Pq$mom, "mom_dec", d)); ss <- lapply(1:10, function(d) ser(Pq$star, "mom_in", d)); w1 <- sm[[10]] - sm[[1]]; w2 <- ss[[10]] - ss[[1]]; g <- function(y, f) 100 * y[f]
  data.table(variant = label, stocks_per_month = round(mean(Dv[, .N, by = ym]$N), 0), WML_mean = mean(g(w1, inW), na.rm = TRUE), WML_sd = sd(g(w1, inW), na.rm = TRUE), WML_skew = skewness(g(w1, inW), na.rm = TRUE),
    WML_sharpe = mean(g(w1, inW), na.rm = TRUE) / sd(g(w1, inW), na.rm = TRUE), WML_min = min(g(w1, inW), na.rm = TRUE), WML_reb = mean(g(w1, isReb), na.rm = TRUE), WML_non = mean(g(w1, isNon), na.rm = TRUE),
    WMLs_mean = mean(g(w2, inW), na.rm = TRUE), WMLs_sd = sd(g(w2, inW), na.rm = TRUE), WMLs_skew = skewness(g(w2, inW), na.rm = TRUE), WMLs_sharpe = mean(g(w2, inW), na.rm = TRUE) / sd(g(w2, inW), na.rm = TRUE),
    WMLs_reb = mean(g(w2, isReb), na.rm = TRUE), WMLs_non = mean(g(w2, isNon), na.rm = TRUE)) }
U0 <- base[valid == TRUE]; ab <- list(quick(copy(U0), "v4 baseline"))
hr_alt <- base[, .(permno, ym = ym - 1L, hret = ret_alt)]; setkey(hr_alt, permno, ym); ab[[2]] <- quick(attach_hret(copy(U0), hr_alt), "Shumway -30% also on DM/MV/DP performance delistings")
hr_raw <- base[, .(permno, ym = ym - 1L, hret = ret)]; setkey(hr_raw, permno, ym); ab[[3]] <- quick(attach_hret(copy(U0), hr_raw), "holding returns = raw MthRet (no DG reconstruction)")
Uall <- base[!is.na(mom) & !is.na(nearhigh) & nwin >= CFG$min_mom_n & !is.na(mktcap) & !is.na(ret_total) & ym >= YM$form0 & ym < YM$last]; ab[[4]] <- quick(Uall, "no $5 price filter")
abl <- rbindlist(ab); abl[, (3:ncol(abl)) := lapply(.SD, round, 3), .SDcols = 3:ncol(abl)]; fwrite(abl, file.path(CFG$out, "ablations.csv")); print(abl)

# ---- 16b. TABLE A4 panels B and C: Large stocks only / Liquid stocks only (added in v5; does not change any other output) -------
# Large = formation-month market cap above the NYSE median; Liquid = formation-month Amihud (monthly, base$ami) below the NYSE median (NYSE = exch 1).
# The paper does not give the exact rule beyond "above / below the NYSE median"; this is our reading. Same WML / WML* construction on the restricted universe.
say("\n=== 16b. Table A4 panels B, C (large / liquid subsets)")
med <- U0[exch == 1L, .(med_cap = median(mktcap, na.rm = TRUE), med_ami = median(ami, na.rm = TRUE)), by = ym]
U0m <- med[U0, on = "ym"]
a4sub <- function(Dv, label) { Dv <- form_ranks(Dv); Dv <- if ("hret" %in% names(Dv)) Dv else attach_hret(Dv, hr); Pq <- mk_port(Dv)
  sm <- lapply(1:10, function(d) ser(Pq$mom, "mom_dec", d)); ss <- lapply(1:10, function(d) ser(Pq$star, "mom_in", d)); w1 <- sm[[10]] - sm[[1]]; w2 <- ss[[10]] - ss[[1]]
  rbind(data.table(panel = label, strategy = "WML", t(mstats(w1[inW])), stocks_per_month = round(mean(Dv[, .N, by = ym]$N), 0)), data.table(panel = label, strategy = "WML*", t(mstats(w2[inW])), stocks_per_month = round(mean(Dv[, .N, by = ym]$N), 0))) }
a4bc <- rbind(a4sub(U0m[mktcap > med_cap], "B. Large Stocks Only"), a4sub(U0m[!is.na(ami) & ami < med_ami], "C. Liquid Stocks Only"))
fwrite(a4bc, file.path(CFG$out, "tableA4_panelsBC_large_liquid.csv")); print(a4bc)

# ---- 16c. FIGURE 1 and FIGURE 3 data (added in v5; no other output changes) --------------------------------------------------------------------
say("\n=== 16c. Figure 1 (near minus far after rebounds) and Figure 3 (daily drawdowns)")
# Figure 1: stocks in Nearhigh decile 10 (near) and 1 (far) at the end of each formation month t whose NEXT month is a market-rebound month (same set as Table 1, panel B1).
# Buy-and-hold cumulative return of each stock over months t+1..t+k (k = 1..12; a missing month, e.g. after a delisting, counts as 0), value-weighted by formation-month market cap.
# NMF_k = near minus far. Mean over rebound formation months; 95% CI from White (HC0) standard errors. (Market adjustment cancels in a long-short spread.)
Fm <- grid$ym[isReb] - 1L
F1 <- U[ym %in% Fm & nh_dec %in% c(1L, 10L), .(permno, ym0 = ym, nh_dec, w = mktcap)]
Lg <- rbindlist(lapply(1:12, function(j) F1[, .(permno, ym0, nh_dec, w, j = j, ym = ym0 + j)]))
rt <- base[, .(permno, ym, rr = ret_total)]; setkey(rt, permno, ym)
Lg <- rt[Lg, on = c("permno", "ym")]; Lg[is.na(rr), rr := 0]; setorder(Lg, permno, ym0, j)
Lg[, cum := cumprod(1 + rr) - 1, by = .(permno, ym0)]
Pj <- Lg[, .(c = sum(w * cum) / sum(w)), by = .(ym0, nh_dec, j)]
Nm <- dcast(Pj, ym0 + j ~ nh_dec, value.var = "c")[, nmf := 100 * (`10` - `1`)]
fig1 <- Nm[, { m <- mean(nmf); se <- sqrt(sum((nmf - m)^2)) / .N; .(mean_pct = m, lo = m - 1.96 * se, hi = m + 1.96 * se, n = .N) }, by = .(k = j)][order(k)]
fwrite(fig1, file.path(CFG$out, "figure1_data_near_minus_far.csv")); print(fig1)
rm(Lg, Pj, Nm, F1, rt); invisible(gc())

# Figure 3: daily returns of WML (decile 10 minus 1), WML* (average over Nearhigh quintiles of momentum-decile-10 minus 1 cells) and V-WML (WML times the monthly volatility-target weight),
# using formation-month value weights held fixed during the holding month. Drawdown = cumulative / running peak - 1, January 1930 - March 2022.
dd2 <- readRDS(f_dd)[!is.na(r), .(permno, ym, dlycaldt, r)]; setkey(dd2, permno, ym)
tag_u <- U[, .(permno, ym = ym + 1L, mom_dec, nh_q, mom_in, w = mktcap)]; setkey(tag_u, permno, ym)
jn <- function(Z) dd2[Z, on = c("permno", "ym"), nomatch = 0L]
Z1 <- jn(tag_u[mom_dec %in% c(1L, 10L)])
d_wml <- Z1[, .(x = sum(w * r) / sum(w)), by = .(dlycaldt, ym, s = mom_dec == 10L)][, .(wml_d = x[s] - x[!s]), by = .(dlycaldt, ym)]; rm(Z1); invisible(gc())
Z2 <- jn(tag_u[mom_in %in% c(1L, 10L)])
d_cell <- Z2[, .(x = sum(w * r) / sum(w)), by = .(dlycaldt, ym, nh_q, s = mom_in == 10L)]; rm(Z2); invisible(gc())
d_star <- d_cell[, .(x = mean(x)), by = .(dlycaldt, ym, s)][, .(wmls_d = x[s] - x[!s]), by = .(dlycaldt, ym)]
DD <- merge(d_wml, d_star, by = c("dlycaldt", "ym"), all = TRUE); setorder(DD, dlycaldt)
DD[, vw := sig$weight[match(ym, sig$ym_hold)]][, vwml_d := wml_d * vw]
DD <- DD[ym >= YM$is0]   # runs past the paper window (to the end of the data); the figure marks March 2022
ddn <- function(x) { x[is.na(x)] <- 0; cm <- cumprod(1 + x); cm / cummax(cm) - 1 }
fig3 <- DD[, .(date = dlycaldt, dd_wml = ddn(wml_d), dd_wmls = ddn(wmls_d), dd_vwml = ddn(vwml_d), oos = ym > YM$is1)]
fwrite(fig3, file.path(CFG$out, "figure3_daily_drawdowns.csv"))
say(sprintf("Figure 3: %d daily obs | min drawdown WML %.1f%% (paper about -77%%), WML* %.1f%% (paper about -50%%), V-WML %.1f%% (paper about -29%%)", nrow(fig3), 100 * min(fig3[oos == FALSE]$dd_wml), 100 * min(fig3[oos == FALSE]$dd_wmls), 100 * min(fig3[oos == FALSE]$dd_vwml)))
rm(dd2, tag_u, d_cell, d_wml, d_star, DD); invisible(gc())

# ---- 16d. TABLE 2 complete: A1/A2 average Momentum / Nearhigh, 'All' column, significance stars (long format; table2_bivariate_sort.csv is unchanged) ------------------
say("\n=== 16d. Table 2 extras")
Pall_nh <- vwp(U, c("ym", "nh_q")); Pall_mom <- vwp(U, c("ym", "mom_q"))
tsv <- function(x, v) { y <- x[[v]][match(grid$ym, x$ym + 1L)]; if (v == "ret") y <- 100 * (y - grid$vwretd); y }
cellst <- function(y, flag, star = TRUE) { r <- mean_hc0(y[flag]); c(val = r[1], st = if (star) stars(r[2]) else "") }
ex <- list(); add <- function(p, r, cn, y, flag, star) { z <- cellst(y, flag, star); ex[[length(ex) + 1]] <<- data.table(panel = p, row = r, col = cn, value = as.numeric(z[1]), stars = z[2]) }
for (p in c("A1", "A2", "A3", "A4")) { flag <- if (p %in% c("A1", "A2", "A3")) isReb else isNon; v <- c(A1 = "avg_mom", A2 = "avg_nh", A3 = "ret", A4 = "ret")[[p]]; star <- v == "ret"
  for (a in 1:5) { add(p, a, "All", tsv(Pall_nh[nh_q == a], v), flag, star)
    ys <- lapply(1:5, function(b) tsv(P$p2A[nh_q == a & mom_q_in_nh == b], v)); for (b in 1:5) add(p, a, as.character(b), ys[[b]], flag, star)
    add(p, a, "5-1", ys[[5]] - ys[[1]], flag, star) } }
for (p in c("B1", "B2")) { flag <- if (p == "B1") isReb else isNon
  for (a in 1:5) { add(p, a, "All", tsv(Pall_mom[mom_q == a], "ret"), flag, TRUE)
    ys <- lapply(1:5, function(b) tsv(P$p2B[mom_q == a & nh_in_q == b], "ret")); for (b in 1:5) add(p, a, as.character(b), ys[[b]], flag, TRUE)
    add(p, a, "5-1", ys[[5]] - ys[[1]], flag, TRUE) } }
t2x <- rbindlist(ex); fwrite(t2x, file.path(CFG$out, "table2_extras_long.csv")); print(t2x[panel %in% c("A1", "A2") & col %in% c("All", "1", "5")][1:12])

if (!RUN_FM) { say("\nDONE (no Fama-MacBeth; set RUN_FM=1) ", format(Sys.time())); quit(save = "no") }

# =============================================================================
# 17. FAMA-MACBETH (Tables 4, A2, A3)
# =============================================================================
say("\n=== 17. Fama-MacBeth inputs")
# 17a. beta (sum of 3 Dimson betas, 6 months of daily data, >=50 obs) and idiosyncratic volatility (FF3 daily residual sd in month t)
f_fm <- file.path(CFG$cache, "fm_daily_stats.rds")
if (file.exists(f_fm)) { bi <- readRDS(f_fm) } else {
  dd <- readRDS(f_dd)[!is.na(rawr)]
  fx <- ffd[, .(dlycaldt = date, m0 = mkt, m1 = shift(mkt, 1L), m2 = shift(mkt, 2L), f1 = mktrf, f2 = smb, f3 = hml, rf)]
  pm <- sort(unique(dd$permno)); chunks <- split(pm, cut(seq_along(pm), 10, labels = FALSE)); out <- list()
  for (ch in chunks) {
    d <- merge(dd[permno %in% ch], fx, by = "dlycaldt"); d <- d[!is.na(m2)]; d[, ye := rawr - rf]
    S <- d[, .(n = .N, sy = sum(rawr), sm0 = sum(m0), sm1 = sum(m1), sm2 = sum(m2),
               m00 = sum(m0 * m0), m01 = sum(m0 * m1), m02 = sum(m0 * m2), m11 = sum(m1 * m1), m12 = sum(m1 * m2), m22 = sum(m2 * m2),
               ym0 = sum(rawr * m0), ym1 = sum(rawr * m1), ym2 = sum(rawr * m2),
               sye = sum(ye), syy = sum(ye * ye), sf1 = sum(f1), sf2 = sum(f2), sf3 = sum(f3),
               f11 = sum(f1 * f1), f12 = sum(f1 * f2), f13 = sum(f1 * f3), f22 = sum(f2 * f2), f23 = sum(f2 * f3), f33 = sum(f3 * f3),
               yf1 = sum(ye * f1), yf2 = sum(ye * f2), yf3 = sum(ye * f3)), by = .(permno, ym)]
    out[[length(out) + 1]] <- S }
  S <- rbindlist(out); setkey(S, permno, ym); rm(dd, out); invisible(gc())
  # ivol: residual sd of ye ~ 1 + f1 + f2 + f3 within month t (>= 15 obs)
  # column order in S (after permno, ym): n(3) sy(4) sm0 sm1 sm2 (5-7) m00 m01 m02 m11 m12 m22 (8-13) ym0 ym1 ym2 (14-16) sye(17) syy(18) sf1 sf2 sf3(19-21) f11 f12 f13 f22 f23 f33(22-27) yf1 yf2 yf3(28-30)
  Sm <- as.matrix(S[, 3:ncol(S)]); colnames(Sm) <- names(S)[3:ncol(S)]
  nS <- nrow(Sm); ivol <- rep(NA_real_, nS)
  for (i in seq_len(nS)) { r <- Sm[i, ]; if (r["n"] < 15) next
    A <- matrix(c(r["n"], r["sf1"], r["sf2"], r["sf3"], r["sf1"], r["f11"], r["f12"], r["f13"], r["sf2"], r["f12"], r["f22"], r["f23"], r["sf3"], r["f13"], r["f23"], r["f33"]), 4, 4)
    b <- c(r["sye"], r["yf1"], r["yf2"], r["yf3"]); sol <- tryCatch(solve(A, b), error = function(e) NULL); if (is.null(sol)) next
    ssr <- r["syy"] - sum(sol * b); if (ssr >= 0) ivol[i] <- sqrt(ssr / (r["n"] - 4)) }
  S[, ivol := ivol]
  # beta: window sums of months t-5..t
  keys <- S[, .(permno, ym)]; W <- copy(S[, c("permno", "ym", "n", "sy", "sm0", "sm1", "sm2", "m00", "m01", "m02", "m11", "m12", "m22", "ym0", "ym1", "ym2"), with = FALSE])
  cols <- setdiff(names(W), c("permno", "ym")); acc <- as.matrix(W[, ..cols]); acc[] <- 0
  for (k in 0:5) { x <- copy(W); x[, ym := ym + k]; setkey(x, permno, ym); mm <- as.matrix(x[keys, on = c("permno", "ym"), ..cols]); mm[is.na(mm)] <- 0; acc <- acc + mm }
  colnames(acc) <- cols; beta <- rep(NA_real_, nrow(acc))
  for (i in seq_len(nrow(acc))) { r <- acc[i, ]; if (r["n"] < 50) next
    A <- matrix(c(r["n"], r["sm0"], r["sm1"], r["sm2"], r["sm0"], r["m00"], r["m01"], r["m02"], r["sm1"], r["m01"], r["m11"], r["m12"], r["sm2"], r["m02"], r["m12"], r["m22"]), 4, 4)
    b <- c(r["sy"], r["ym0"], r["ym1"], r["ym2"]); sol <- tryCatch(solve(A, b), error = function(e) NULL); if (!is.null(sol)) beta[i] <- sum(sol[2:4]) }
  bi <- data.table(permno = keys$permno, ym = keys$ym, beta = beta, ivol = S$ivol); setkey(bi, permno, ym); saveRDS(bi, f_fm) }
say("beta stock-months: ", format(sum(!is.na(bi$beta)), big.mark = ","), " | ivol: ", format(sum(!is.na(bi$ivol)), big.mark = ","), " | median beta ", round(median(bi$beta, na.rm = TRUE), 3))

# 17b. book equity: Compustat (via CCM link) + Moody's/DFF for early years
cs <- fread(CFG$cs, colClasses = list(character = c("gvkey", "cusip")))
cs[, ps := fcoalesce(pstkrv, pstkl, pstk)]; cs[, she := fcoalesce(seq, ceq + pstk, at - lt)]; cs[, be := she + fcoalesce(txditc, 0) - ps]
cs[, cy := year(datadate)]; be_c <- cs[!is.na(be)][order(gvkey, datadate)][, .SD[.N], by = .(gvkey, cy)][, .(gvkey, cy, be_cs = be)]
lk <- fread(CFG$link, colClasses = list(character = c("gvkey", "cusip", "LIID"))); setnames(lk, tolower(names(lk)))
lk <- lk[linktype %in% c("LC", "LU", "LS") & linkprim %in% c("P", "C") & !is.na(lpermno)]
lk[, `:=`(ldt = as.Date(linkdt), lend = fifelse(linkenddt %in% c("E", ""), as.Date("2099-12-31"), as.Date(linkenddt)))]
FP <- base[, .(permno, ym, date, mktcap)]; FP[, `:=`(y = year(date), mo = month(date))]; FP[, cy := fifelse(mo >= 7L, y - 1L, y - 2L)]   # FF rule: BE of FY ending in year t known from July t+1
FP[, d2 := date]
J <- lk[, .(gvkey, lpermno, ldt, lend)][FP, on = .(lpermno = permno, ldt <= d2, lend >= d2), nomatch = NA, .(permno = lpermno, ym = i.ym, gvkey = gvkey, cy = i.cy, mktcap = i.mktcap)]
J <- unique(J, by = c("permno", "ym")); J <- merge(J, be_c, by = c("gvkey", "cy"), all.x = TRUE)
dff <- fread(CFG$dff_be, header = FALSE, fill = TRUE); setnames(dff, c("permno", "first", "last", paste0("y", 1926:2001)))
dff <- melt(dff, id.vars = c("permno", "first", "last"), variable.name = "yr", value.name = "be_dff"); dff[, cy := as.integer(sub("y", "", yr))]; dff <- dff[be_dff > -99 & !is.na(be_dff) & (!F_BE | cy <= 1962), .(permno, cy, be_dff)]
J <- merge(J, dff, by = c("permno", "cy"), all.x = TRUE)
both <- J[!is.na(be_cs) & !is.na(be_dff) & be_cs > 0 & be_dff > 0 & !duplicated(J[, .(permno, cy)])]
say(sprintf("book equity: Compustat-BE %.1f%% of stock-months, DFF/Moody's-BE %.1f%%; where both exist (%s permno-years): corr(log BE) = %.3f, median ratio DFF/Compustat = %.3f",
            100 * mean(!is.na(J$be_cs)), 100 * mean(!is.na(J$be_dff)), format(nrow(both), big.mark = ","), cor(log(both$be_cs), log(both$be_dff)), median(both$be_dff / both$be_cs)))
J[, be := fcoalesce(fifelse(be_cs > 0, be_cs, NA_real_), fifelse(be_dff > 0, be_dff, NA_real_))]
J[, bm := be * 1e6 / mktcap]; J <- J[!is.na(bm) & bm > 0, .(permno, ym, bm)]; setkey(J, permno, ym)
say("stock-months with positive book-to-market: ", format(nrow(J), big.mark = ","))

# 17c. other controls: Lrev (raw return t-36..t-12), momentum variants
rawret <- base[, .(permno, ym, ret)]; setkey(rawret, permno, ym)
cum_win <- function(lags, minn) { ls <- numeric(nrow(base)); ct <- integer(nrow(base)); kd <- base[, .(permno, ym)]
  for (k in lags) { x <- rawret[, .(permno, ym = ym + k, r = ret)]; setkey(x, permno, ym); rr <- x[kd, on = c("permno", "ym")]$r; ok <- !is.na(rr); ls[ok] <- ls[ok] + log1p(pmax(rr[ok], -1)); ct[ok] <- ct[ok] + 1L }
  fifelse(ct >= minn, exp(ls) - 1, NA_real_) }
base[, lrev := cum_win(12:36, 20L)]
base[, `:=`(mom_c1 = cum_win(0:11, 9L), mom_c2 = cum_win(1:5, 4L), mom_c3 = cum_win(6:11, 5L))]
for (K in c(3L, 6L, 24L)) { nk <- nh_calc_k <- NULL
  dmk <- copy(dm_raw); hi <- dmk$idx_max; nw <- rep(1L, nrow(dmk)); dkey <- dmk[, .(permno, ym)]
  for (k in 1:(K - 1L)) { x <- dmk[, .(permno, ym = ym + k, v = idx_max)]; setkey(x, permno, ym); v <- x[dkey, on = c("permno", "ym")]$v; hi <- pmax(hi, v, na.rm = TRUE); nw <- nw + as.integer(!is.na(v)) }
  nhk <- data.table(permno = dmk$permno, ym = dmk$ym, v = fifelse(hi > 0 & nw >= ceiling(K * 2 / 3), dmk$idx_end / hi, NA_real_)); setnames(nhk, "v", paste0("nh", K)); setkey(nhk, permno, ym)
  base <- nhk[base, on = c("permno", "ym")] }
setkey(base, permno, ym)
PAN <- base[valid == TRUE, .(permno, ym, exch, siccd, mom, nearhigh, mom_c1, mom_c2, mom_c3, nh3, nh6, nh24, srev = ret, lme = log(mktcap), lprc = log(prc), lrev, illiq = ami, maxr)]
PAN <- merge(PAN, bi, by = c("permno", "ym"), all.x = TRUE); PAN <- merge(PAN, J, by = c("permno", "ym"), all.x = TRUE); PAN[, lbm := log(bm)]; PAN[, bm := NULL]
hr2 <- base[, .(permno, ym = ym - 1L, ret_next = 100 * ret_total)]; setkey(hr2, permno, ym); PAN <- hr2[PAN, on = c("permno", "ym")]
say("regression panel: ", format(nrow(PAN), big.mark = ","), " stock-months | complete controls: ", format(sum(complete.cases(PAN[, .(srev, beta, lme, lbm, lprc, lrev, ivol, illiq, maxr)])), big.mark = ","))

# 17d. cross-sectional regressions
wins_scale <- function(x) { q <- quantile(x, c(0.01, 0.99), na.rm = TRUE, names = FALSE); x <- pmin(pmax(x, q[1]), q[2]); s <- sd(x); if (is.na(s) || s == 0) rep(NA_real_, length(x)) else x / s }
CTRL <- c("srev", "beta", "lme", "lbm", "lprc", "lrev", "ivol", "illiq", "maxr")
fm_run <- function(D, xv, months, minN = 100L, mkey = "ym") {              # returns matrix of per-month coefficients (rows = months), plus N
  res <- list(); Dm <- D[ym %in% months]; sp <- split(Dm, Dm$ym)
  for (nm in names(sp)) { z <- sp[[nm]]; z <- z[complete.cases(z[, c("ret_next", xv), with = FALSE])]; if (nrow(z) < minN) next
    X <- sapply(xv, function(v) wins_scale(z[[v]])); if (anyNA(X)) next
    X <- cbind(1, X); y <- z$ret_next; f <- lm.fit(X, y); b <- f$coefficients; res[[nm]] <- c(ym = as.integer(nm), N = nrow(z), setNames(b, c("const", xv)),
         r2 = { e <- y - X %*% b; 1 - sum(e^2) / sum((y - mean(y))^2) }) }
  do.call(rbind, res) }
state_mean <- function(Cm, flag_ym, varn) { x <- Cm[, varn]; s <- mean_hc0(x[flag_ym]); c(est = s[1], t = s[2]) }
hrb <- setNames(grid$rebound, grid$ym - 1L)                                   # formation month -> holding-month rebound flag
form_months <- grid$ym[inW] - 1L
reb_fm <- function(ymv) hrb[as.character(ymv)] %in% TRUE; non_fm <- function(ymv) hrb[as.character(ymv)] %in% FALSE
spec <- list(`1` = c("mom"), `2` = c("mom", "nearhigh"), `3` = c("mom", CTRL), `4` = c("mom", "nearhigh", CTRL))
fmres <- lapply(spec, function(xv) fm_run(PAN, xv, form_months))
t4 <- rbindlist(lapply(1:8, function(k) { st <- if (k <= 4) "Rebound" else "Non-rebound"; sp <- spec[[((k - 1) %% 4) + 1]]; Cm <- fmres[[((k - 1) %% 4) + 1]]
  fl <- if (k <= 4) reb_fm(Cm[, "ym"]) else non_fm(Cm[, "ym"]); rows <- lapply(c("mom", "nearhigh"), function(v) if (v %in% sp) { s <- state_mean(Cm, fl, v); data.table(var = v, est = s[1], t = s[2]) } else data.table(var = v, est = NA_real_, t = NA_real_))
  r <- rbindlist(rows); data.table(Panel = st, Model = k, var = r$var, coef_pct = round(r$est, 3), stars = stars(r$t), tstat = round(r$t, 2), controls = ifelse(((k - 1) %% 4) + 1 >= 3, "y", "N"),
                                   avg_N = round(mean(Cm[fl, "N"])), months = sum(fl), adjR2_pct = round(100 * mean(Cm[fl, "r2"]), 2)) }))
fwrite(t4, file.path(CFG$out, "table4_fama_macbeth.csv")); print(t4)
Cm4 <- fmres[["4"]]; ym4 <- Cm4[, "ym"]; reb_d <- as.numeric(reb_fm(ym4)); jan_d <- as.numeric(month(ym2date(ym4 + 1L)) == 1L)
pc <- function(v, jan) { y <- Cm4[, v]; fm <- lm(if (jan) y ~ reb_d + jan_d else y ~ reb_d); ct <- coeftest(fm, vcov = vcovHC(fm, type = "HC0")); c(coef = ct["reb_d", 1], t = ct["reb_d", 3]) }
t4c <- rbindlist(lapply(c("mom", "nearhigh"), function(v) { a <- pc(v, FALSE); b <- pc(v, TRUE)
  data.table(var = v, rebound_minus_non_no_jan = round(a[1], 3), stars1 = stars(a[2]), t1 = round(a[2], 2), rebound_minus_non_jan_dummy = round(b[1], 3), stars2 = stars(b[2]), t2 = round(b[2], 2)) }))
fwrite(t4c, file.path(CFG$out, "table4_panelC_difference.csv")); print(t4c)
say("Table 4 note: Panel C = coefficient on a rebound-month dummy in a regression of the model-4 coefficient series on that dummy (= rebound minus non-rebound; paper reports (8)-(4), so signs may be opposite).")

# Table A2: model-4 coefficients in the 10 largest WML crash months
wi <- which(inW & !is.na(wml)); worst <- wi[order(wml[wi])][1:10]
a2 <- rbindlist(lapply(seq_along(worst), function(i) { hm <- grid$ym[worst[i]]; fy <- hm - 1L
  z <- PAN[ym == fy]; z <- z[complete.cases(z[, c("ret_next", spec[["4"]]), with = FALSE])]
  X <- cbind(1, sapply(spec[["4"]], function(v) wins_scale(z[[v]]))); y <- z$ret_next; f <- lm.fit(X, y); b <- f$coefficients; e <- y - X %*% b
  XtXi <- solve(crossprod(X)); V <- XtXi %*% crossprod(X * as.numeric(e)) %*% XtXi; tt <- b / sqrt(diag(V)); j <- match(c("mom", "nearhigh"), spec[["4"]]) + 1L
  data.table(Rank = i, Date = format(ym2date(hm), "%Y-%m"), WML_pct = round(100 * wml[worst[i]], 2), Mkt_past12_pct = round(100 * grid$mkt_past12[worst[i]], 2), Mkt_t1_pct = round(100 * grid$vwretd[worst[i]], 2),
             Momentum = round(b[j[1]], 4), Mom_stars = stars(tt[j[1]]), Nearhigh = round(b[j[2]], 4), NH_stars = stars(tt[j[2]]), N = nrow(z)) }))
fwrite(a2, file.path(CFG$out, "tableA2_fm_crash_months.csv")); print(a2)

# Table A3: model-4 specification, average coefficients over rebound months, alternative samples / definitions
a3_rows <- list()
add_a3 <- function(panel, label, D, xv = spec[["4"]], rebflag = NULL, months = form_months, mom_name = "mom", nh_name = "nearhigh") {
  Cm <- fm_run(D, xv, months, minN = if (F_A3) 30L else 100L); if (is.null(Cm) || nrow(Cm) < 5) return(invisible())
  fl <- if (is.null(rebflag)) reb_fm(Cm[, "ym"]) else rebflag[as.character(Cm[, "ym"])] %in% TRUE
  a <- state_mean(Cm, fl, mom_name); b <- state_mean(Cm, fl, nh_name)
  a3_rows[[length(a3_rows) + 1]] <<- data.table(Panel = panel, Variant = label, Momentum = round(a[1], 3), Mom_stars = stars(a[2]), Nearhigh = round(b[1], 3), NH_stars = stars(b[2]), months = sum(fl), avg_N = round(mean(Cm[fl, "N"]))) }
add_a3("A. Sub-samples", "Non-financial (SIC not 6000-6999)", PAN[is.na(siccd) | siccd < 6000 | siccd > 6999])
add_a3("A. Sub-samples", "NYSE", PAN[exch == 1L]); add_a3("A. Sub-samples", "AMEX", PAN[exch == 2L]); add_a3("A. Sub-samples", "NASDAQ", PAN[exch == 3L])
for (p in per) { mm <- form_months[form_months + 1L >= ymk(p[1], 1) & form_months + 1L <= min(ymk(p[2], 12), YM$is1)]; add_a3("B. Sub-periods", sprintf("%d-%d", p[1], p[2]), PAN, months = mm) }
for (nmv in c("mom_c1", "mom_c2", "mom_c3")) { D <- copy(PAN); D[, mom := get(nmv)]; add_a3("C. Momentum definition", c(mom_c1 = "r[t-12,t-1] (no skip month)", mom_c2 = "r[t-6,t-2] (recent 6m)", mom_c3 = "r[t-12,t-7] (intermediate 6m)")[nmv], D) }
for (nmv in c("nh3", "nh6", "nh24")) { D <- copy(PAN); D[, nearhigh := get(nmv)]; add_a3("D. Nearhigh definition", c(nh3 = "13-week (3m) high", nh6 = "26-week (6m) high", nh24 = "104-week (24m) high")[nmv], D) }
hold2 <- copy(hold)
reb_alt <- function(v, nm, upper = TRUE) { pp <- sapply(seq_len(nrow(hold2)), function(i) { idx <- match(hold2$ym[i] - nm:1, mk$ym); if (anyNA(idx)) NA_real_ else prod(1 + mk[[v]][idx]) - 1 })
  cur <- mk[[v]][match(hold2$ym, mk$ym)]; fl <- cur > 0 & pp < 0; setNames(fl, hold2$ym - 1L) }
add_a3("E. Rebound definition", "EW market (past 1y, EW)", PAN, rebflag = reb_alt("ewretd", 12L)); add_a3("E. Rebound definition", "past 2-year market", PAN, rebflag = reb_alt("vwretd", 24L))
add_a3("E. Rebound definition", "past 3-year market", PAN, rebflag = reb_alt("vwretd", 36L))
a3 <- rbindlist(a3_rows); fwrite(a3, file.path(CFG$out, "tableA3_fm_robustness.csv")); print(a3)
say("\nDONE ", format(Sys.time()))
