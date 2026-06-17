# Stock Portfolio Analytics — SQL + Tableau Pipeline
 
An end-to-end financial data pipeline that ingests three years of daily market data, models it in PostgreSQL with a layered set of analytical SQL views, and visualizes portfolio risk and return in an interactive Tableau dashboard.
 
**[View the live dashboard on Tableau Public →](https://public.tableau.com/app/profile/anay.takkallapalli/viz/stockportfolioanalysis_17816445669200/Dashboard1)**
 
---
 
## Overview
 
This project tracks a 16-stock portfolio spanning five themes — AI, Big Tech, Banking, Energy, and Quantum computing — benchmarked against the S&P 500 (SPY). It pulls daily price history from Yahoo Finance, loads it into a hosted PostgreSQL database, computes risk and return metrics using analytical SQL, and presents the findings as a four-panel dashboard.
 
The goal was to build a complete, reproducible pipeline rather than a one-off analysis: raw data ingestion, a normalized relational schema, a reusable analytics layer, and a presentation layer that anyone can view.
 
## Architecture
 
```
Yahoo Finance API  ->  Python (ingest)  ->  PostgreSQL  ->  SQL views  ->  CSV export  ->  Tableau Public
```
 
1. **Ingestion** (`ingest.py`) — pulls 3 years of split/dividend-adjusted daily prices via `yfinance` and loads them into PostgreSQL using SQLAlchemy.
2. **Storage** (`schema.sql`) — a normalized schema: a `tickers` dimension table (symbol, company, sector) and a `daily_prices` fact table (one row per stock per trading day) with a composite primary key preventing duplicate rows.
3. **Analytics** (`analytics.sql`) — six layered SQL views that transform raw prices into financial metrics (see below).
4. **Export** (`export.py`) — runs each view and writes the results to CSV, since Tableau Public reads flat files rather than connecting live to a database.
5. **Visualization** — a Tableau Public dashboard built on the exported CSVs.
## Database & SQL
 
The analytics layer is a chain of views, each building on the previous one:
 
| View | What it computes | SQL technique |
|------|-----------------|---------------|
| `daily_returns` | Daily % return per stock | `LAG()` window function |
| `cumulative_returns` | Growth of $1 invested over time | Running product via `EXP(SUM(LN(...)))` |
| `rolling_volatility` | 30-day annualized volatility | Rolling-window `STDDEV()` |
| `drawdown` | % decline from each stock's running peak | Running-max window (`MAX() OVER`) |
| `risk_return_summary` | Per-stock annualized return, volatility, Sharpe ratio | Grouped aggregation, geometric-mean annualization |
| `return_correlations` | Pairwise correlation between all stocks | Self-join + `CORR()` |
 
Techniques demonstrated: window functions (`LAG`, running `SUM`/`MAX`, rolling `STDDEV`), CTEs and view layering, the log-sum-exp trick for cumulative products, geometric-mean return annualization, and a self-join correlation matrix.
 
## Dashboard
 
The Tableau dashboard presents four panels, each carrying a distinct takeaway:
 
- **Growth of $1 Invested vs. S&P 500** — cumulative growth per stock against the benchmark.
- **Risk vs. Return by Sector** — a scatter of annualized return against annualized volatility, colored by sector.
- **Return Correlation Matrix** — a heatmap of how closely stocks move together.
- **30-Day Rolling Volatility** — how each stock's risk evolved over time.
## Key findings
 
- **Highest raw return ≠ best investment.** The quantum names (RGTI, QBTS) posted the largest cumulative gains but also the highest volatility. On a risk-adjusted basis (Sharpe ratio), Goldman Sachs and the banking names led — steadier returns per unit of risk.
- **Risk-adjusted vs. the benchmark.** Several names (GS, JPM, GOOGL, PLTR, NVDA) beat the S&P 500's Sharpe ratio; others delivered raw gains only by taking on far more risk.
- **Diversification is visible.** Energy (XOM) shows near-zero or slightly negative correlation with the tech names — the kind of uncorrelated holding that reduces overall portfolio risk.
- **Sector clustering.** The correlation matrix surfaces clear clusters: oil names move together, AI/semiconductor names move together, and quantum names track each other.
## Tech stack
 
- **Python** — `yfinance`, `pandas`, `SQLAlchemy`, `psycopg2`
- **PostgreSQL** — hosted on Supabase
- **Tableau Public** — dashboard and publishing
- **DBeaver** — SQL development
## Running it yourself
 
1. Create a PostgreSQL database (e.g. a free Supabase project) and copy `.env.example` to `.env`, filling in your connection string.
2. Install dependencies:
```bash
   python -m venv venv
   source venv/bin/activate
   pip install -r requirements.txt
```
3. Create the schema by running `schema.sql` against your database.
4. Load the data: `python ingest.py`
5. Build the analytics views by running `analytics.sql`.
6. Export to CSV: `python export.py`
7. Open the CSVs in Tableau to build or refresh the dashboard.
## Notes
 
- Prices are split/dividend-adjusted, so returns reflect total return rather than raw price moves.
- Cumulative growth is anchored to the first date in the data window; all "growth multiple" figures are relative to that start date.
