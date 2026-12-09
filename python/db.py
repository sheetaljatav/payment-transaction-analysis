"""Shared helpers: database connection and loading the named queries from /sql."""
import math
import re
import sqlite3
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
DB_PATH = ROOT / "data" / "payments.db"
SQL_DIR = ROOT / "sql"


def connect() -> sqlite3.Connection:
    con = sqlite3.connect(DB_PATH)
    # some SQLite builds ship without math functions; make sure SQRT exists
    con.create_function("SQRT", 1, lambda x: math.sqrt(x) if x is not None and x >= 0 else None)
    return con


def run_script(con: sqlite3.Connection, filename: str) -> None:
    con.executescript((SQL_DIR / filename).read_text(encoding="utf-8"))
    con.commit()


def named_queries(filename: str) -> dict[str, str]:
    """Split a .sql file into {name: query} using '-- name: xxx' markers."""
    text = (SQL_DIR / filename).read_text(encoding="utf-8")
    parts = re.split(r"^--\s*name:\s*(\w+)\s*$", text, flags=re.MULTILINE)
    return {parts[i]: parts[i + 1].strip().rstrip(";") for i in range(1, len(parts), 2)}


def query(con: sqlite3.Connection, filename: str, name: str) -> pd.DataFrame:
    return pd.read_sql_query(named_queries(filename)[name], con)
