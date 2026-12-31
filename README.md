# Momentum Crashes and the 52-Week High

**Business question:** Momentum earns a premium but suffers rare one-month crashes of 30-70%. Does one extra sort, on how close a stock is to its 52-week high, remove the crash risk?

Replication and out-of-sample extension of Byun & Jeon (2023), *Financial Analysts Journal* 79(2), for FINC671 (Workshop in Finance, University of Delaware, Spring 2026; faculty advisor Prof. Paul Laux). The code is `replicate_v5.R`, which builds everything from raw CRSP data.

## Result in brief
The code reproduces the paper's main findings. Standard momentum (WML) crashes when the market rebounds. A Nearhigh-neutral version (WML\*) removes the crash exposure without losing profit. Of 502 statistics that can be compared with the paper (version v5.4), 233 match, 169 have a small gap, 88 a large gap, and 12 have the right sign on a different scale.

Market-adjusted, in sample (Jan 1930 - Mar 2022, 1,107 months; 157 market-rebound months, as in the paper):

| Statistic | Paper | Replication (v5.4) |
|---|---|---|
| WML mean / sd / skew / Sharpe | 1.19 / 7.51 / -1.89 / 0.159 | 1.20 / 7.54 / -1.99 / 0.159 |
| WML worst month | -74.06% | -76.60% (Jul 1932) |
| WML\* mean / sd / skew / Sharpe | 1.37 / 4.96 / 0.13 / 0.276 | 1.33 / 5.06 / 0.16 / 0.263 |
| WML\* worst month | -23.66% | -30.98% (Aug 1932) |
| WML\* kurtosis | 4.5 | 9.2 |
| WML decile 10-1 in rebound months, MAR / CAPM / FF (Table 1 A1) | -4.13 / -2.26 / -1.94 | -4.09 / -2.17 / -1.90 |
| Nearhigh decile 10-1 in rebound months, MAR (Table 1 B1) | -6.91 | -6.82 |
| WML\* in rebound months, MAR / CAPM / FF (Table 3) | 1.27 / -0.01 / 0.18 | 1.24 / -0.02 / 0.17 |
| 10 largest WML crash months: average WML / WML\* (Table A1) | -37.80% / -6.76% | -37.71% / -8.05% |

The 10 crash months in Table A1 are the same 10 months as the paper's. The largest misses are Jul and Aug 1932, where WML\* loses 19.0% and 31.0% against the paper's 9.6% and 22.9%.

### Volatility-managed strategy (V-WML)
The paper does not give the exact V-WML scheme. This replication uses a Barroso-Santa-Clara style rule: weight = 12% / (annualised standard deviation of the previous 126 daily WML returns), no cap. With it V-WML lands close to the paper's moments (mean 1.26 vs 1.24, sd 4.71 vs 4.65, min -19.14 vs -19.36, Sharpe 0.267 vs 0.266).

### Out of sample (Apr 2022 - Dec 2025, 45 months)
Monthly Sharpe ratios:

| Adjustment | WML\* | V-WML | WML |
|---|---|---|---|
| Market-adjusted | 0.207 | 0.161 | 0.155 |
| CAPM | 0.170 | 0.162 | 0.170 |
| Fama-French 3-factor | 0.190 | 0.098 | 0.103 |

WML\* has the highest or equal-highest Sharpe ratio in all three. A 45-month sample is short, so these carry wide error bands.

## Versions (cumulative switches in `replicate_v5.R`)
| Version | Change |
|---|---|
| v5.0 | baseline |
| v5.1 | Nearhigh from split-adjusted daily closing prices (the paper's definition) |
| v5.2 | + Table A3 minimum 30 stocks per regression month (our choice) |
| v5.3 | + Table 8 Amihud winsorized at 1%/99% (our choice) |
| v5.4 | + Moody's/DFF book equity only for fiscal years up to 1962 (paper's text). **Recommended** |
| v5.5 | + Mktilliq from winsorized Amihud (our choice; fit got worse, dropped) |
| v5.6 | paper-only: price Nearhigh + pre-1963 Moody's rule |

## Known gaps
- **Table 5 is not replicated.** The paper builds it from ISSM/TAQ intraday trade data, which were not available.
- **Figure 1:** the first point matches the paper (-6.80% vs about -6.8%), but later months do not return to zero as in the paper. The paper does not fully specify that construction.
- Stocks per month: 2,344.7 vs the paper's 2,222 (+5.5%). Unexplained.
- WML\* tails: kurtosis 9.2 vs 4.5 and minimum -31.0 vs -23.7, driven by the 1932 months.
- Table 6: the Mktvol coefficient is on a different scale from the paper's.
- Tables A3 and 7 have several large gaps; Table 4 model 4 Momentum is 0.21 vs the paper's 0.29.
- V-WML uses an assumed scheme (above).
- Items marked "our choice" above are not stated in the paper.

## Method (the paper's rules)
| Step | What is done |
|---|---|
| Universe | Common stock on NYSE/AMEX/NASDAQ; price >= $5 at formation; valid shares, price, return, Momentum and Nearhigh |
| Momentum | Cumulative return of months t-11 to t-1 (skip month t); at least 8 valid months. Delisting returns included; Shumway -30% where a performance delisting has no return |
| Nearhigh | Month-end price divided by the highest daily closing price over months t-11 to t (split-adjusted) |
| Portfolios | Deciles of equal stock counts, value-weighted at formation, held one month. WML = decile 10 - decile 1 |
| WML\* | 5 Nearhigh quintiles x 10 Momentum deciles (50 value-weighted portfolios); equal-weight the five portfolios in each Momentum decile |
| Rebound month | CRSP value-weighted market return > 0 and the previous 12 months' cumulative market return < 0 (157 of 1,107 months) |
| Adjustment | Market-adjusted, CAPM and FF3 with rolling past-36-month betas; rebound averages with White standard errors |
| Regressions | Fama-MacBeth (Tables 4, A2, A3, 6): winsorized 1/99, scaled by cross-sectional standard deviation |

Tables produced: 1, 2, 3, 4, 6, 7, 8, A1, A2, A3, A4 (all panels), and Figures 1-3, with extension rows/versions to Dec 2025 labelled "not in the paper".

## Data (not included)
CRSP and Compustat are licensed through WRDS, and Ken French's data may not be redistributed, so none of it is in this repo. You need your own access:
- CRSP CIZ flat files: monthly stock file, daily stock file, delistings
- Compustat annual fundamentals and the CRSP/Compustat link
- Ken French factor files (monthly and daily) and the Davis-Fama-French/Moody's book-equity file
- FRED interest-rate series

Exact file names are in the `CFG` block at the top of `replicate_v5.R`; edit them to your files. The script expects the data in a folder `../Shared_Data/` beside the repo.

## Run
```
VER=4 Rscript replicate_v5.R            # v5.4 (recommended); VER defaults to 5 if unset
VER=0 Rscript replicate_v5.R            # baseline
PAPER_ONLY=1 Rscript replicate_v5.R     # only the changes the paper itself specifies
Rscript scripts_support/paper_style_tables.R v5_4    # all tables in the paper's layout (HTML)
Rscript scripts_support/paper_style_figures.R v5_4   # Figures 1-3
```
Outputs go to `results_v5/v5_<VER>/`. Needs R with `data.table` and `moments`. The run caches CRSP-derived intermediate files, which are not meant to be committed (see `.gitignore`).

Note: because the code moved to `replicate_v5.R` and now lives in a `scripts/`-free layout, run the support scripts from the folder that contains `results_v5/`.

## Results folder
`results/` holds the v5.4 table CSVs, the paper-layout tables (`paper_style_tables.html`), Figures 1-3, and the colour-coded comparison against the paper for v5.0, v5.4 and v5.6. See `results/README_results.md`.

## Reference
Byun, S. J., & Jeon, B. (2023). Momentum Crashes and the 52-Week High. *Financial Analysts Journal*, 79(2), 120-139. Daniel, K., & Moskowitz, T. (2016). Momentum crashes. *Journal of Financial Economics*, 122(2), 221-247. Barroso, P., & Santa-Clara, P. (2015). Momentum has its moments. *Journal of Financial Economics*, 116(1), 111-120.

Author: Akshay Rao.
