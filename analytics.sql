-- ============================================================
-- Stock Portfolio Analytics — SQL Analytics Layer
-- ============================================================
-- A layered set of analytical views built on top of the
-- daily_prices fact table. Each view builds on the previous
-- one. Run this file in DBeaver against the Supabase database
-- after schema.sql has been run and ingest.py has loaded data.

-- ============================================================


-- ============================================================
-- View 1: daily_returns
-- One row per stock per day, with that day's % return.
-- Uses LAG() to grab the previous trading day's close, then
-- computes today's close / yesterday's close - 1.
-- The first trading day per stock has a NULL return (no prior
-- day to compare against), which is expected.
-- ============================================================
CREATE OR REPLACE VIEW daily_returns AS
SELECT
    p.symbol,
    p.trade_date,
    p.close,
    LAG(p.close) OVER (
        PARTITION BY p.symbol
        ORDER BY p.trade_date
    ) AS prev_close,
    (p.close / LAG(p.close) OVER (
        PARTITION BY p.symbol
        ORDER BY p.trade_date
    ) - 1) AS daily_return
FROM daily_prices p;


-- ============================================================
-- View 2: cumulative_returns
-- Growth of a $1 investment in each stock over time.
-- Cumulative return is a running PRODUCT of (1 + daily_return).
-- Postgres has no PRODUCT() window function, so we use the
-- logarithm identity:  product(x) = exp(sum(ln(x)))
-- applied as a running SUM window.
--   growth_multiple = 1.0 -> breakeven
--                   = 2.5 -> money grew 2.5x
--                   = 0.8 -> lost 20%
-- ============================================================
CREATE OR REPLACE VIEW cumulative_returns AS
SELECT
    symbol,
    trade_date,
    daily_return,
    EXP(SUM(LN(1 + daily_return)) OVER (
        PARTITION BY symbol
        ORDER BY trade_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    )) AS growth_multiple
FROM daily_returns
WHERE daily_return IS NOT NULL;

-- View 3: rolling_volatility
-- 30-trading-day rolling volatility, annualized.
-- Volatility = standard deviation of daily returns over a
-- trailing 30-day window. Annualized by multiplying by
-- sqrt(252) (≈ number of trading days per year), the standard
-- convention for scaling daily vol to yearly terms.
-- Higher = more risk / bigger price swings.
-- ============================================================
CREATE OR REPLACE VIEW rolling_volatility AS
SELECT
    symbol,
    trade_date,
    daily_return,
    STDDEV(daily_return) OVER (
        PARTITION BY symbol
        ORDER BY trade_date
        ROWS BETWEEN 29 PRECEDING AND CURRENT ROW
    ) * SQRT(252) AS annualized_volatility_30d
FROM daily_returns
WHERE daily_return IS NOT NULL;

-- ============================================================
-- View 4: drawdown
-- For each stock on each day: how far below its all-time peak
-- (within the data window) is it right now?
-- Logic: track the running maximum of growth_multiple up to
-- each day (the "high-water mark"), then measure the current
-- value's % decline from that peak.
--   drawdown = 0      -> at a new all-time high
--   drawdown = -0.35  -> currently down 35% from the peak
-- The most negative value a stock ever reaches is its
-- "max drawdown" — a key downside-risk measure.
-- ============================================================
CREATE OR REPLACE VIEW drawdown AS
SELECT
    symbol,
    trade_date,
    growth_multiple,
    MAX(growth_multiple) OVER (
        PARTITION BY symbol
        ORDER BY trade_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_peak,
    growth_multiple / MAX(growth_multiple) OVER (
        PARTITION BY symbol
        ORDER BY trade_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) - 1 AS drawdown
FROM cumulative_returns;

-- ============================================================
-- View 5: risk_return_summary
-- ONE row per stock summarizing the full window:
--   - annualized_return: geometric mean daily return, annualized
--   - annualized_volatility: stddev of daily returns * sqrt(252)
--   - sharpe_ratio: return / volatility (risk-adjusted return;
--     simplified with a 0% risk-free rate)
-- This is the data behind the risk-return scatter plot.
-- ============================================================
CREATE OR REPLACE VIEW risk_return_summary AS
SELECT
    r.symbol,
    t.company,
    t.sector,
    t.is_benchmark,
    COUNT(*) AS trading_days,
    EXP(AVG(LN(1 + r.daily_return)) * 252) - 1 AS annualized_return,
    STDDEV(r.daily_return) * SQRT(252) AS annualized_volatility,
    (EXP(AVG(LN(1 + r.daily_return)) * 252) - 1)
        / NULLIF(STDDEV(r.daily_return) * SQRT(252), 0) AS sharpe_ratio
FROM daily_returns r
JOIN tickers t USING (symbol)
WHERE r.daily_return IS NOT NULL
GROUP BY r.symbol, t.company, t.sector, t.is_benchmark;


-- ============================================================
-- View 6: return_correlations
-- Pairwise correlation of daily returns between every pair of
-- stocks. Feeds the correlation heatmap.
-- Self-joins daily_returns to itself on trade_date so each row
-- pairs two symbols' returns on the same day, then uses CORR()
-- to compute the correlation coefficient per pair.
--   corr ~  1  -> move together tightly
--   corr ~  0  -> unrelated
--   corr < 0   -> move in opposite directions
-- ============================================================
CREATE OR REPLACE VIEW return_correlations AS
SELECT
    a.symbol AS symbol_a,
    b.symbol AS symbol_b,
    CORR(a.daily_return, b.daily_return) AS correlation,
    COUNT(*) AS overlapping_days
FROM daily_returns a
JOIN daily_returns b
    ON a.trade_date = b.trade_date
WHERE a.daily_return IS NOT NULL
  AND b.daily_return IS NOT NULL
GROUP BY a.symbol, b.symbol;