"""Structural Stop Loss + Take Profit levels, ported from EA_Sinai.

Mirrors the EA's execution helpers, but produces *levels for an alert* instead
of placing orders:

  Stop Loss  (CalcStopLoss):
      PRIMARY   -> Fair Value Gap edge within the last `fvg_lookback` candles
      SECONDARY -> most recent 3-bar swing within `swing_lookback`
      FALLBACK  -> extreme of the swing window
      A small buffer is pushed beyond the level.

  Take Profits (IdentifyTargets):
      Up to 3 NEAREST structural targets read from the M15 timeframe
      (swing highs/lows + FVG edges ahead of entry). When fewer than 3
      structural targets exist, the remaining TPs fall back to R-multiples
      (2R, 3R, 4R) of the stop distance — exactly like the EA.

Indexing note: these operate on CLOSED candles only (the still-forming candle
is dropped by the caller), so iloc[-1] is the just-closed candle (EA shift 1).
"""

from __future__ import annotations

import pandas as pd


# --------------------------------------------------------------------------- #
# Stop-loss building blocks
# --------------------------------------------------------------------------- #
def find_fvg_edge(df: pd.DataFrame, is_buy: bool, lookback: int):
    """Return the Fair Value Gap anchor edge, or None.

    A 3-candle FVG: gap between candle A (older) and candle C (newer), with B
    in the middle. For BUY we use the bullish-gap bottom edge (A.high); for
    SELL the bearish-gap top edge (A.low). Most recent window first.
    """
    n = len(df)
    high = df["high"].to_numpy()
    low = df["low"].to_numpy()

    for w in range(lookback):
        c = n - 1 - w          # newer candle
        a = c - 2              # older candle (B = c-1 sits between)
        if a < 0:
            break
        if is_buy:
            if low[c] > high[a]:        # bullish FVG (gap up)
                return float(high[a])   # bottom edge anchor
        else:
            if high[c] < low[a]:        # bearish FVG (gap down)
                return float(low[a])    # top edge anchor
    return None


def find_swing(df: pd.DataFrame, is_buy: bool, lookback: int):
    """Return the most recent 3-bar swing low (buy) / high (sell), else extreme."""
    n = len(df)
    high = df["high"].to_numpy()
    low = df["low"].to_numpy()

    for i in range(2, lookback + 1):
        p = n - i              # pivot (EA shift i)
        newer = p + 1          # shift i-1
        older = p - 1          # shift i+1
        if older < 0 or newer > n - 1:
            continue
        if is_buy:
            if low[p] < low[older] and low[p] < low[newer]:
                return float(low[p])
        else:
            if high[p] > high[older] and high[p] > high[newer]:
                return float(high[p])

    # Fallback: extreme of the lookback window.
    window = df.iloc[-lookback:]
    if window.empty:
        return None
    return float(window["low"].min()) if is_buy else float(window["high"].max())


def calc_stop_loss(df: pd.DataFrame, is_buy: bool, fvg_lookback: int,
                   swing_lookback: int, buffer: float, entry: float):
    """Return (stop_price, source) using FVG first, then swing, else None.

    The stop must sit on the correct side of entry (below for a buy, above for
    a sell). A candidate on the wrong side is rejected so we fall through to the
    next source — and if none is valid we return None (no trade), just as MT5
    would refuse an invalid stop.
    """
    def _valid(sl):
        return (sl < entry) if is_buy else (sl > entry)

    edge = find_fvg_edge(df, is_buy, fvg_lookback)
    if edge is not None:
        sl = edge - buffer if is_buy else edge + buffer
        if _valid(sl):
            return sl, "FVG"

    swing = find_swing(df, is_buy, swing_lookback)
    if swing is not None:
        sl = swing - buffer if is_buy else swing + buffer
        if _valid(sl):
            return sl, "swing"

    return None, None


# --------------------------------------------------------------------------- #
# Take-profit building blocks
# --------------------------------------------------------------------------- #
def _append_unique(values: list, val: float, tol: float) -> None:
    for existing in values:
        if abs(existing - val) < tol:
            return
    values.append(val)


def identify_targets(df_m15: pd.DataFrame, is_buy: bool, entry: float,
                     scan: int) -> list:
    """Collect nearest structural targets ahead of entry from the M15 frame."""
    n = len(df_m15)
    if n < 4:
        return []

    high = df_m15["high"].to_numpy()
    low = df_m15["low"].to_numpy()
    tol = max(abs(entry), 1.0) * 1e-6
    raw: list = []

    # Swing-based targets (3-bar fractals beyond entry).
    for i in range(2, scan + 1):
        p = n - i
        newer = p + 1
        older = p - 1
        if older < 0 or newer > n - 1:
            continue
        if is_buy:
            if high[p] > high[older] and high[p] > high[newer] and high[p] > entry:
                _append_unique(raw, float(high[p]), tol)
        else:
            if low[p] < low[older] and low[p] < low[newer] and low[p] < entry:
                _append_unique(raw, float(low[p]), tol)

    # FVG-based targets ahead of entry.
    for w in range(scan):
        c = n - 1 - w
        a = c - 2
        if a < 0:
            break
        if is_buy:
            if low[c] > high[a] and low[c] > entry:
                _append_unique(raw, float(low[c]), tol)
        else:
            if high[c] < low[a] and high[c] < entry:
                _append_unique(raw, float(high[c]), tol)

    # Sort nearest-first (ascending for buys, descending for sells).
    raw.sort(reverse=not is_buy)
    return raw[:3]


# --------------------------------------------------------------------------- #
# Assemble the full trade plan
# --------------------------------------------------------------------------- #
def build_trade_plan(direction: str, entry: float, df_sl: pd.DataFrame,
                     df_m15: pd.DataFrame, cfg: dict):
    """Return a dict with entry, stop, source, and three distinct take-profits.

    Returns None if a valid stop loss cannot be determined.
    """
    is_buy = direction == "BUY"
    buffer = abs(entry) * cfg["buffer_pct"]

    sl, sl_src = calc_stop_loss(
        df_sl, is_buy, cfg["fvg_lookback"], cfg["swing_lookback"], buffer, entry
    )
    if sl is None:
        return None

    # Guard against a degenerate stop on the wrong side of entry.
    sl_dist = abs(entry - sl)
    if sl_dist <= 0:
        return None

    targets = identify_targets(df_m15, is_buy, entry, cfg["target_scan"])

    take_profits = []
    for t in range(3):
        if t < len(targets):
            tp = targets[t]
            kind = "structural"
        else:
            r_mult = t + 2  # 2R, 3R, 4R — matches EA fallback escalation
            tp = entry + sl_dist * r_mult if is_buy else entry - sl_dist * r_mult
            kind = f"{r_mult}R"
        # Pull TP slightly inward so it fills reliably (EA ApplyTpBuffer).
        tp = tp - buffer if is_buy else tp + buffer
        rr = abs(tp - entry) / sl_dist
        take_profits.append({"price": tp, "kind": kind, "rr": rr})

    return {
        "direction": direction,
        "entry": entry,
        "stop": sl,
        "stop_source": sl_src,
        "stop_distance": sl_dist,
        "take_profits": take_profits,
    }
