# Power BI dashboard

The dashboard sits on the star schema exported by `python/export_powerbi.py`
(`powerbi/data/*.csv`). Everything needed to build it is in this folder:

| File | What it is |
|---|---|
| `data/*.csv` | Clean fact + dimension tables (99,880 transactions, 2025) |
| `power_query.m` | M queries to load and type each table |
| `measures.dax` | All DAX measures used in the report |
| `payments_theme.json` | Report colour theme (View → Themes → Browse for themes) |

## Data model

```
                dim_date (date_key)
                      │ 1
                      │
                      │ *
dim_customer ──1───*  fact_transactions  ─*───1── dim_merchant
 (customer_id)        (txn_date, customer_id,       (merchant_id)
      │ 1              merchant_id)
      │
      │ 1
rfm_customer_segments (customer_id)
```

* All relationships single-direction, dimension → fact.
* `dim_date` is marked as the date table (Table tools → Mark as date table → `date_key`),
  which the time-intelligence measures (MoM, MTD, YTD, rolling 7-day) rely on.
* Sort `dim_date[month_name]` by `month_num` and `day_name` by `day_of_week`.
* Hide the key columns on the fact table so report users filter through the dimensions.

## Report pages

**1. Executive overview**
KPI cards: GMV, Net GMV, Success Rate %, Avg Ticket Size, Active Customers, Fee Revenue (each with a
MoM change). Column + line combo: monthly GMV vs Success Rate %. Line: GMV with the 7-day rolling average.
Slicers: month, payment method, merchant category, city.

**2. Payment methods & failures**
100% stacked column: share of attempts by method per month (UPI growing).
Bar: Success Rate % by method. Treemap: failure reasons (drill from method → reason).
Line: success rate by hour of day. Table: banks with `Success Rate vs Overall (pp)` and conditional
formatting so weaker issuers show red.

**3. Customers**
Matrix heatmap: day of week × hour (Total Attempts, colour scale). Donut/bar: RFM segment share of
customers vs share of GMV. Map or bar: GMV by city. Card: Top 10% Customer GMV Share %.

**4. Merchants & categories**
Bar: GMV and Avg Ticket Size by category. Pareto (column for merchant GMV + line for cumulative %).
Table: top 20 merchants with GMV, success rate, refund rate.

**5. Fraud & risk**
Cards: Fraud Txns, Fraud Rate %, Fraud (bps of GMV). Bar: Fraud Lift by amount band, time band, device
and category. Scatter: amount vs hour with fraud highlighted.

## Build steps

1. Run the pipeline from the repo root so `powerbi/data/` is up to date (see main README).
2. Power BI Desktop → Transform data → create a `DataFolder` text parameter pointing at `powerbi\data\`.
3. Paste each query from `power_query.m` into a blank query; Close & Apply.
4. Model view → create the relationships above, mark `dim_date` as the date table.
5. Create an empty `_Measures` table (Enter data → OK) and add the measures from `measures.dax`.
6. Apply `payments_theme.json`, then build the five pages.
7. Save as `powerbi/Payment_Transaction_Analysis.pbix` and export page screenshots to
   `powerbi/screenshots/` so they show in the main README.
