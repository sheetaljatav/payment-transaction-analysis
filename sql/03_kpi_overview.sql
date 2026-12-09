-- =====================================================================
-- 03_kpi_overview.sql  -  headline business KPIs and trends
-- Each block starting with "-- name:" is run by python/analysis.py
-- GMV = value of successful payments (SUCCESS + REFUNDED, i.e. money moved)
-- Net GMV = GMV minus refunds
-- =====================================================================

-- name: headline_kpis
SELECT COUNT(*)                                                        AS total_attempts,
       SUM(is_success)                                                 AS successful_txns,
       ROUND(100.0 * SUM(is_success) / COUNT(*), 2)                   AS success_rate_pct,
       ROUND(SUM(CASE WHEN is_success = 1 THEN amount END), 0)         AS gmv_inr,
       ROUND(SUM(CASE WHEN status = 'SUCCESS' THEN amount END), 0)     AS net_gmv_inr,
       ROUND(AVG(CASE WHEN is_success = 1 THEN amount END), 0)         AS avg_ticket_inr,
       ROUND(SUM(mdr_fee), 0)                                          AS fee_revenue_inr,
       COUNT(DISTINCT customer_id)                                     AS active_customers,
       COUNT(DISTINCT merchant_id)                                     AS active_merchants,
       ROUND(SUM(CASE WHEN status = 'FAILED' THEN amount END), 0)      AS failed_value_inr
FROM fact_transactions;

-- name: monthly_trend
-- Month-over-month growth with LAG()
WITH m AS (
    SELECT STRFTIME('%Y-%m', txn_date)                         AS month,
           COUNT(*)                                            AS attempts,
           SUM(is_success)                                     AS successful,
           SUM(CASE WHEN is_success = 1 THEN amount ELSE 0 END) AS gmv,
           COUNT(DISTINCT customer_id)                         AS active_customers
    FROM fact_transactions
    GROUP BY 1
)
SELECT month,
       attempts,
       successful,
       ROUND(100.0 * successful / attempts, 2)                         AS success_rate_pct,
       ROUND(gmv, 0)                                                   AS gmv_inr,
       ROUND(gmv / successful, 0)                                      AS avg_ticket_inr,
       active_customers,
       ROUND(100.0 * (gmv - LAG(gmv) OVER (ORDER BY month))
                   / LAG(gmv) OVER (ORDER BY month), 1)                AS gmv_mom_growth_pct,
       ROUND(SUM(gmv) OVER (ORDER BY month), 0)                        AS cumulative_gmv_inr
FROM m
ORDER BY month;

-- name: daily_gmv_with_7d_avg
SELECT txn_date,
       ROUND(SUM(CASE WHEN is_success = 1 THEN amount ELSE 0 END), 0) AS gmv_inr,
       ROUND(AVG(SUM(CASE WHEN is_success = 1 THEN amount ELSE 0 END))
             OVER (ORDER BY txn_date ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 0) AS gmv_7d_avg_inr
FROM fact_transactions
GROUP BY txn_date
ORDER BY txn_date;

-- name: hour_by_weekday_heatmap
SELECT d.day_name,
       d.day_of_week,
       f.txn_hour,
       COUNT(*) AS attempts
FROM fact_transactions f
JOIN dim_date d ON d.date_key = f.txn_date
GROUP BY d.day_name, d.day_of_week, f.txn_hour
ORDER BY d.day_of_week, f.txn_hour;

-- name: calendar_effects
-- Weekend, salary window and festive season vs normal days (per-day averages)
SELECT segment,
       days,
       ROUND(1.0 * attempts / days, 0)  AS avg_attempts_per_day,
       ROUND(gmv / days, 0)             AS avg_gmv_per_day_inr
FROM (
    SELECT 'Festive season (1 Oct-15 Nov)' AS segment,
           COUNT(DISTINCT f.txn_date) AS days, COUNT(*) AS attempts,
           SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END) AS gmv
    FROM fact_transactions f JOIN dim_date d ON d.date_key = f.txn_date
    WHERE d.is_festive_season = 1
    UNION ALL
    SELECT 'Salary window (1st-5th, non-festive)',
           COUNT(DISTINCT f.txn_date), COUNT(*),
           SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END)
    FROM fact_transactions f JOIN dim_date d ON d.date_key = f.txn_date
    WHERE d.is_salary_window = 1 AND d.is_festive_season = 0
    UNION ALL
    SELECT 'Weekend (other)',
           COUNT(DISTINCT f.txn_date), COUNT(*),
           SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END)
    FROM fact_transactions f JOIN dim_date d ON d.date_key = f.txn_date
    WHERE d.is_weekend = 1 AND d.is_salary_window = 0 AND d.is_festive_season = 0
    UNION ALL
    SELECT 'Regular weekday',
           COUNT(DISTINCT f.txn_date), COUNT(*),
           SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END)
    FROM fact_transactions f JOIN dim_date d ON d.date_key = f.txn_date
    WHERE d.is_weekend = 0 AND d.is_salary_window = 0 AND d.is_festive_season = 0
);
