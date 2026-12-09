"""
Export the cleaned star schema from SQLite to CSV for Power BI.

Usage:  python python/export_powerbi.py      (run etl.py first)
Output: powerbi/data/fact_transactions.csv, dim_customer.csv, dim_merchant.csv,
        dim_date.csv, rfm_customer_segments.csv
"""
import pandas as pd

from db import ROOT, connect, named_queries

OUT = ROOT / "powerbi" / "data"

RFM_PER_CUSTOMER = """
WITH base AS (
    SELECT customer_id,
           JULIANDAY('2026-01-01') - JULIANDAY(MAX(txn_date)) AS recency_days,
           COUNT(*) AS frequency, SUM(amount) AS monetary
    FROM fact_transactions WHERE is_success = 1 GROUP BY customer_id
),
scored AS (
    SELECT *, NTILE(5) OVER (ORDER BY recency_days DESC) AS r,
              NTILE(5) OVER (ORDER BY frequency) AS f,
              NTILE(5) OVER (ORDER BY monetary) AS m
    FROM base
)
SELECT customer_id, CAST(recency_days AS INTEGER) AS recency_days, frequency,
       ROUND(monetary, 2) AS monetary, r AS r_score, f AS f_score, m AS m_score,
       CASE WHEN r >= 4 AND f >= 4 AND m >= 4 THEN 'Champions'
            WHEN r >= 3 AND f >= 3 THEN 'Loyal'
            WHEN r >= 4 AND f <= 2 THEN 'New / Promising'
            WHEN r <= 2 AND f >= 3 THEN 'At Risk'
            WHEN r <= 2 AND f <= 2 THEN 'Hibernating'
            ELSE 'Needs Attention' END AS rfm_segment
FROM scored
"""


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    con = connect()
    for table in ("fact_transactions", "dim_customer", "dim_merchant", "dim_date"):
        df = pd.read_sql_query(f"SELECT * FROM {table}", con)
        df.to_csv(OUT / f"{table}.csv", index=False)
        print(f"  {table:<22} {len(df):>7,} rows")
    rfm = pd.read_sql_query(RFM_PER_CUSTOMER, con)
    rfm.to_csv(OUT / "rfm_customer_segments.csv", index=False)
    print(f"  {'rfm_customer_segments':<22} {len(rfm):>7,} rows")
    con.close()


if __name__ == "__main__":
    main()
