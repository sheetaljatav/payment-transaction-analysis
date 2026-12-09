-- =====================================================================
-- 01_schema.sql
-- Clean, typed tables (star schema) built from the raw_* staging tables.
-- raw_customers / raw_merchants / raw_transactions are loaded as-is from
-- CSV by python/etl.py. Dialect: SQLite 3.25+ (window functions).
-- =====================================================================

DROP TABLE IF EXISTS fact_transactions;
DROP TABLE IF EXISTS dim_customer;
DROP TABLE IF EXISTS dim_merchant;
DROP TABLE IF EXISTS dim_date;
DROP TABLE IF EXISTS dq_log;

CREATE TABLE dim_customer (
    customer_id   TEXT PRIMARY KEY,
    signup_date   DATE NOT NULL,
    signup_month  TEXT NOT NULL,          -- YYYY-MM, used for cohorts
    city          TEXT NOT NULL,
    state         TEXT NOT NULL,
    age_group     TEXT NOT NULL,
    kyc_status    TEXT NOT NULL
);

CREATE TABLE dim_merchant (
    merchant_id    TEXT PRIMARY KEY,
    merchant_name  TEXT NOT NULL,
    category       TEXT NOT NULL,
    city           TEXT NOT NULL,
    onboarded_date DATE NOT NULL,
    mdr_rate       REAL NOT NULL          -- merchant discount rate (fee % as fraction)
);

CREATE TABLE dim_date (
    date_key      DATE PRIMARY KEY,
    year          INTEGER,
    quarter       TEXT,
    month_num     INTEGER,
    month_name    TEXT,
    year_month    TEXT,
    day_of_month  INTEGER,
    day_of_week   INTEGER,                -- 0 = Sunday
    day_name      TEXT,
    is_weekend    INTEGER,
    is_salary_window INTEGER,             -- 1st-5th of month
    is_festive_season INTEGER             -- 1 Oct - 15 Nov
);

CREATE TABLE fact_transactions (
    transaction_id     TEXT PRIMARY KEY,
    transaction_ts     DATETIME NOT NULL,
    txn_date           DATE NOT NULL REFERENCES dim_date(date_key),
    txn_hour           INTEGER NOT NULL,
    customer_id        TEXT NOT NULL REFERENCES dim_customer(customer_id),
    merchant_id        TEXT NOT NULL REFERENCES dim_merchant(merchant_id),
    amount             REAL NOT NULL CHECK (amount > 0),
    payment_method     TEXT NOT NULL,
    issuing_bank       TEXT NOT NULL,
    device_type        TEXT NOT NULL,
    status             TEXT NOT NULL CHECK (status IN ('SUCCESS','FAILED','REFUNDED','PENDING')),
    is_success         INTEGER NOT NULL,  -- 1 if money moved (SUCCESS or REFUNDED)
    failure_reason     TEXT,
    is_fraud           INTEGER NOT NULL,
    processing_time_ms INTEGER NOT NULL,
    mdr_fee            REAL NOT NULL      -- revenue earned on the transaction
);

CREATE TABLE dq_log (
    check_name    TEXT,
    rows_affected INTEGER,
    action        TEXT
);

CREATE INDEX ix_fact_date     ON fact_transactions(txn_date);
CREATE INDEX ix_fact_customer ON fact_transactions(customer_id);
CREATE INDEX ix_fact_merchant ON fact_transactions(merchant_id);
CREATE INDEX ix_fact_method   ON fact_transactions(payment_method);
