"""
Generate a synthetic but realistic digital-payments dataset (India, INR, calendar year 2025).

Why synthetic: real payment data is confidential. The generator bakes in the
behaviour you see in real payment logs so the analysis has something to find:

  * UPI share growing month over month, cards/net banking shrinking
  * evening + weekend peaks, salary-day (1st-5th) spikes, festive season (Oct-Nov) surge
  * higher failure rates for net banking and late-night bank maintenance windows
  * a one-day outage at one issuing bank
  * fraud concentrated in high-value, late-night, new-account, web transactions
  * deliberate data-quality problems (duplicates, mixed casing, nulls, bad amounts,
    future timestamps) that the cleaning step has to fix

Output: data/raw/customers.csv, merchants.csv, transactions.csv
Usage:  python python/generate_data.py
"""
from pathlib import Path

import numpy as np
import pandas as pd

SEED = 42
N_CUSTOMERS = 8_000
N_MERCHANTS = 400
N_TRANSACTIONS = 100_000
START = pd.Timestamp("2025-01-01")
END = pd.Timestamp("2025-12-31 23:59:59")

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"

rng = np.random.default_rng(SEED)

CITIES = {
    "Mumbai": "Maharashtra", "Pune": "Maharashtra", "Delhi": "Delhi",
    "Bengaluru": "Karnataka", "Hyderabad": "Telangana", "Chennai": "Tamil Nadu",
    "Kolkata": "West Bengal", "Ahmedabad": "Gujarat", "Jaipur": "Rajasthan",
    "Lucknow": "Uttar Pradesh", "Indore": "Madhya Pradesh", "Bhopal": "Madhya Pradesh",
    "Chandigarh": "Chandigarh", "Kochi": "Kerala", "Patna": "Bihar",
}
CITY_W = np.array([14, 7, 13, 13, 9, 8, 7, 6, 5, 4, 4, 3, 3, 2, 2], dtype=float)

CATEGORIES = {
    # category: (share of merchants, median ticket INR, sigma of lognormal)
    "Grocery": (0.16, 650, 0.7),
    "Food & Dining": (0.16, 420, 0.6),
    "Fashion": (0.10, 1800, 0.8),
    "Electronics": (0.08, 9500, 1.0),
    "Travel": (0.07, 6500, 0.9),
    "Utilities & Bills": (0.10, 1400, 0.6),
    "Fuel": (0.08, 1500, 0.4),
    "Entertainment": (0.08, 550, 0.6),
    "Healthcare": (0.08, 1100, 0.8),
    "Education": (0.05, 7500, 0.9),
    "Recharge": (0.04, 299, 0.5),
}

NAME_A = ["Shree", "Om", "Navya", "Kaveri", "Lotus", "Sai", "Ganga", "Sunrise", "Royal",
          "Metro", "Urban", "Desi", "Nova", "Prime", "Green", "Blue Leaf", "Silver", "Galaxy"]
NAME_B = {
    "Grocery": ["Kirana", "Fresh Mart", "Supermart", "Provisions"],
    "Food & Dining": ["Kitchen", "Cafe", "Dhaba", "Bites"],
    "Fashion": ["Fashions", "Boutique", "Trends", "Apparel"],
    "Electronics": ["Electronics", "Digital", "Mobiles", "Appliances"],
    "Travel": ["Travels", "Holidays", "Tours", "Cabs"],
    "Utilities & Bills": ["Power Services", "Gas Agency", "Broadband", "Water Works"],
    "Fuel": ["Fuel Station", "Petroleum", "Filling Point", "Energy"],
    "Entertainment": ["Cinemas", "Gaming Zone", "Events", "Play Arena"],
    "Healthcare": ["Pharmacy", "Clinic", "Diagnostics", "Medicals"],
    "Education": ["Academy", "Classes", "Institute", "Learning"],
    "Recharge": ["Recharge Point", "Telecom Hub", "Mobile Store", "Connect"],
}

METHODS = ["UPI", "Debit Card", "Credit Card", "Net Banking", "Wallet"]
BANKS = [f"Bank {c}" for c in "ABCDEFGH"]
BANK_W = np.array([22, 18, 15, 13, 11, 9, 7, 5], dtype=float)

FAILURE_REASONS = {
    "UPI": (["Incorrect UPI PIN", "Insufficient Funds", "Bank Server Unavailable",
             "Transaction Timeout", "Daily Limit Exceeded"], [28, 26, 22, 16, 8]),
    "Debit Card": (["Insufficient Funds", "Incorrect OTP", "Card Declined by Issuer",
                    "Transaction Timeout", "Risk Declined"], [34, 24, 18, 14, 10]),
    "Credit Card": (["Card Declined by Issuer", "Incorrect OTP", "Risk Declined",
                     "Credit Limit Exceeded", "Transaction Timeout"], [26, 24, 20, 18, 12]),
    "Net Banking": (["Bank Server Unavailable", "Session Expired", "Transaction Timeout",
                     "Insufficient Funds", "User Dropped Off"], [32, 22, 20, 14, 12]),
    "Wallet": (["Insufficient Wallet Balance", "Transaction Timeout",
                "Wallet KYC Incomplete", "Risk Declined"], [48, 22, 18, 12]),
}


def make_customers() -> pd.DataFrame:
    ids = [f"CUST{n:05d}" for n in range(1, N_CUSTOMERS + 1)]
    cities = rng.choice(list(CITIES), N_CUSTOMERS, p=CITY_W / CITY_W.sum())
    # ~65% joined before 2025, the rest during the year (gives cohorts to analyse)
    pre = rng.random(N_CUSTOMERS) < 0.65
    signup = np.where(
        pre,
        pd.to_datetime("2022-01-01") + pd.to_timedelta(rng.integers(0, 1096, N_CUSTOMERS), "D"),
        START + pd.to_timedelta(rng.integers(0, 335, N_CUSTOMERS), "D"),
    )
    age = rng.choice(["18-24", "25-34", "35-44", "45-54", "55+"], N_CUSTOMERS,
                     p=[0.22, 0.38, 0.22, 0.12, 0.06])
    kyc = rng.choice(["Full KYC", "Min KYC"], N_CUSTOMERS, p=[0.82, 0.18])
    df = pd.DataFrame({
        "customer_id": ids,
        "signup_date": pd.to_datetime(signup).date,
        "city": cities,
        "state": [CITIES[c] for c in cities],
        "age_group": age,
        "kyc_status": kyc,
    })
    # data-quality: some missing cities / states
    miss = rng.random(N_CUSTOMERS) < 0.015
    df.loc[miss, ["city", "state"]] = None
    return df


def make_merchants() -> pd.DataFrame:
    cats = list(CATEGORIES)
    shares = np.array([CATEGORIES[c][0] for c in cats])
    mcat = rng.choice(cats, N_MERCHANTS, p=shares / shares.sum())
    names, seen = [], set()
    for c in mcat:
        while True:
            nm = f"{rng.choice(NAME_A)} {rng.choice(NAME_B[c])}"
            if nm not in seen:
                break
            nm = f"{nm} {rng.integers(2, 99)}"
            if nm not in seen:
                break
        seen.add(nm)
        names.append(nm)
    cities = rng.choice(list(CITIES), N_MERCHANTS, p=CITY_W / CITY_W.sum())
    mdr = np.round(rng.uniform(0.004, 0.022, N_MERCHANTS), 4)
    return pd.DataFrame({
        "merchant_id": [f"MER{n:04d}" for n in range(1, N_MERCHANTS + 1)],
        "merchant_name": names,
        "category": mcat,
        "city": cities,
        "onboarded_date": (pd.to_datetime("2020-01-01")
                           + pd.to_timedelta(rng.integers(0, 1800, N_MERCHANTS), "D")).date,
        "mdr_rate": mdr,
    })


def make_timestamps(n: int) -> pd.DatetimeIndex:
    days = pd.date_range(START, END.normalize(), freq="D")
    w = np.ones(len(days))
    w *= np.linspace(1.0, 1.45, len(days))                      # steady growth through the year
    w[days.dayofweek >= 5] *= 1.18                               # weekends
    w[days.day <= 5] *= 1.25                                     # salary days
    festive = (days >= "2025-10-01") & (days <= "2025-11-15")    # Dussehra / Diwali season
    w[festive] *= 1.55
    w[(days >= "2025-10-18") & (days <= "2025-10-21")] *= 1.6    # Diwali peak
    w[(days.month == 12) & (days.day >= 20)] *= 1.2              # year-end
    day_idx = rng.choice(len(days), n, p=w / w.sum())

    hour_w = np.array([1.2, .7, .4, .3, .3, .5, 1.2, 2.4, 3.6, 4.2, 4.6, 5.0,
                       5.6, 5.2, 4.8, 4.6, 4.8, 5.4, 6.4, 7.4, 7.8, 7.0, 5.0, 2.6])
    hours = rng.choice(24, n, p=hour_w / hour_w.sum())
    secs = rng.integers(0, 3600, n)
    return (days[day_idx] + pd.to_timedelta(hours, "h") + pd.to_timedelta(secs, "s"))


def make_transactions(customers: pd.DataFrame, merchants: pd.DataFrame) -> pd.DataFrame:
    n = N_TRANSACTIONS
    ts = make_timestamps(n)
    month = ts.month.values
    hour = ts.hour.values

    # customer activity is skewed: a minority of customers do most transactions
    cust_w = rng.pareto(1.6, len(customers)) + 1
    # churn: every customer has a finite active life after signup (or after 1 Jan for
    # existing users); ~35% stay active all year. Gives realistic cohort decay.
    signup_all = pd.to_datetime(customers["signup_date"]).values
    life_start = np.maximum(signup_all, np.datetime64("2025-01-01"))
    lifetime = rng.exponential(160, len(customers)).astype(int)
    churn_date = life_start + lifetime.astype("timedelta64[D]")
    churn_date[rng.random(len(customers)) < 0.35] = np.datetime64("2026-12-31")

    # pick a customer per transaction among customers active on that day
    ts = ts.sort_values()
    day = ts.normalize().values
    cust_idx = np.empty(n, dtype=int)
    for d in np.unique(day):
        rows = np.where(day == d)[0]
        active = (signup_all <= d) & (churn_date > d)
        w = cust_w * active
        cust_idx[rows] = rng.choice(len(customers), len(rows), p=w / w.sum())
    signup = signup_all[cust_idx]
    month, hour = ts.month.values, ts.hour.values

    merch_w = rng.pareto(1.3, len(merchants)) + 1
    merch_idx = rng.choice(len(merchants), n, p=merch_w / merch_w.sum())
    cats = merchants["category"].values[merch_idx]

    med = np.array([CATEGORIES[c][1] for c in cats], dtype=float)
    sig = np.array([CATEGORIES[c][2] for c in cats], dtype=float)
    amount = np.round(rng.lognormal(np.log(med), sig), 2)
    festive = (ts >= "2025-10-01") & (ts <= "2025-11-15")
    amount = np.where(festive & np.isin(cats, ["Electronics", "Fashion"]), amount * 1.35, amount)
    amount = np.clip(amount, 10, 250_000).round(2)

    # payment-method mix shifts towards UPI over the year; big tickets skew to cards
    methods = np.empty(n, dtype=object)
    for i in range(n):
        upi = 0.50 + 0.012 * (month[i] - 1)
        if amount[i] > 20_000:
            p = np.array([0.18, 0.20, 0.42, 0.16, 0.04])
        else:
            u = upi - 0.12 if amount[i] > 5_000 else upi + 0.04
            wallet = 0.01 if amount[i] > 5_000 else 0.06
            rest = (1 - u - wallet) * np.array([0.45, 0.35, 0.20])
            p = np.array([u, *rest, wallet])
        methods[i] = METHODS[rng.choice(5, p=p)]

    banks = rng.choice(BANKS, n, p=BANK_W / BANK_W.sum())
    device = rng.choice(["Android", "iOS", "Web"], n, p=[0.66, 0.19, 0.15])
    device = np.where((methods == "Net Banking") & (rng.random(n) < 0.6), "Web", device)

    # ---- success / failure ----
    base_fail = {"UPI": 0.065, "Debit Card": 0.085, "Credit Card": 0.075,
                 "Net Banking": 0.135, "Wallet": 0.05}
    p_fail = np.array([base_fail[m] for m in methods])
    p_fail = np.where((hour >= 0) & (hour <= 4), p_fail * 1.8, p_fail)          # bank maintenance window
    p_fail = np.where(amount > 50_000, p_fail * 1.6, p_fail)                    # limits / risk
    p_fail = np.where(banks == "Bank F", p_fail * 1.35, p_fail)                 # weak issuer
    outage = (ts.normalize() == pd.Timestamp("2025-06-14")) & (banks == "Bank A") & (hour >= 9) & (hour <= 21)
    p_fail = np.where(outage, 0.80, p_fail)
    p_fail = np.where(festive, p_fail * 1.15, p_fail)                           # load during peak
    failed = rng.random(n) < np.clip(p_fail, 0, 0.95)

    reasons = np.full(n, None, dtype=object)
    for m, (rs, w) in FAILURE_REASONS.items():
        idx = np.where(failed & (methods == m))[0]
        w = np.array(w, dtype=float)
        reasons[idx] = rng.choice(rs, len(idx), p=w / w.sum())
    reasons[failed & outage] = "Bank Server Unavailable"

    # ---- fraud (only among successful payments) ----
    acct_age_days = (ts.values - signup).astype("timedelta64[D]").astype(int)
    p_fraud = np.full(n, 0.0015)
    p_fraud = np.where(amount > 15_000, p_fraud * 4, p_fraud)
    p_fraud = np.where((hour >= 0) & (hour <= 4), p_fraud * 3.5, p_fraud)
    p_fraud = np.where(acct_age_days < 30, p_fraud * 3, p_fraud)
    p_fraud = np.where(device == "Web", p_fraud * 1.8, p_fraud)
    p_fraud = np.where(methods == "Credit Card", p_fraud * 1.7, p_fraud)
    p_fraud = np.where(np.isin(cats, ["Electronics", "Travel"]), p_fraud * 1.6, p_fraud)
    fraud = (~failed) & (rng.random(n) < np.clip(p_fraud, 0, 0.6))

    status = np.where(failed, "FAILED", "SUCCESS").astype(object)
    refunded = (~failed) & (rng.random(n) < 0.018)
    refunded |= fraud & (rng.random(n) < 0.7)  # most confirmed fraud is charged back
    status[refunded] = "REFUNDED"
    pending = rng.random(n) < 0.004
    status[pending] = "PENDING"

    latency = rng.gamma(2.2, 650, n)
    latency = np.where(methods == "Net Banking", latency * 2.4, latency)
    latency = np.where(failed & np.isin(reasons, ["Transaction Timeout", "Bank Server Unavailable"]),
                       latency + rng.uniform(20_000, 30_000, n), latency)

    df = pd.DataFrame({
        "transaction_ts": ts.strftime("%Y-%m-%d %H:%M:%S"),
        "customer_id": customers["customer_id"].values[cust_idx],
        "merchant_id": merchants["merchant_id"].values[merch_idx],
        "amount": amount,
        "currency": "INR",
        "payment_method": methods,
        "issuing_bank": banks,
        "device_type": device,
        "status": status,
        "failure_reason": reasons,
        "is_fraud": fraud.astype(int),
        "processing_time_ms": latency.round().astype(int),
    })
    df = df.sort_values("transaction_ts").reset_index(drop=True)
    df.insert(0, "transaction_id", [f"TXN{i:08d}" for i in range(1, len(df) + 1)])
    return df


def inject_quality_issues(tx: pd.DataFrame) -> pd.DataFrame:
    """Make the raw extract look like a real one: messy and in need of cleaning."""
    tx = tx.copy()
    n = len(tx)
    # inconsistent casing / whitespace in categorical columns
    idx = rng.choice(n, int(n * 0.03), replace=False)
    tx.loc[idx, "payment_method"] = tx.loc[idx, "payment_method"].str.lower() + " "
    idx = rng.choice(n, int(n * 0.01), replace=False)
    tx.loc[idx, "status"] = tx.loc[idx, "status"].str.lower()
    # missing device type
    tx.loc[rng.choice(n, int(n * 0.008), replace=False), "device_type"] = None
    # zero / negative amounts (system test entries and reversals logged wrongly)
    tx.loc[rng.choice(n, 60, replace=False), "amount"] = 0
    bad = rng.choice(n, 35, replace=False)
    tx.loc[bad, "amount"] = -tx.loc[bad, "amount"]
    # timestamps in the future (clock skew on a terminal)
    tx.loc[rng.choice(n, 25, replace=False), "transaction_ts"] = "2026-03-15 10:00:00"
    # duplicate rows from a retried export (~0.6%)
    dups = tx.sample(frac=0.006, random_state=SEED)
    tx = pd.concat([tx, dups]).sample(frac=1, random_state=SEED).reset_index(drop=True)
    return tx


def main() -> None:
    RAW.mkdir(parents=True, exist_ok=True)
    customers = make_customers()
    merchants = make_merchants()
    tx = inject_quality_issues(make_transactions(customers, merchants))
    customers.to_csv(RAW / "customers.csv", index=False)
    merchants.to_csv(RAW / "merchants.csv", index=False)
    tx.to_csv(RAW / "transactions.csv", index=False)
    print(f"customers: {len(customers):,}  merchants: {len(merchants):,}  transactions: {len(tx):,}")


if __name__ == "__main__":
    main()
