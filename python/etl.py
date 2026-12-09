"""
ETL: raw CSVs -> SQLite staging tables -> cleaned star schema (via /sql scripts).

Usage:  python python/etl.py
"""
import pandas as pd

from db import DB_PATH, ROOT, connect, run_script

RAW = ROOT / "data" / "raw"


def extract_and_stage(con) -> None:
    for name in ("customers", "merchants", "transactions"):
        df = pd.read_csv(RAW / f"{name}.csv", dtype=str, keep_default_na=False, na_values=[""])
        if name == "transactions":
            df["amount"] = pd.to_numeric(df["amount"])
            df["is_fraud"] = df["is_fraud"].astype(int)
            df["processing_time_ms"] = df["processing_time_ms"].astype(int)
        if name == "merchants":
            df["mdr_rate"] = pd.to_numeric(df["mdr_rate"])
        df.to_sql(f"raw_{name}", con, if_exists="replace", index=False)
        print(f"  staged raw_{name:<13} {len(df):>8,} rows")


def validate(con) -> None:
    """Post-load assertions: fail loudly instead of shipping bad numbers."""
    checks = {
        "duplicate transaction ids": "SELECT COUNT(*) - COUNT(DISTINCT transaction_id) FROM fact_transactions",
        "orphan customers": "SELECT COUNT(*) FROM fact_transactions f LEFT JOIN dim_customer c USING (customer_id) WHERE c.customer_id IS NULL",
        "orphan merchants": "SELECT COUNT(*) FROM fact_transactions f LEFT JOIN dim_merchant m USING (merchant_id) WHERE m.merchant_id IS NULL",
        "dates outside calendar": "SELECT COUNT(*) FROM fact_transactions f LEFT JOIN dim_date d ON d.date_key = f.txn_date WHERE d.date_key IS NULL",
        "unmapped payment methods": "SELECT COUNT(*) FROM fact_transactions WHERE payment_method IS NULL",
        "failed rows without reason": "SELECT COUNT(*) FROM fact_transactions WHERE status = 'FAILED' AND failure_reason IS NULL",
    }
    for label, sql in checks.items():
        bad = con.execute(sql).fetchone()[0]
        assert bad == 0, f"validation failed: {label} = {bad}"
        print(f"  ok  {label}")


def main() -> None:
    DB_PATH.unlink(missing_ok=True)
    con = connect()
    print("1/4 extract + stage")
    extract_and_stage(con)
    print("2/4 create schema")
    run_script(con, "01_schema.sql")
    print("3/4 clean + load star schema")
    run_script(con, "02_data_cleaning.sql")
    print(pd.read_sql_query("SELECT * FROM dq_log", con).to_string(index=False))
    print("4/4 validate")
    validate(con)
    con.close()
    print(f"done -> {DB_PATH.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
