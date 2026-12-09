"""
Run every named SQL query, save results to reports/query_results/, and draw the charts
in reports/figures/.

Usage:  python python/analysis.py      (run etl.py first)
"""
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.ticker as mtick
import numpy as np
import pandas as pd

from db import ROOT, SQL_DIR, connect, named_queries

OUT = ROOT / "reports" / "query_results"
FIG = ROOT / "reports" / "figures"

INK = "#1f2933"
MUTED = "#7b8794"
GRID = "#e4e7eb"
PRIMARY = "#2563eb"
ACCENT = "#f59e0b"
BAD = "#dc2626"
SERIES = ["#2563eb", "#0d9488", "#f59e0b", "#9333ea", "#64748b"]

plt.rcParams.update({
    "figure.dpi": 130, "savefig.bbox": "tight", "font.size": 10,
    "axes.edgecolor": GRID, "axes.labelcolor": INK, "axes.titlecolor": INK,
    "axes.titlesize": 12, "axes.titleweight": "bold", "axes.titlelocation": "left",
    "axes.spines.top": False, "axes.spines.right": False,
    "axes.grid": True, "axes.axisbelow": True, "grid.color": GRID, "grid.linewidth": 0.8,
    "xtick.color": MUTED, "ytick.color": MUTED, "legend.frameon": False,
})


def crore(x, _=None):
    return f"₹{x / 1e7:.1f} Cr"


def lakh(x, _=None):
    return f"₹{x / 1e5:.0f} L"


def run_all_queries(con) -> dict[str, pd.DataFrame]:
    OUT.mkdir(parents=True, exist_ok=True)
    results = {}
    for f in sorted(SQL_DIR.glob("0[3-9]_*.sql")):
        for name, sql in named_queries(f.name).items():
            df = pd.read_sql_query(sql, con)
            df.to_csv(OUT / f"{name}.csv", index=False)
            results[name] = df
            print(f"  {f.name:<38} {name:<28} {len(df):>5} rows")
    return results


def save(fig, name):
    FIG.mkdir(parents=True, exist_ok=True)
    fig.savefig(FIG / f"{name}.png", facecolor="white")
    plt.close(fig)


def chart_monthly(r):
    m = r["monthly_trend"]
    fig, ax = plt.subplots(figsize=(10, 4.2))
    labels = pd.to_datetime(m["month"]).dt.strftime("%b")
    ax.bar(labels, m["gmv_inr"], color=PRIMARY, width=0.62)
    ax.yaxis.set_major_formatter(mtick.FuncFormatter(crore))
    ax.set_title("Monthly GMV grew through the year, peaking in the Oct–Nov festive season")
    ax2 = ax.twinx()
    ax2.plot(labels, m["success_rate_pct"], color=ACCENT, marker="o", lw=2)
    ax2.set_ylim(85, 95)
    ax2.yaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax2.grid(False)
    ax2.spines["right"].set_visible(True)
    ax2.set_ylabel("Success rate", color=ACCENT)
    ax.set_ylabel("GMV (successful payments)")
    save(fig, "01_monthly_gmv_success_rate")


def chart_daily(r):
    d = r["daily_gmv_with_7d_avg"]
    d["txn_date"] = pd.to_datetime(d["txn_date"])
    fig, ax = plt.subplots(figsize=(11, 3.8))
    ax.plot(d["txn_date"], d["gmv_inr"], color=GRID, lw=1, label="Daily GMV")
    ax.plot(d["txn_date"], d["gmv_7d_avg_inr"], color=PRIMARY, lw=2, label="7-day average")
    ax.axvspan(pd.Timestamp("2025-10-01"), pd.Timestamp("2025-11-15"), color=ACCENT, alpha=0.12)
    ax.text(pd.Timestamp("2025-10-03"), ax.get_ylim()[1] * 0.92, "Festive season", color=ACCENT, fontsize=9)
    ax.yaxis.set_major_formatter(mtick.FuncFormatter(lakh))
    ax.set_title("Daily GMV: salary-day bumps every month, a sustained festive surge in Q4")
    ax.legend(loc="upper left")
    save(fig, "02_daily_gmv_trend")


def chart_method_share(r):
    s = r["method_share_by_month"].pivot(index="month", columns="payment_method", values="share_pct")
    order = ["UPI", "Debit Card", "Credit Card", "Net Banking", "Wallet"]
    s = s[order]
    x = pd.to_datetime(s.index).strftime("%b")
    fig, ax = plt.subplots(figsize=(10, 4.2))
    ax.stackplot(x, s.T.values, labels=order, colors=SERIES, alpha=0.9)
    ax.set_ylim(0, 100)
    ax.yaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.set_title(f"UPI share of attempts rose from {s['UPI'].iloc[0]:.0f}% to {s['UPI'].iloc[-1]:.0f}% during 2025")
    ax.legend(loc="upper left", bbox_to_anchor=(1, 1))
    ax.grid(False)
    save(fig, "03_payment_method_mix")


def chart_method_success(r):
    p = r["payment_method_summary"].sort_values("success_rate_pct")
    fig, ax = plt.subplots(figsize=(8, 3.6))
    colors = [BAD if v == p["success_rate_pct"].min() else PRIMARY for v in p["success_rate_pct"]]
    ax.barh(p["payment_method"], p["success_rate_pct"], color=colors)
    for y, v in enumerate(p["success_rate_pct"]):
        ax.text(v + 0.15, y, f"{v:.1f}%", va="center", color=INK)
    ax.set_xlim(80, 97)
    ax.xaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.set_title("Net Banking has the lowest payment success rate")
    ax.grid(axis="y", visible=False)
    save(fig, "04_success_rate_by_method")


def chart_hourly_success(r):
    h = r["success_rate_by_hour"]
    fig, ax = plt.subplots(figsize=(10, 3.8))
    ax.axvspan(-0.5, 4.5, color=BAD, alpha=0.08)
    ax.text(0, h["success_rate_pct"].min() - 0.3, "Bank maintenance\nwindow", color=BAD, fontsize=9, va="top")
    ax.plot(h["txn_hour"], h["success_rate_pct"], color=PRIMARY, marker="o", lw=2)
    ax.set_xticks(range(0, 24, 2))
    ax.set_xlabel("Hour of day")
    ax.yaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.set_title("Success rate drops sharply between midnight and 5 AM")
    save(fig, "05_success_rate_by_hour")


def chart_failure_reasons(r):
    f = (r["failure_reasons"].groupby("failure_reason", as_index=False)["failures"].sum()
         .sort_values("failures"))
    fig, ax = plt.subplots(figsize=(8.5, 4.6))
    ax.barh(f["failure_reason"], f["failures"], color=PRIMARY)
    ax.set_title("Top failure reasons across all payment methods")
    ax.set_xlabel("Failed transactions")
    ax.grid(axis="y", visible=False)
    save(fig, "06_failure_reasons")


def chart_heatmap(r):
    h = r["hour_by_weekday_heatmap"].pivot(index="day_of_week", columns="txn_hour", values="attempts")
    h = h.reindex([1, 2, 3, 4, 5, 6, 0])
    fig, ax = plt.subplots(figsize=(11, 3.4))
    im = ax.imshow(h.values, aspect="auto", cmap="Blues")
    ax.set_yticks(range(7), ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
    ax.set_xticks(range(0, 24, 2), range(0, 24, 2))
    ax.set_xlabel("Hour of day")
    ax.grid(False)
    ax.set_title("Transaction volume peaks 7–10 PM, heaviest on weekends")
    fig.colorbar(im, ax=ax, label="Attempts", fraction=0.025)
    save(fig, "07_hour_weekday_heatmap")


def chart_cohort(r):
    c = r["cohort_retention"]
    c = c[c["cohort_month"] <= "2025-10"]
    p = c.pivot(index="cohort_month", columns="month_offset", values="retention_pct")
    fig, ax = plt.subplots(figsize=(10, 4.6))
    im = ax.imshow(p.values, aspect="auto", cmap="Blues", vmin=0, vmax=100)
    ax.set_yticks(range(len(p)), pd.to_datetime(p.index).strftime("%b %Y"))
    ax.set_xticks(range(p.shape[1]), [f"M{i}" for i in p.columns])
    for i in range(p.shape[0]):
        for j in range(p.shape[1]):
            v = p.values[i, j]
            if not np.isnan(v):
                ax.text(j, i, f"{v:.0f}", ha="center", va="center", fontsize=8,
                        color="white" if v > 55 else INK)
    ax.grid(False)
    ax.set_title("Monthly retention of customers who joined in 2025 (% of cohort active)")
    save(fig, "08_cohort_retention")


def chart_rfm(r):
    s = r["rfm_segments"].sort_values("pct_gmv")
    y = np.arange(len(s))
    fig, ax = plt.subplots(figsize=(9, 4))
    ax.barh(y - 0.2, s["pct_customers"], height=0.38, color=MUTED, label="% of customers")
    ax.barh(y + 0.2, s["pct_gmv"], height=0.38, color=PRIMARY, label="% of GMV")
    ax.set_yticks(y, s["segment"])
    ax.xaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.legend(loc="lower right")
    ax.grid(axis="y", visible=False)
    ax.set_title("RFM segments: share of customers vs share of GMV")
    save(fig, "09_rfm_segments")


def chart_pareto(r):
    p = r["merchant_pareto"]
    n80 = int((p["cumulative_pct_gmv"] < 80).sum() + 1)
    fig, ax = plt.subplots(figsize=(9, 3.8))
    ax.plot(100 * p["merchant_rank"] / len(p), p["cumulative_pct_gmv"], color=PRIMARY, lw=2)
    ax.axhline(80, color=MUTED, ls="--", lw=1)
    ax.axvline(100 * n80 / len(p), color=MUTED, ls="--", lw=1)
    ax.set_xlabel("% of merchants (ranked by GMV)")
    ax.set_ylabel("Cumulative % of GMV")
    ax.xaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.yaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.set_title(f"{n80} of {len(p)} merchants ({100 * n80 / len(p):.0f}%) generate 80% of GMV")
    save(fig, "10_merchant_pareto")


def chart_fraud(r):
    f = r["fraud_by_dimension"]
    keep = {("Amount", ">= 15k"), ("Time of day", "00-05 (late night)"), ("Account age", "< 30 days"),
            ("Device", "Web"), ("Payment method", "Credit Card"), ("Category", "Electronics"),
            ("Category", "Travel"), ("Payment method", "UPI"), ("Amount", "< 5k")}
    f = f[[(d, v) in keep for d, v in zip(f["dimension"], f["value"])]].sort_values("lift")
    labels = f["dimension"] + ": " + f["value"]
    fig, ax = plt.subplots(figsize=(9, 4.2))
    ax.barh(labels, f["lift"], color=[BAD if v >= 1.5 else MUTED for v in f["lift"]])
    ax.axvline(1, color=INK, lw=1)
    for y, v in enumerate(f["lift"]):
        ax.text(v + 0.05, y, f"{v:.1f}x", va="center", color=INK)
    ax.set_xlabel("Fraud rate relative to average (1.0x = average)")
    ax.grid(axis="y", visible=False)
    ax.set_title("Fraud concentrates in high-value, late-night and new-account payments")
    save(fig, "11_fraud_risk_lift")


def main():
    con = connect()
    print("running queries")
    r = run_all_queries(con)
    con.close()
    print("drawing charts")
    for fn in (chart_monthly, chart_daily, chart_method_share, chart_method_success,
               chart_hourly_success, chart_failure_reasons, chart_heatmap, chart_cohort,
               chart_rfm, chart_pareto, chart_fraud):
        fn(r)
    print(f"done -> {FIG.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
