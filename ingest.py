"""
ingest.py — Stock Portfolio Analytics ingestion script
========================================================
Pulls 3 years of daily price data from Yahoo Finance via yfinance
and loads it into your Supabase Postgres database.

SETUP (run these in your terminal, inside your project folder):
    python -m venv venv
    source venv/bin/activate          # on Windows: venv\\Scripts\\activate
    pip install yfinance pandas sqlalchemy psycopg2-binary python-dotenv

Then create a file named ".env" in the same folder (see .env.example),
make sure you've already run schema.sql in DBeaver, and run:
    python ingest.py
"""

import os
import sys
from datetime import date, timedelta

import pandas as pd
import yfinance as yf
from dotenv import load_dotenv
from sqlalchemy import create_engine, text

# ------------------------------------------------------------
# 1. Portfolio definition — symbol -> (company name, sector)
# ------------------------------------------------------------
PORTFOLIO = {
    # AI
    "NVDA": ("Nvidia Corporation", "AI"),
    "PLTR": ("Palantir Technologies", "AI"),
    "AMD":  ("Advanced Micro Devices", "AI"),
    # Big Tech
    "AAPL": ("Apple Inc.", "Big Tech"),
    "MSFT": ("Microsoft Corporation", "Big Tech"),
    "GOOGL": ("Alphabet Inc.", "Big Tech"),
    # Banking
    "JPM":  ("JPMorgan Chase & Co.", "Banking"),
    "GS":   ("Goldman Sachs Group", "Banking"),
    "BAC":  ("Bank of America Corp.", "Banking"),
    # Energy
    "XOM":  ("Exxon Mobil Corporation", "Energy"),
    "CVX":  ("Chevron Corporation", "Energy"),
    "COP":  ("ConocoPhillips", "Energy"),
    # Quantum
    "IONQ": ("IonQ Inc.", "Quantum"),
    "RGTI": ("Rigetti Computing", "Quantum"),
    "QBTS": ("D-Wave Quantum Inc.", "Quantum"),
}

BENCHMARK = {
    "SPY": ("SPDR S&P 500 ETF Trust", "Benchmark"),
}

YEARS_BACK = 3


def get_engine():
    """Build a SQLAlchemy engine from the DATABASE_URL in your .env file."""
    load_dotenv()
    url = os.getenv("DATABASE_URL")
    if not url:
        sys.exit(
            "ERROR: DATABASE_URL not found. Create a .env file (see .env.example)."
        )
    # SQLAlchemy wants the 'postgresql+psycopg2://' prefix; tolerate either form.
    if url.startswith("postgresql://"):
        url = url.replace("postgresql://", "postgresql+psycopg2://", 1)
    return create_engine(url)


def load_tickers(engine):
    """Insert the ticker dimension rows (idempotent: skips ones already present)."""
    rows = []
    for sym, (company, sector) in {**PORTFOLIO, **BENCHMARK}.items():
        rows.append(
            {
                "symbol": sym,
                "company": company,
                "sector": sector,
                "is_benchmark": sym in BENCHMARK,
            }
        )

    with engine.begin() as conn:
        for r in rows:
            conn.execute(
                text(
                    """
                    INSERT INTO tickers (symbol, company, sector, is_benchmark)
                    VALUES (:symbol, :company, :sector, :is_benchmark)
                    ON CONFLICT (symbol) DO UPDATE
                        SET company = EXCLUDED.company,
                            sector  = EXCLUDED.sector,
                            is_benchmark = EXCLUDED.is_benchmark
                    """
                ),
                r,
            )
    print(f"Loaded {len(rows)} tickers into the tickers table.")


def fetch_prices():
    """Download daily price history for every symbol from Yahoo Finance."""
    symbols = list(PORTFOLIO.keys()) + list(BENCHMARK.keys())
    start = date.today() - timedelta(days=YEARS_BACK * 365)

    print(f"Downloading {len(symbols)} symbols from {start} to today...")
    # auto_adjust=True gives split/dividend-adjusted prices in the 'Close' column.
    raw = yf.download(
        symbols,
        start=start.isoformat(),
        auto_adjust=True,
        group_by="ticker",
        progress=True,
    )

    frames = []
    for sym in symbols:
        try:
            df = raw[sym].copy()
        except KeyError:
            print(f"  WARNING: no data returned for {sym}, skipping.")
            continue
        df = df.reset_index()
        df = df.rename(
            columns={
                "Date": "trade_date",
                "Open": "open",
                "High": "high",
                "Low": "low",
                "Close": "close",
                "Volume": "volume",
            }
        )
        df["symbol"] = sym
        df = df[["symbol", "trade_date", "open", "high", "low", "close", "volume"]]
        df = df.dropna(subset=["close"])  # drop days with no close price
        frames.append(df)
        print(f"  {sym}: {len(df)} rows ({df['trade_date'].min().date()} -> {df['trade_date'].max().date()})")

    if not frames:
        sys.exit("ERROR: no price data fetched for any symbol.")
    return pd.concat(frames, ignore_index=True)


def load_prices(engine, prices: pd.DataFrame):
    """Wipe and reload the daily_prices table from the freshly fetched data."""
    with engine.begin() as conn:
        conn.execute(text("TRUNCATE TABLE daily_prices"))
    prices.to_sql("daily_prices", engine, if_exists="append", index=False, chunksize=5000)
    print(f"Loaded {len(prices):,} price rows into daily_prices.")


def main():
    engine = get_engine()
    load_tickers(engine)
    prices = fetch_prices()
    load_prices(engine, prices)
    print("\nDone. Your database is populated and ready for SQL analytics.")


if __name__ == "__main__":
    main()
