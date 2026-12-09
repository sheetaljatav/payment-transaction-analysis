-- =====================================================================
-- 05_customers_and_merchants.sql
-- RFM segmentation, cohort retention, merchant concentration (Pareto).
-- =====================================================================

-- name: rfm_segments
-- Recency / Frequency / Monetary scored 1-5 with NTILE, then bucketed.
WITH base AS (
    SELECT customer_id,
           JULIANDAY('2026-01-01') - JULIANDAY(MAX(txn_date)) AS recency_days,
           COUNT(*)                                           AS frequency,
           SUM(amount)                                        AS monetary
    FROM fact_transactions
    WHERE is_success = 1
    GROUP BY customer_id
),
scored AS (
    SELECT *,
           NTILE(5) OVER (ORDER BY recency_days DESC) AS r,
           NTILE(5) OVER (ORDER BY frequency)         AS f,
           NTILE(5) OVER (ORDER BY monetary)          AS m
    FROM base
),
seg AS (
    SELECT *,
           CASE
             WHEN r >= 4 AND f >= 4 AND m >= 4 THEN 'Champions'
             WHEN r >= 3 AND f >= 3            THEN 'Loyal'
             WHEN r >= 4 AND f <= 2            THEN 'New / Promising'
             WHEN r <= 2 AND f >= 3            THEN 'At Risk'
             WHEN r <= 2 AND f <= 2            THEN 'Hibernating'
             ELSE 'Needs Attention'
           END AS segment
    FROM scored
)
SELECT segment,
       COUNT(*)                                              AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)     AS pct_customers,
       ROUND(SUM(monetary), 0)                               AS gmv_inr,
       ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS pct_gmv,
       ROUND(AVG(recency_days), 0)                           AS avg_recency_days,
       ROUND(AVG(frequency), 1)                              AS avg_txns
FROM seg
GROUP BY segment
ORDER BY gmv_inr DESC;

-- name: cohort_retention
-- Customers who joined in 2025, grouped by first-transaction month;
-- % of each cohort still transacting N months later.
WITH first_txn AS (
    SELECT f.customer_id,
           MIN(STRFTIME('%Y-%m', f.txn_date)) AS cohort_month
    FROM fact_transactions f
    JOIN dim_customer c ON c.customer_id = f.customer_id
    WHERE f.is_success = 1 AND c.signup_date >= '2025-01-01'
    GROUP BY f.customer_id
),
activity AS (
    SELECT DISTINCT f.customer_id,
           ft.cohort_month,
           (CAST(STRFTIME('%Y', f.txn_date) AS INTEGER) - CAST(SUBSTR(ft.cohort_month, 1, 4) AS INTEGER)) * 12
         + (CAST(STRFTIME('%m', f.txn_date) AS INTEGER) - CAST(SUBSTR(ft.cohort_month, 6, 2) AS INTEGER)) AS month_offset
    FROM fact_transactions f
    JOIN first_txn ft ON ft.customer_id = f.customer_id
    WHERE f.is_success = 1
),
sizes AS (
    SELECT cohort_month, COUNT(*) AS cohort_size FROM first_txn GROUP BY cohort_month
)
SELECT a.cohort_month,
       s.cohort_size,
       a.month_offset,
       COUNT(DISTINCT a.customer_id)                                   AS active_customers,
       ROUND(100.0 * COUNT(DISTINCT a.customer_id) / s.cohort_size, 1) AS retention_pct
FROM activity a
JOIN sizes s USING (cohort_month)
GROUP BY a.cohort_month, a.month_offset
ORDER BY a.cohort_month, a.month_offset;

-- name: customer_concentration
-- What share of GMV comes from the top 10% / 20% of customers?
WITH c AS (
    SELECT customer_id, SUM(amount) AS gmv
    FROM fact_transactions WHERE is_success = 1
    GROUP BY customer_id
),
ranked AS (
    SELECT gmv, NTILE(10) OVER (ORDER BY gmv DESC) AS decile FROM c
)
SELECT decile,
       COUNT(*)                                                     AS customers,
       ROUND(SUM(gmv), 0)                                           AS gmv_inr,
       ROUND(100.0 * SUM(gmv) / SUM(SUM(gmv)) OVER (), 1)            AS pct_gmv,
       ROUND(100.0 * SUM(SUM(gmv)) OVER (ORDER BY decile) / SUM(SUM(gmv)) OVER (), 1) AS cumulative_pct_gmv
FROM ranked
GROUP BY decile
ORDER BY decile;

-- name: category_performance
SELECT m.category,
       COUNT(*)                                                      AS attempts,
       ROUND(SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END), 0) AS gmv_inr,
       ROUND(100.0 * SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END)
             / SUM(SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END)) OVER (), 1) AS pct_gmv,
       ROUND(AVG(CASE WHEN f.is_success = 1 THEN f.amount END), 0)    AS avg_ticket_inr,
       ROUND(100.0 * SUM(f.is_success) / COUNT(*), 2)                 AS success_rate_pct,
       ROUND(SUM(f.mdr_fee), 0)                                       AS fee_revenue_inr,
       ROUND(100.0 * SUM(CASE WHEN f.status = 'REFUNDED' THEN 1 ELSE 0 END) / SUM(f.is_success), 2) AS refund_rate_pct
FROM fact_transactions f
JOIN dim_merchant m ON m.merchant_id = f.merchant_id
GROUP BY m.category
ORDER BY gmv_inr DESC;

-- name: merchant_pareto
-- Running share of GMV by merchant rank: how many merchants make up 80%?
WITH g AS (
    SELECT m.merchant_id, m.merchant_name, m.category,
           SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END) AS gmv
    FROM fact_transactions f
    JOIN dim_merchant m ON m.merchant_id = f.merchant_id
    GROUP BY m.merchant_id
)
SELECT ROW_NUMBER() OVER (ORDER BY gmv DESC)                                  AS merchant_rank,
       merchant_id, merchant_name, category,
       ROUND(gmv, 0)                                                          AS gmv_inr,
       ROUND(100.0 * SUM(gmv) OVER (ORDER BY gmv DESC ROWS UNBOUNDED PRECEDING)
             / SUM(gmv) OVER (), 2)                                          AS cumulative_pct_gmv
FROM g
ORDER BY merchant_rank;

-- name: city_performance
SELECT c.city,
       COUNT(DISTINCT f.customer_id)                                  AS customers,
       COUNT(*)                                                       AS attempts,
       ROUND(SUM(CASE WHEN f.is_success = 1 THEN f.amount ELSE 0 END), 0) AS gmv_inr,
       ROUND(100.0 * SUM(f.is_success) / COUNT(*), 2)                 AS success_rate_pct
FROM fact_transactions f
JOIN dim_customer c ON c.customer_id = f.customer_id
GROUP BY c.city
ORDER BY gmv_inr DESC;
