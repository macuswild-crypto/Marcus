"""Free market data via Yahoo Finance (yfinance) — no API key required.

Verified working 1h symbols (others like XAUUSD=X return no data):
    BTC-USD  -> Bitcoin (24/7)
    GC=F     -> Gold futures   (tracks XAUUSD spot closely)
    SI=F     -> Silver futures (tracks XAGUSD spot closely)
"""

from __future__ import annotations

import pandas as pd
import yfinance as yf

# How much history to request per intraday interval (must comfortably exceed
# the longest indicator lookback, e.g. EMA200, plus the 4H-bias scan).
_INTERVAL_PERIOD = {
    "1m": "7d",
    "5m": "60d",
    "15m": "60d",
    "30m": "60d",
    "60m": "180d",
    "1h": "180d",
    "90m": "60d",
    "1d": "2y",
}


def fetch_ohlc(symbol: str, interval: str) -> pd.DataFrame:
    """Return a UTC-indexed OHLC DataFrame with lowercase columns.

    The index is tz-naive UTC. The most recent row may be a still-forming
    candle; callers that need closed candles only should drop the last row.
    """
    period = _INTERVAL_PERIOD.get(interval, "180d")
    df = yf.download(
        symbol,
        interval=interval,
        period=period,
        auto_adjust=False,
        progress=False,
        threads=False,
    )

    if df is None or len(df) == 0:
        return pd.DataFrame(columns=["open", "high", "low", "close"])

    # yfinance may return MultiIndex columns (('Close','BTC-USD')); flatten.
    if isinstance(df.columns, pd.MultiIndex):
        df.columns = df.columns.get_level_values(0)

    df = df.rename(columns=str.lower)
    df = df[["open", "high", "low", "close"]].dropna()

    if df.index.tz is not None:
        df.index = df.index.tz_convert("UTC").tz_localize(None)

    return df


def resample_4h(df_1h: pd.DataFrame) -> pd.DataFrame:
    """Aggregate 1h OHLC into 4H candles aligned to 00:00 UTC."""
    if df_1h is None or df_1h.empty:
        return pd.DataFrame(columns=["open", "high", "low", "close"])

    agg = {"open": "first", "high": "max", "low": "min", "close": "last"}
    df_4h = df_1h.resample("4h").agg(agg).dropna()
    return df_4h
