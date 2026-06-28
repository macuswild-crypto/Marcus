"""Track an open (alerted) trade and detect when TP/SL levels are reached.

After an entry alert fires, the trade plan is stored in state. On every
subsequent run we look at the price action since entry (on a fine timeframe)
and report which take-profit levels or the stop loss have been touched, so the
bot can fire a follow-up alert.

Intrabar order is unknown (we only have candle highs/lows), so if a single
candle spans both a TP and the SL, both may be reported. Treat hit alerts as
"price reached this level," then confirm on MT5.
"""

from __future__ import annotations

import pandas as pd

_TF_MINUTES = {"15m": 15, "30m": 30, "60m": 60, "1h": 60, "90m": 90, "1d": 1440}


def tf_to_timedelta(tf: str) -> pd.Timedelta:
    """Approximate candle duration for a timeframe string."""
    return pd.Timedelta(minutes=_TF_MINUTES.get(tf, 60))


def check_trade_hits(trade: dict, df_hits: pd.DataFrame):
    """Return (new_events, closed).

    new_events: subset of ["TP1","TP2","TP3","SL"] reached since entry and not
                previously reported.
    closed:     True once the stop loss or the final take profit is reached.
    """
    entry_time = pd.Timestamp(trade["entry_time"])
    after = df_hits[df_hits.index > entry_time]
    if after.empty:
        return [], False

    high = float(after["high"].max())
    low = float(after["low"].min())
    is_buy = trade["direction"] == "BUY"
    tps = trade["tps"]
    stop = trade["stop"]
    already = set(trade.get("hits", []))

    new_events: list[str] = []
    reached_tps: list[int] = []
    for i, tp in enumerate(tps, start=1):
        reached = (high >= tp) if is_buy else (low <= tp)
        if reached:
            reached_tps.append(i)
            tag = f"TP{i}"
            if tag not in already:
                new_events.append(tag)

    # Breakeven rule: once TP1 prints, the runners move to breakeven, so the
    # original stop can only cause a real loss if it is hit BEFORE TP1. After
    # TP1 we stop watching the stop entirely (you're at breakeven / in profit).
    tp1_reached = (1 in reached_tps) or ("TP1" in already)
    sl_reached = False
    if not tp1_reached:
        sl_reached = (low <= stop) if is_buy else (high >= stop)
        if sl_reached and "SL" not in already:
            new_events.append("SL")

    closed = sl_reached or (3 in reached_tps)
    return new_events, closed
