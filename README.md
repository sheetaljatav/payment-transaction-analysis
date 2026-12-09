# Payment Transaction Analysis — SQL · Python · Power BI

End-to-end analysis of **~1 lakh digital payment transactions** (UPI, cards, net banking, wallets) for
an Indian payments platform over calendar year 2025. I built the full workflow a data analyst
would own: raw extract → data cleaning in SQL → analysis with window functions → Python charts →
a Power BI star-schema model with DAX measures.

**Business questions**

1. How are GMV, transaction volume and payment success rate trending?
2. Which payment methods and banks fail most, why, and how much revenue does that cost?
3. When do customers pay (hour, weekday, salary days, festive season)?
4. Who are the most valuable customers and merchants, and how well are new customers retained?
5. Where is fraud concentrated, and could simple rules catch it?

---

## Key numbers

| Metric | Value |
|---|---|
| Payment attempts (after cleaning) | 99,880 |
| Success rate | **91.55%** |
| GMV (successful payments) | **₹29.18 Cr** |
| Net GMV (after refunds) | ₹28.54 Cr |
| Average ticket size | ₹3,191 |
| Fee (MDR) revenue | ₹35.8 L |
| GMV lost to failed payments | ₹3.05 Cr |
| Active customers / merchants | 7,060 / 400 |
| Confirmed fraud | 245 txns · ₹16.6 L · 57 bps of GMV |

## Insights

### 1. Growth and seasonality
![Monthly GMV](reports/figures/01_monthly_gmv_success_rate.png)

* GMV grew from ₹1.73 Cr in January to ₹2.21 Cr in September, then **doubled in October (+99% MoM, ₹4.41 Cr)**
  with the Dussehra–Diwali season.
* Festive days averaged **454 attempts and ₹14.4 L GMV per day — 2x / 2.2x a regular weekday**.
  Salary days (1st–5th) run 26% above a regular weekday.
* The success rate **fell to 90.5% in October**, the lowest month of the year: the peak load is exactly
  when failures cost the most.

![Daily GMV](reports/figures/02_daily_gmv_trend.png)
![Hour x weekday](reports/figures/07_hour_weekday_heatmap.png)

### 2. Payment methods
![Method mix](reports/figures/03_payment_method_mix.png)

* **UPI went from 51% to 64% of attempts** over the year and has a 92.5% success rate.
* **Net Banking has the worst success rate (85.1%)** and is 2.5–3x slower (5.4 s average vs ~1.7–2.1 s).
* Wallets succeed most often (94.3%) but carry only 3.8% of GMV.

![Success by method](reports/figures/04_success_rate_by_method.png)

### 3. Failures — what they are and when they happen
![Failure reasons](reports/figures/06_failure_reasons.png)

* 52% of failures are customer-side (wrong PIN/OTP, low balance), but **36% are system failures
  (bank down, timeouts, expired sessions) worth ₹1.11 Cr** of attempted payments, which is fixable with
  retries and smart routing.
* Success rate drops to **85.7% between midnight and 5 AM** vs 91.7% the rest of the day
  (bank maintenance windows).
* **Bank F** is consistently weak: 88.1% success, 3.4 pp below average.
* **Outage detection:** a z-score on each bank's daily failure rate flags **Bank A on 14 June 2025**:
  59.6% of payments failed vs its normal 7.9% (z = 11.8). That kind of signal should page someone in real time.

![Hourly success](reports/figures/05_success_rate_by_hour.png)

### 4. Customers
![RFM](reports/figures/09_rfm_segments.png)

* GMV is concentrated: **the top 10% of customers bring in 51.5% of GMV**.
* RFM segmentation: **Champions are 21.8% of customers but 55.2% of GMV**.
  **At-Risk customers (10.7%) still hold 15% of GMV (₹4.38 Cr)** but haven't paid in ~6 months — the
  best win-back target.
* Retention of 2025 sign-ups: **63% active in month 1, 55% in month 3, 46% in month 6**.

![Cohorts](reports/figures/08_cohort_retention.png)

### 5. Merchants and categories
![Pareto](reports/figures/10_merchant_pareto.png)

* **89 of 400 merchants (22%) generate 80% of GMV.**
* Electronics (34% of GMV) and Travel (29%) dominate value from only 16% of attempts; Food & Dining has the
  most transactions (21k) but only 3.4% of GMV.

### 6. Fraud
![Fraud lift](reports/figures/11_fraud_risk_lift.png)

* Fraud rate is 0.27% of successful payments, but it is **4.4x the average on tickets ≥ ₹15k, 3.1x late at
  night and 2.9x on accounts younger than 30 days**.
* A simple additive risk score (amount, hour, account age, device, method, category) at threshold 4 reviews
  **only 2.8% of payments but covers 61% of fraud value**. A cheap first line of defence before an ML model.

## Recommendations

1. **Smart retry / routing for system failures**: auto-retry timeouts and route around a bank when its
   live failure rate spikes. Recovering even half of system failures would add ~₹55 L of GMV a year at current volume.
2. **Capacity-plan for October–November**: the busiest weeks also have the worst success rate.
3. **Nudge Net Banking users to UPI** with a checkout default or small cashback: higher success, faster.
4. **Escalate Bank F** with the issuer; show a "bank is slow" banner when its failure rate is high.
5. **Real-time outage alerting** using the daily/hourly z-score logic in `sql/04_...sql`.
6. **Win back At-Risk customers** with targeted offers; they are 10.7% of users but hold 15% of GMV.
7. **Step-up authentication** for high-value, late-night, new-account payments based on the risk score.

---

## Project structure

```
payment-transaction-analysis/
├── data/raw/                   raw extract (customers, merchants, transactions) with quality issues
├── sql/
│   ├── 01_schema.sql           star schema: fact_transactions + dim_customer/merchant/date
│   ├── 02_data_cleaning.sql    dedupe, standardise, filter, data-quality log, calendar table
│   ├── 03_kpi_overview.sql     KPIs, MoM growth (LAG), rolling 7-day avg, calendar effects
│   ├── 04_payment_methods_and_failures.sql   method mix, failure reasons (RANK), outage z-score
│   ├── 05_customers_and_merchants.sql        RFM (NTILE), cohort retention, Pareto, categories
│   └── 06_fraud_analysis.sql   fraud lift, rule-based screening, velocity check (RANGE window)
├── python/
│   ├── generate_data.py        builds the dataset
│   ├── etl.py                  CSV → SQLite staging → runs cleaning SQL → validation checks
│   ├── analysis.py             runs every SQL query, saves results + charts
│   ├── export_powerbi.py       exports the clean star schema for Power BI
│   └── db.py                   connection + named-query loader
├── reports/
│   ├── figures/                11 charts used above
│   └── query_results/          CSV output of every SQL query
├── powerbi/
│   ├── data/                   model-ready CSVs (fact + dims + RFM)
│   ├── measures.dax            35 DAX measures (time intelligence, fraud, RFM, dynamic titles)
│   ├── power_query.m           Power Query load + typing
│   ├── payments_theme.json     report theme
│   └── README.md               data model and dashboard page design
└── run_pipeline.py             rebuilds everything end to end
```

## Data cleaning

The raw extract has the problems real exports have. Every rule is applied in SQL and logged to a `dq_log` table:

| Issue | Rows | Fix |
|---|---|---|
| Duplicate transaction rows (retried export) | 600 | kept first occurrence (`ROW_NUMBER()`) |
| Payment method casing / trailing spaces (`"upi "`) | 3,015 | standardised with `CASE` + `TRIM` |
| Lower-case status values | 1,002 | upper-cased |
| Missing device type | 803 | set to `Unknown` |
| Customers missing city/state | 114 | set to `Unknown` |
| Zero / negative amounts | 95 | removed |
| Timestamps after the extract period | 25 | removed |

After loading, `etl.py` asserts there are no duplicate IDs, orphan keys, unmapped categories or failed rows
without a reason before any analysis runs.

## SQL techniques used

CTEs and recursive CTEs (calendar table) · window functions: `LAG`, `ROW_NUMBER`, `RANK`, `NTILE`,
running totals, rolling averages, `RANGE`-based velocity windows · conditional aggregation · z-score
anomaly detection · cohort analysis · RFM segmentation · Pareto analysis.

## How to run

```bash
pip install -r requirements.txt
python run_pipeline.py
```

Runs in under a minute and needs only Python 3.10+. SQLite comes with Python, so there is no database server to set up.
The Power BI build steps are in [`powerbi/README.md`](powerbi/README.md).

## About the data

Real payment data is confidential, so the dataset is **synthetic**, generated by `python/generate_data.py`
(seeded, fully reproducible). I modelled it on how real payment logs behave: UPI adoption, evening and
weekend peaks, salary-day and festive spikes, maintenance-window failures, issuer outages, customer churn
and fraud patterns. Bank and merchant names are anonymised. The point of the project is the method;
the same SQL, Python and Power BI model would run on a real extract with the same columns.

## Tools

SQL (SQLite) · Python (pandas, NumPy, Matplotlib) · Power BI (Power Query, DAX, star schema)

---

**Sheetal Jatav** · [GitHub](https://github.com/sheetaljatav)
