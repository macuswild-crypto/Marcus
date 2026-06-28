"""Technical indicators that mirror MetaTrader 5's built-in calculations.

MT5 uses Wilder's smoothing (a.k.a. SMMA / RMA) inside iRSI and iADX, and a
standard exponential moving average inside iMA(MODE_EMA). We reproduce those
here so the interim alerts line up with what EA_Sinai sees on the chart.
"""

from __future__ import annotations

import numpy as np
import pandas as pd


def rma(series: pd.Series, period: int) -> pd.Series:
    """Wilder's moving average (RMA / SMMA).

    Equivalent to an EMA with alpha = 1/period. This is what MT5 uses
    internally for RSI gain/loss and for the ADX DM/TR smoothing.
    """
    return series.ewm(alpha=1.0 / period, adjust=False).mean()


def ema(series: pd.Series, period: int) -> pd.Series:
    """Exponential moving average (matches MT5 iMA MODE_EMA)."""
    return series.ewm(span=period, adjust=False).mean()


def rsi_wilder(close: pd.Series, period: int) -> pd.Series:
    """Relative Strength Index using Wilder smoothing (matches MT5 iRSI)."""
    delta = close.diff()
    gain = delta.clip(lower=0.0)
    loss = (-delta).clip(lower=0.0)

    avg_gain = rma(gain, period)
    avg_loss = rma(loss, period)

    rs = avg_gain / avg_loss.replace(0.0, np.nan)
    rsi = 100.0 - (100.0 / (1.0 + rs))
    # When there are no losses, RSI is defined as 100.
    rsi = rsi.where(avg_loss != 0.0, 100.0)
    return rsi


def adx_wilder(high: pd.Series, low: pd.Series, close: pd.Series, period: int) -> pd.Series:
    """Average Directional Index using Wilder smoothing (matches MT5 iADX).

    Returns the ADX main line only (EA_Sinai reads buffer 0 / MAIN_LINE).
    """
    up_move = high.diff()
    down_move = -low.diff()

    plus_dm = np.where((up_move > down_move) & (up_move > 0.0), up_move, 0.0)
    minus_dm = np.where((down_move > up_move) & (down_move > 0.0), down_move, 0.0)
    plus_dm = pd.Series(plus_dm, index=high.index)
    minus_dm = pd.Series(minus_dm, index=high.index)

    prev_close = close.shift(1)
    tr = pd.concat(
        [
            (high - low),
            (high - prev_close).abs(),
            (low - prev_close).abs(),
        ],
        axis=1,
    ).max(axis=1)

    atr = rma(tr, period)
    plus_di = 100.0 * rma(plus_dm, period) / atr
    minus_di = 100.0 * rma(minus_dm, period) / atr

    di_sum = (plus_di + minus_di).replace(0.0, np.nan)
    dx = 100.0 * (plus_di - minus_di).abs() / di_sum
    adx = rma(dx.fillna(0.0), period)
    return adx
