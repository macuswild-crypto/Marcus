"""Signal logic ported 1:1 from EA_Sinai's ProcessSignal() and GetDailyBias().

Entry rule (evaluated on the most recently CLOSED candle):
  BUY  = ADX>threshold AND price crosses ABOVE EMA AND RSI crosses ABOVE its
         signal line, all on the SAME candle (and still above afterwards).
  SELL = the mirror image.

Daily 4H bias gate:
  The last completed 4H candle of the PREVIOUS day decides direction.
    green (close>open) -> buys only
    red   (close<open) -> sells only
    doji  (close==open)-> no trades (configurable)
"""

from __future__ import annotations

import pandas as pd

from . import indicators as ind


def compute_indicators(
    df: pd.DataFrame,
    ema_period: int,
    rsi_fast: int,
    rsi_signal: int,
    adx_period: int,
) -> pd.DataFrame:
    """Attach EMA, RSI, RSI signal SMA and ADX columns to an OHLC frame."""
    out = pd.DataFrame(index=df.index)
    out["close"] = df["close"]
    out["ema"] = ind.ema(df["close"], ema_period)
    out["rsi"] = ind.rsi_wilder(df["close"], rsi_fast)
    out["rsi_sig"] = out["rsi"].rolling(rsi_signal).mean()
    out["adx"] = ind.adx_wilder(df["high"], df["low"], df["close"], adx_period)
    return out


def evaluate_signal(indf: pd.DataFrame, adx_threshold: float) -> dict:
    """Evaluate the simultaneous-crossover rule on the last closed candle.

    `indf` must already exclude the still-forming candle, so iloc[-1] is the
    just-closed candle (EA shift 1) and iloc[-2] is the prior one (shift 2).
    """
    now = indf.iloc[-1]
    prev = indf.iloc[-2]

    close_now, close_prev = float(now["close"]), float(prev["close"])
    ema_now, ema_prev = float(now["ema"]), float(prev["ema"])
    rsi_now, rsi_prev = float(now["rsi"]), float(prev["rsi"])
    sig_now, sig_prev = float(now["rsi_sig"]), float(prev["rsi_sig"])
    adx_now = float(now["adx"])
    adx_ok = adx_now > adx_threshold

    price_cross_up = (close_prev <= ema_prev) and (close_now > ema_now)
    price_cross_down = (close_prev >= ema_prev) and (close_now < ema_now)

    rsi_cross_up = (rsi_prev <= sig_prev) and (rsi_now > sig_now)
    rsi_cross_down = (rsi_prev >= sig_prev) and (rsi_now < sig_now)

    buy = (
        adx_ok
        and price_cross_up
        and rsi_cross_up
        and close_now > ema_now
        and rsi_now > sig_now
    )
    sell = (
        adx_ok
        and price_cross_down
        and rsi_cross_down
        and close_now < ema_now
        and rsi_now < sig_now
    )

    direction = "BUY" if buy else ("SELL" if sell else None)

    return {
        "direction": direction,
        "close": close_now,
        "ema": ema_now,
        "rsi": rsi_now,
        "rsi_sig": sig_now,
        "adx": adx_now,
        "adx_ok": adx_ok,
        "price_cross_up": price_cross_up,
        "price_cross_down": price_cross_down,
        "rsi_cross_up": rsi_cross_up,
        "rsi_cross_down": rsi_cross_down,
        "bar_time": now.name.strftime("%Y-%m-%d %H:%M"),
        "bar_ts": now.name,
    }


def evaluate_watch(indf: pd.DataFrame, adx_threshold: float, cfg: dict) -> dict:
    """Early-warning detector for a setup that is *forming* but not confirmed.

    Fires when the trend is building (ADX near/above threshold), one leg of the
    entry is already in place, and the other leg's crossover is imminent:
      - price already above EMA and RSI is just below its signal and rising, or
      - RSI already above its signal and price is hovering just under the EMA.
    The mirror conditions apply for a forming SELL. This is a heads-up only.
    """
    now = indf.iloc[-1]
    prev = indf.iloc[-2]

    close_now, close_prev = float(now["close"]), float(prev["close"])
    ema_now = float(now["ema"])
    rsi_now, rsi_prev = float(now["rsi"]), float(prev["rsi"])
    sig_now = float(now["rsi_sig"])
    adx_now = float(now["adx"])

    adx_soft = adx_now > adx_threshold * cfg["watch_adx_factor"]
    ema_gap = abs(close_now - ema_now) / ema_now if ema_now else 1.0
    rsi_gap = abs(rsi_now - sig_now)
    near_ema = ema_gap <= cfg["watch_ema_pct"]
    near_rsi = rsi_gap <= cfg["watch_rsi_gap"]
    rsi_rising = rsi_now > rsi_prev
    rsi_falling = rsi_now < rsi_prev
    close_rising = close_now > close_prev
    close_falling = close_now < close_prev

    buy_watch = adx_soft and (
        (close_now > ema_now and rsi_now < sig_now and near_rsi and rsi_rising)
        or (rsi_now > sig_now and close_now < ema_now and near_ema and close_rising)
    )
    sell_watch = adx_soft and (
        (close_now < ema_now and rsi_now > sig_now and near_rsi and rsi_falling)
        or (rsi_now < sig_now and close_now > ema_now and near_ema and close_falling)
    )

    direction = "BUY" if buy_watch else ("SELL" if sell_watch else None)
    return {
        "direction": direction,
        "close": close_now,
        "ema": ema_now,
        "rsi": rsi_now,
        "rsi_sig": sig_now,
        "adx": adx_now,
        "ema_gap_pct": ema_gap * 100.0,
        "rsi_gap": rsi_gap,
        "bar_time": now.name.strftime("%Y-%m-%d %H:%M"),
    }


def compute_bias(df4h_closed: pd.DataFrame, tz_offset_hours: int = 0) -> int:
    """Return today's directional bias: +1 buys, -1 sells, 0 none/doji.

    Mirrors EA_Sinai.FindBiasCandleShift() auto mode: walk back through the
    completed 4H candles and find the calendar-day boundary. The last 4H
    candle of the previous day is the bias candle.

    `df4h_closed` must exclude the still-forming 4H candle.
    `tz_offset_hours` shifts timestamps to emulate the broker's server day
    boundary (Yahoo data is UTC).
    """
    if df4h_closed is None or len(df4h_closed) < 2:
        return 0

    idx = df4h_closed.index
    if tz_offset_hours:
        idx = idx + pd.Timedelta(hours=tz_offset_hours)
    days = idx.day.to_numpy()

    bias_pos = -1
    for i in range(len(df4h_closed) - 1, 0, -1):
        if days[i] != days[i - 1]:
            bias_pos = i - 1  # last 4H candle of the previous day
            break

    if bias_pos < 0:
        return 0

    o = float(df4h_closed["open"].iloc[bias_pos])
    c = float(df4h_closed["close"].iloc[bias_pos])
    if o <= 0.0 or c <= 0.0:
        return 0
    if c > o:
        return 1
    if c < o:
        return -1
    return 0
