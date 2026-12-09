-- =====================================================================
-- 06_fraud_analysis.sql
-- Where does confirmed fraud concentrate, and how well do simple rules catch it?
-- is_fraud = confirmed fraud label (chargeback / investigation outcome)
-- =====================================================================

-- name: fraud_overview
SELECT SUM(is_fraud)                                                          AS fraud_txns,
       ROUND(100.0 * SUM(is_fraud) / SUM(is_success), 3)                     AS fraud_rate_pct,
       ROUND(SUM(CASE WHEN is_fraud = 1 THEN amount END), 0)                  AS fraud_value_inr,
       ROUND(10000.0 * SUM(CASE WHEN is_fraud = 1 THEN amount END)
             / SUM(CASE WHEN is_success = 1 THEN amount END), 1)             AS fraud_bps_of_gmv,
       ROUND(AVG(CASE WHEN is_fraud = 1 THEN amount END), 0)                  AS avg_fraud_ticket_inr,
       ROUND(AVG(CASE WHEN is_fraud = 0 AND is_success = 1 THEN amount END), 0) AS avg_genuine_ticket_inr
FROM fact_transactions;

-- name: fraud_by_dimension
-- Fraud rate across risk dimensions, as a lift over the overall rate
WITH base AS (
    SELECT f.*,
           CASE WHEN f.amount >= 15000 THEN '>= 15k' WHEN f.amount >= 5000 THEN '5k-15k' ELSE '< 5k' END AS amount_band,
           CASE WHEN f.txn_hour BETWEEN 0 AND 4 THEN '00-05 (late night)' ELSE '05-24' END         AS time_band,
           CASE WHEN JULIANDAY(f.txn_date) - JULIANDAY(c.signup_date) < 30 THEN '< 30 days' ELSE '30+ days' END AS account_age,
           m.category
    FROM fact_transactions f
    JOIN dim_customer c ON c.customer_id = f.customer_id
    JOIN dim_merchant m ON m.merchant_id = f.merchant_id
    WHERE f.is_success = 1
),
overall AS (SELECT 1.0 * SUM(is_fraud) / COUNT(*) AS rate FROM base),
long AS (
    SELECT 'Amount' AS dimension, amount_band AS value, is_fraud FROM base
    UNION ALL SELECT 'Time of day', time_band, is_fraud FROM base
    UNION ALL SELECT 'Account age', account_age, is_fraud FROM base
    UNION ALL SELECT 'Device', device_type, is_fraud FROM base
    UNION ALL SELECT 'Payment method', payment_method, is_fraud FROM base
    UNION ALL SELECT 'Category', category, is_fraud FROM base
)
SELECT dimension,
       value,
       COUNT(*)                                          AS txns,
       SUM(is_fraud)                                     AS fraud_txns,
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 3)        AS fraud_rate_pct,
       ROUND((1.0 * SUM(is_fraud) / COUNT(*)) / (SELECT rate FROM overall), 2) AS lift
FROM long
GROUP BY dimension, value
ORDER BY dimension, lift DESC;

-- name: rule_based_screening
-- A simple score from the strongest signals; how much fraud would a
-- "review score >= threshold" rule catch, and how many good payments does it touch?
WITH scored AS (
    SELECT f.is_fraud,
           f.amount,
           (CASE WHEN f.amount >= 15000 THEN 2 ELSE 0 END)
         + (CASE WHEN f.txn_hour BETWEEN 0 AND 4 THEN 2 ELSE 0 END)
         + (CASE WHEN JULIANDAY(f.txn_date) - JULIANDAY(c.signup_date) < 30 THEN 2 ELSE 0 END)
         + (CASE WHEN f.device_type = 'Web' THEN 1 ELSE 0 END)
         + (CASE WHEN f.payment_method = 'Credit Card' THEN 1 ELSE 0 END)
         + (CASE WHEN m.category IN ('Electronics','Travel') THEN 1 ELSE 0 END) AS risk_score
    FROM fact_transactions f
    JOIN dim_customer c ON c.customer_id = f.customer_id
    JOIN dim_merchant m ON m.merchant_id = f.merchant_id
    WHERE f.is_success = 1
),
thresholds(t) AS (VALUES (2), (3), (4), (5), (6))
SELECT t                                                                   AS score_threshold,
       SUM(CASE WHEN risk_score >= t THEN 1 ELSE 0 END)                    AS flagged_txns,
       ROUND(100.0 * SUM(CASE WHEN risk_score >= t THEN 1 ELSE 0 END) / COUNT(*), 2) AS pct_txns_flagged,
       ROUND(100.0 * SUM(CASE WHEN risk_score >= t AND is_fraud = 1 THEN 1 ELSE 0 END)
             / SUM(is_fraud), 1)                                           AS recall_pct,
       ROUND(100.0 * SUM(CASE WHEN risk_score >= t AND is_fraud = 1 THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN risk_score >= t THEN 1 ELSE 0 END), 0), 2) AS precision_pct,
       ROUND(100.0 * SUM(CASE WHEN risk_score >= t AND is_fraud = 1 THEN amount ELSE 0 END)
             / SUM(CASE WHEN is_fraud = 1 THEN amount ELSE 0 END), 1)    AS fraud_value_caught_pct
FROM scored, thresholds
GROUP BY t
ORDER BY t;

-- name: velocity_check
-- Customers with 5+ successful payments inside any rolling 1-hour window
WITH t AS (
    SELECT customer_id, transaction_ts, is_fraud,
           COUNT(*) OVER (
               PARTITION BY customer_id
               ORDER BY JULIANDAY(transaction_ts)
               RANGE BETWEEN 0.0416667 PRECEDING AND CURRENT ROW
           ) AS txns_last_hour
    FROM fact_transactions
    WHERE is_success = 1
)
SELECT customer_id,
       MAX(txns_last_hour) AS max_txns_in_1h,
       SUM(is_fraud)       AS confirmed_fraud_txns
FROM t
GROUP BY customer_id
HAVING MAX(txns_last_hour) >= 5
ORDER BY max_txns_in_1h DESC
LIMIT 20;
