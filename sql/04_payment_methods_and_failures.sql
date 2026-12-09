-- =====================================================================
-- 04_payment_methods_and_failures.sql
-- Which rails do customers use, which ones fail, why, and what it costs.
-- =====================================================================

-- name: payment_method_summary
SELECT payment_method,
       COUNT(*)                                                         AS attempts,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)                AS share_of_attempts_pct,
       ROUND(100.0 * SUM(is_success) / COUNT(*), 2)                     AS success_rate_pct,
       ROUND(SUM(CASE WHEN is_success = 1 THEN amount ELSE 0 END), 0)    AS gmv_inr,
       ROUND(AVG(CASE WHEN is_success = 1 THEN amount END), 0)           AS avg_ticket_inr,
       ROUND(AVG(processing_time_ms) / 1000.0, 2)                       AS avg_latency_sec
FROM fact_transactions
GROUP BY payment_method
ORDER BY attempts DESC;

-- name: method_share_by_month
SELECT STRFTIME('%Y-%m', txn_date) AS month,
       payment_method,
       COUNT(*) AS attempts,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY STRFTIME('%Y-%m', txn_date)), 2) AS share_pct
FROM fact_transactions
GROUP BY 1, 2
ORDER BY 1, 2;

-- name: failure_reasons
SELECT payment_method,
       failure_reason,
       COUNT(*)                                                               AS failures,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY payment_method), 1) AS pct_of_method_failures,
       ROUND(SUM(amount), 0)                                                  AS value_lost_inr,
       RANK() OVER (PARTITION BY payment_method ORDER BY COUNT(*) DESC)       AS rank_in_method
FROM fact_transactions
WHERE status = 'FAILED'
GROUP BY payment_method, failure_reason
ORDER BY payment_method, failures DESC;

-- name: failure_controllable_split
-- Customer-side failures (wrong PIN, no balance) vs system-side (bank down, timeouts)
SELECT CASE
         WHEN failure_reason IN ('Bank Server Unavailable','Transaction Timeout','Session Expired') THEN 'System / infrastructure'
         WHEN failure_reason IN ('Risk Declined','Card Declined by Issuer') THEN 'Issuer / risk decline'
         ELSE 'Customer side'
       END                                          AS failure_type,
       COUNT(*)                                     AS failures,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_failures,
       ROUND(SUM(amount), 0)                        AS value_lost_inr
FROM fact_transactions
WHERE status = 'FAILED'
GROUP BY 1
ORDER BY failures DESC;

-- name: success_rate_by_hour
SELECT txn_hour,
       COUNT(*)                                     AS attempts,
       ROUND(100.0 * SUM(is_success) / COUNT(*), 2) AS success_rate_pct
FROM fact_transactions
GROUP BY txn_hour
ORDER BY txn_hour;

-- name: bank_success_rate
SELECT issuing_bank,
       COUNT(*)                                     AS attempts,
       ROUND(100.0 * SUM(is_success) / COUNT(*), 2) AS success_rate_pct,
       ROUND(100.0 * SUM(is_success) / COUNT(*)
             - 100.0 * (SELECT SUM(is_success) FROM fact_transactions)
                     / (SELECT COUNT(*) FROM fact_transactions), 2) AS vs_overall_pp
FROM fact_transactions
GROUP BY issuing_bank
ORDER BY success_rate_pct;

-- name: outage_detection
-- Flag bank-days whose failure rate is far above that bank's own norm
-- (z-score of the daily failure rate against the bank's yearly mean / std-dev)
WITH daily AS (
    SELECT issuing_bank,
           txn_date,
           COUNT(*)                                                             AS attempts,
           SUM(CASE WHEN status = 'FAILED' THEN 1 ELSE 0 END)                   AS failures,
           1.0 * SUM(CASE WHEN status = 'FAILED' THEN 1 ELSE 0 END) / COUNT(*)  AS fail_rate
    FROM fact_transactions
    GROUP BY issuing_bank, txn_date
),
stats AS (
    SELECT issuing_bank,
           AVG(fail_rate)                                                     AS mean_rate,
           SQRT(AVG(fail_rate * fail_rate) - AVG(fail_rate) * AVG(fail_rate)) AS sd_rate
    FROM daily
    GROUP BY issuing_bank
)
SELECT d.issuing_bank,
       d.txn_date,
       d.attempts,
       d.failures,
       ROUND(100 * d.fail_rate, 1)                         AS fail_rate_pct,
       ROUND(100 * s.mean_rate, 1)                         AS bank_normal_fail_rate_pct,
       ROUND((d.fail_rate - s.mean_rate) / s.sd_rate, 1)   AS z_score
FROM daily d
JOIN stats s USING (issuing_bank)
WHERE d.attempts >= 15
  AND (d.fail_rate - s.mean_rate) / s.sd_rate >= 3
ORDER BY z_score DESC
LIMIT 10;
