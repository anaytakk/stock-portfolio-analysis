"""
export.py — Export analytics views to CSV for Tableau
======================================================
Tableau Public cannot connect directly to Postgres, so this
script runs each analytical view and saves the result as a
CSV file in a ./data folder. Point Tableau Public at those CSVs.
 
Run it the same way as ingest.py (venv active, .env present):
    python3 export.py
 
Re-run anytime you refresh the data (re-run ingest.py first)
to regenerate all the CSVs in one shot.
"""
 
import os
import sys
 
import pandas as pd
from dotenv import load_dotenv
from sqlalchemy import create_engine
 
# Each view -> the CSV filename it should be written to.
# daily_prices and tickers are raw tables, included so Tableau
# has the underlying data and sector labels available too.
EXPORTS = {
    "tickers": "tickers.csv",
    "daily_prices": "daily_prices.csv",
    "daily_returns": "daily_returns.csv",
    "cumulative_returns": "cumulative_returns.csv",
    "rolling_volatility": "rolling_volatility.csv",
    "drawdown": "drawdown.csv",
    "risk_return_summary": "risk_return_summary.csv",
    "return_correlations": "return_correlations.csv",
}
 
OUTPUT_DIR = "data"
 
 
def get_engine():
    load_dotenv()
    url = os.getenv("DATABASE_URL")
    if not url:
        sys.exit("ERROR: DATABASE_URL not found. Create a .env file.")
    if url.startswith("postgresql://"):
        url = url.replace("postgresql://", "postgresql+psycopg2://", 1)
    return create_engine(url)
 
 
def main():
    engine = get_engine()
    os.makedirs(OUTPUT_DIR, exist_ok=True)
 
    for source, filename in EXPORTS.items():
        # For correlations and risk_return we want everything;
        # for the big per-day views we also take everything since
        # 12k rows is tiny. A simple SELECT * is fine throughout.
        df = pd.read_sql(f"SELECT * FROM {source}", engine)
        path = os.path.join(OUTPUT_DIR, filename)
        df.to_csv(path, index=False)
        print(f"  {source:22s} -> {path}  ({len(df):,} rows)")
 
    print(f"\nDone. {len(EXPORTS)} CSVs written to ./{OUTPUT_DIR}/")
    print("Point Tableau Public at these files to build the dashboard.")
 
 
if __name__ == "__main__":
    main()