"""
One command to rebuild everything:
    python run_pipeline.py

generate data -> ETL + cleaning (SQL) -> analysis queries + charts -> Power BI export
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
STEPS = ["generate_data.py", "etl.py", "analysis.py", "export_powerbi.py"]

for step in STEPS:
    print(f"\n=== {step} ===")
    subprocess.run([sys.executable, step], cwd=ROOT / "python", check=True)
print("\nPipeline finished.")
