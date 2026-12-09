-- =====================================================================
-- 02_data_cleaning.sql
-- Raw -> clean. Every rule is logged to dq_log so the cleaning is auditable.
-- =====================================================================

-- ---------- data-quality profiling (logged before fixing) ----------
INSERT INTO dq_log
SELECT 'duplicate transaction rows', COUNT(*) - COUNT(DISTINCT transaction_id), 'kept first occurrence'
FROM raw_transactions;

INSERT INTO dq_log
SELECT 'non-positive amount', COUNT(*), 'removed (test entries / mis-logged reversals)'
FROM raw_transactions WHERE amount <= 0;

INSERT INTO dq_log
SELECT 'timestamp after extract period', COUNT(*), 'removed (terminal clock skew)'
FROM raw_transactions WHERE transaction_ts > '2025-12-31 23:59:59';

INSERT INTO dq_log
SELECT 'payment_method casing / whitespace', COUNT(*), 'standardised'
FROM raw_transactions
WHERE payment_method NOT IN ('UPI','Debit Card','Credit Card','Net Banking','Wallet');

INSERT INTO dq_log
SELECT 'status in lower case', COUNT(*), 'upper-cased'
FROM raw_transactions WHERE status <> UPPER(status);

INSERT INTO dq_log
SELECT 'missing device_type', COUNT(*), 'set to Unknown'
FROM raw_transactions WHERE device_type IS NULL OR TRIM(device_type) = '';

INSERT INTO dq_log
SELECT 'customer missing city/state', COUNT(*), 'set to Unknown'
FROM raw_customers WHERE city IS NULL OR state IS NULL;

-- ---------- dimensions ----------
INSERT INTO dim_customer
SELECT customer_id,
       DATE(signup_date),
       STRFTIME('%Y-%m', signup_date),
       COALESCE(NULLIF(TRIM(city), ''), 'Unknown'),
       COALESCE(NULLIF(TRIM(state), ''), 'Unknown'),
       age_group,
       kyc_status
FROM raw_customers;

INSERT INTO dim_merchant
SELECT merchant_id, TRIM(merchant_name), category, city, DATE(onboarded_date), mdr_rate
FROM raw_merchants;

-- calendar table for 2025 via recursive CTE
WITH RECURSIVE d(dt) AS (
    SELECT DATE('2025-01-01')
    UNION ALL
    SELECT DATE(dt, '+1 day') FROM d WHERE dt < '2025-12-31'
)
INSERT INTO dim_date
SELECT dt,
       CAST(STRFTIME('%Y', dt) AS INTEGER),
       'Q' || ((CAST(STRFTIME('%m', dt) AS INTEGER) + 2) / 3),
       CAST(STRFTIME('%m', dt) AS INTEGER),
       CASE STRFTIME('%m', dt)
            WHEN '01' THEN 'Jan' WHEN '02' THEN 'Feb' WHEN '03' THEN 'Mar' WHEN '04' THEN 'Apr'
            WHEN '05' THEN 'May' WHEN '06' THEN 'Jun' WHEN '07' THEN 'Jul' WHEN '08' THEN 'Aug'
            WHEN '09' THEN 'Sep' WHEN '10' THEN 'Oct' WHEN '11' THEN 'Nov' ELSE 'Dec' END,
       STRFTIME('%Y-%m', dt),
       CAST(STRFTIME('%d', dt) AS INTEGER),
       CAST(STRFTIME('%w', dt) AS INTEGER),
       CASE STRFTIME('%w', dt)
            WHEN '0' THEN 'Sun' WHEN '1' THEN 'Mon' WHEN '2' THEN 'Tue' WHEN '3' THEN 'Wed'
            WHEN '4' THEN 'Thu' WHEN '5' THEN 'Fri' ELSE 'Sat' END,
       CASE WHEN STRFTIME('%w', dt) IN ('0','6') THEN 1 ELSE 0 END,
       CASE WHEN CAST(STRFTIME('%d', dt) AS INTEGER) <= 5 THEN 1 ELSE 0 END,
       CASE WHEN dt BETWEEN '2025-10-01' AND '2025-11-15' THEN 1 ELSE 0 END
FROM d;

-- ---------- fact ----------
WITH dedup AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY transaction_id ORDER BY transaction_ts) AS rn
    FROM raw_transactions
),
std AS (
    SELECT transaction_id,
           transaction_ts,
           customer_id,
           merchant_id,
           amount,
           CASE LOWER(TRIM(payment_method))
                WHEN 'upi'         THEN 'UPI'
                WHEN 'debit card'  THEN 'Debit Card'
                WHEN 'credit card' THEN 'Credit Card'
                WHEN 'net banking' THEN 'Net Banking'
                WHEN 'wallet'      THEN 'Wallet'
           END                                         AS payment_method,
           issuing_bank,
           COALESCE(NULLIF(TRIM(device_type), ''), 'Unknown') AS device_type,
           UPPER(TRIM(status))                         AS status,
           failure_reason,
           is_fraud,
           processing_time_ms
    FROM dedup
    WHERE rn = 1
      AND amount > 0
      AND transaction_ts <= '2025-12-31 23:59:59'
)
INSERT INTO fact_transactions
SELECT s.transaction_id,
       s.transaction_ts,
       DATE(s.transaction_ts),
       CAST(STRFTIME('%H', s.transaction_ts) AS INTEGER),
       s.customer_id,
       s.merchant_id,
       ROUND(s.amount, 2),
       s.payment_method,
       s.issuing_bank,
       s.device_type,
       s.status,
       CASE WHEN s.status IN ('SUCCESS','REFUNDED') THEN 1 ELSE 0 END,
       CASE WHEN s.status = 'FAILED' THEN s.failure_reason END,
       s.is_fraud,
       s.processing_time_ms,
       CASE WHEN s.status = 'SUCCESS' THEN ROUND(s.amount * m.mdr_rate, 2) ELSE 0 END
FROM std s
JOIN dim_merchant m ON m.merchant_id = s.merchant_id;

INSERT INTO dq_log
SELECT 'rows in clean fact table', COUNT(*), 'final' FROM fact_transactions;
