-- ============================================================
-- Stock Portfolio Analytics — Database Schema
-- Run this once in DBeaver against your Supabase database
-- before running the Python ingestion script.
-- ============================================================
 
-- Drop existing tables if you ever want a clean re-run.
-- (Comment these out if you want to preserve data.)
DROP TABLE IF EXISTS daily_prices;
DROP TABLE IF EXISTS tickers;
 
-- ------------------------------------------------------------
-- tickers: one row per stock, with its sector/theme label.
-- This is the "dimension" table — descriptive attributes.
-- ------------------------------------------------------------
CREATE TABLE tickers (
    symbol      TEXT PRIMARY KEY,          -- e.g. 'NVDA'
    company     TEXT NOT NULL,             -- e.g. 'Nvidia Corporation'
    sector      TEXT NOT NULL,             -- e.g. 'AI', 'Big Tech', 'Banking', 'Energy', 'Quantum', 'Benchmark'
    is_benchmark BOOLEAN NOT NULL DEFAULT FALSE
);
 
-- ------------------------------------------------------------
-- daily_prices: one row per ticker per trading day.
-- This is the "fact" table — the actual time-series data.
-- ------------------------------------------------------------
CREATE TABLE daily_prices (
    symbol      TEXT NOT NULL REFERENCES tickers(symbol),
    trade_date  DATE NOT NULL,
    open        NUMERIC(14, 4),
    high        NUMERIC(14, 4),
    low         NUMERIC(14, 4),
    close       NUMERIC(14, 4),            -- adjusted close (splits/dividends accounted for)
    volume      BIGINT,
    PRIMARY KEY (symbol, trade_date)       -- composite key prevents duplicate rows
);
 
-- Index to speed up the common "all prices for one ticker, ordered by date" query
-- that the window-function analytics rely on.
CREATE INDEX idx_daily_prices_symbol_date ON daily_prices (symbol, trade_date);
 