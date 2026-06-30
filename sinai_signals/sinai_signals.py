#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Sinai Signals - standalone Telegram signal scanner.

This is a SEPARATE program from the EA_Sinai.mq5 Expert Advisor and from
Marcus's existing "Sinai" Telegram bot. It does NOT place trades. It only
scans a fixed watchlist on every run and sends a Telegram message when a
fresh signal appears, mirroring the EA_Sinai strategy:

  ENTRY  (M5) : same-candle crossover of price/EMA(200) AND RSI(8)/SMA14
                signal, with ADX(14) > 25.
  BIAS   (H4) : last completed 4H candle of the previous day decides
                direction for the day (green=buys, red=sells, doji=none).
  STOP   (M5) : FVG edge (last 3) else recent swing (20-bar) + buffer.
  TARGETS(M15): swing highs/lows + FVG edges beyond entry (the TP ladder).

HONEST LIMITATIONS (read me):
  * Data is FREE PUBLIC data from Yahoo Finance, NOT Marcus's broker. Prices,
    spreads and exact candle timing differ from MT5, so every signal is an
    INDICATION to confirm on MT5, not an exact broker fill.
  * Indicators (Wilder RSI/ADX) are faithful re-implementations but will not
    be byte-identical to MetaTrader.
  * On GitHub Actions the cron schedule is best-effort (can lag a few minutes).
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

import numpy as np
import pandas as pd
import requests
import dukascopy_python as dk
from dukascopy_python import instruments as ins

# Quiet Dukascopy's per-fetch INFO logging
import logging
logging.getLogger("DUKASCRIPT").setLevel(logging.WARNING)

# ---------------------------------------------------------------------------
# Strategy constants (match EA_Sinai inputs)
# ---------------------------------------------------------------------------
EMA_PERIOD = 200
RSI_FAST = 8
RSI_SIGNAL = 14          # SMA period of RSI
ADX_PERIOD = 14
ADX_THRESHOLD = 25.0
FVG_LOOKBACK = 3
SWING_LOOKBACK = 20
TARGET_SCAN = 50
BUFFER_POINTS = 20
NO_TRADE_DOJI = True
MAX_LADDER_TPS = 5       # how many ladder targets to show in the alert

# Only alert when the signal candle closed within this many minutes (keeps
# alerts to "market currently active" and avoids re-sending stale weekend bars)
FRESHNESS_MINUTES = 20

SAST = timezone(timedelta(hours=2))   # South Africa Standard Time (UTC+2)

# ---------------------------------------------------------------------------
# Watchlist. The bot scans ALL active symbols every run automatically.
# Data comes from DUKASCOPY (a real Swiss ECN broker) - spot prices that
# closely match TradingView / your MT5 broker, NOT Yahoo futures.
#   duka  = Dukascopy instrument constant name
#   point/digits = SL/TP buffer + pretty-printing (typical MT5 values)
#
# ACTIVE_KEYS = the markets actually scanned (trimmed to the best-behaving
# ones from the backtest). Add keys back to scan more markets.
# ---------------------------------------------------------------------------
@dataclass
class Symbol:
    key: str
    name: str
    duka: str
    point: float
    digits: int


ALL_SYMBOLS = [
    # Metals & crypto
    Symbol("XAUUSD", "GOLD (XAUUSD)",    "INSTRUMENT_FX_METALS_XAU_USD", 0.01,    2),
    Symbol("XAGUSD", "SILVER (XAGUSD)",  "INSTRUMENT_FX_METALS_XAG_USD", 0.001,   3),
    Symbol("BTCUSD", "BITCOIN (BTCUSD)", "INSTRUMENT_VCCY_BTC_USD",      1.0,     1),
    # 7 FX majors
    Symbol("EURUSD", "EUR/USD", "INSTRUMENT_FX_MAJORS_EUR_USD", 0.00001, 5),
    Symbol("USDJPY", "USD/JPY", "INSTRUMENT_FX_MAJORS_USD_JPY", 0.001,   3),
    Symbol("GBPUSD", "GBP/USD", "INSTRUMENT_FX_MAJORS_GBP_USD", 0.00001, 5),
    Symbol("USDCHF", "USD/CHF", "INSTRUMENT_FX_MAJORS_USD_CHF", 0.00001, 5),
    Symbol("AUDUSD", "AUD/USD", "INSTRUMENT_FX_MAJORS_AUD_USD", 0.00001, 5),
    Symbol("USDCAD", "USD/CAD", "INSTRUMENT_FX_MAJORS_USD_CAD", 0.00001, 5),
    Symbol("NZDUSD", "NZD/USD", "INSTRUMENT_FX_MAJORS_NZD_USD", 0.00001, 5),
    # Indices (Dukascopy cash indices)
    Symbol("US30",  "US 30 (Dow)",      "INSTRUMENT_IDX_AMERICA_E_D_J_IND",  1.0, 1),
    Symbol("GER40", "Germany 40 (DAX)", "INSTRUMENT_IDX_EUROPE_E_DAAX",      0.1, 1),
    Symbol("US500", "US 500 (S&P 500)", "INSTRUMENT_IDX_AMERICA_E_SANDP_500", 0.1, 1),
    Symbol("US100", "US 100 (Nasdaq)",  "INSTRUMENT_IDX_AMERICA_E_NQ_100",   0.1, 1),
]

# Best-behaving markets from the backtest (selection-biased - past winners
# are not guaranteed future winners).
ACTIVE_KEYS = ["XAUUSD", "XAGUSD", "BTCUSD", "USDCHF", "NZDUSD", "GER40"]

WATCHLIST = [s for s in ALL_SYMBOLS if s.key in ACTIVE_KEYS]


# ---------------------------------------------------------------------------
# Indicators (faithful to MetaTrader: Wilder smoothing for RSI & ADX)
# ---------------------------------------------------------------------------
def ema(series: pd.Series, period: int) -> pd.Series:
    return series.ewm(span=period, adjust=False).mean()


def wilder_rsi(close: pd.Series, period: int) -> pd.Series:
    delta = close.diff()
    gain = delta.clip(lower=0.0)
    loss = (-delta).clip(lower=0.0)
    # Wilder smoothing == EMA with alpha = 1/period
    avg_gain = gain.ewm(alpha=1.0 / period, adjust=False).mean()
    avg_loss = loss.ewm(alpha=1.0 / period, adjust=False).mean()
    rs = avg_gain / avg_loss.replace(0.0, np.nan)
    rsi = 100.0 - (100.0 / (1.0 + rs))
    rsi = rsi.fillna(100.0)  # no losses -> RSI 100
    return rsi


def wilder_adx(high: pd.Series, low: pd.Series, close: pd.Series, period: int) -> pd.Series:
    up_move = high.diff()
    down_move = -low.diff()
    plus_dm = np.where((up_move > down_move) & (up_move > 0), up_move, 0.0)
    minus_dm = np.where((down_move > up_move) & (down_move > 0), down_move, 0.0)
    plus_dm = pd.Series(plus_dm, index=high.index)
    minus_dm = pd.Series(minus_dm, index=high.index)

    prev_close = close.shift(1)
    tr = pd.concat([
        (high - low),
        (high - prev_close).abs(),
        (low - prev_close).abs(),
    ], axis=1).max(axis=1)

    alpha = 1.0 / period
    atr = tr.ewm(alpha=alpha, adjust=False).mean()
    plus_di = 100.0 * plus_dm.ewm(alpha=alpha, adjust=False).mean() / atr.replace(0.0, np.nan)
    minus_di = 100.0 * minus_dm.ewm(alpha=alpha, adjust=False).mean() / atr.replace(0.0, np.nan)
    dx = 100.0 * (plus_di - minus_di).abs() / (plus_di + minus_di).replace(0.0, np.nan)
    adx = dx.ewm(alpha=alpha, adjust=False).mean()
    return adx.fillna(0.0)


def rsi_signal_sma(rsi: pd.Series, period: int) -> pd.Series:
    return rsi.rolling(window=period).mean()


# ---------------------------------------------------------------------------
# Data fetch (Dukascopy real broker spot data, UTC-indexed OHLC)
# ---------------------------------------------------------------------------
_DK_INTERVAL = {
    "5m": dk.INTERVAL_MIN_5,
    "15m": dk.INTERVAL_MIN_15,
    "4h": dk.INTERVAL_HOUR_4,
}


def fetch(sym: "Symbol", interval: str, days: int) -> pd.DataFrame:
    """Fetch OHLC for a symbol from Dukascopy, normalised to a UTC-indexed
    Open/High/Low/Close frame. interval in {'5m','15m','4h'}."""
    end = datetime.now(timezone.utc)
    start = end - timedelta(days=days)
    try:
        df = dk.fetch(getattr(ins, sym.duka), _DK_INTERVAL[interval],
                      dk.OFFER_SIDE_BID, start, end)
    except Exception as e:
        print(f"   Dukascopy fetch failed for {sym.key} {interval}: {e}",
              file=sys.stderr)
        return pd.DataFrame()
    if df is None or df.empty:
        return pd.DataFrame()
    df = df.rename(columns={"open": "Open", "high": "High",
                            "low": "Low", "close": "Close"})
    df = df[["Open", "High", "Low", "Close"]].dropna()
    if df.index.tz is None:
        df.index = df.index.tz_localize("UTC")
    else:
        df.index = df.index.tz_convert("UTC")
    return df


def drop_forming(df: pd.DataFrame, interval_minutes: int) -> pd.DataFrame:
    """Drop the last row if it is still a forming (not yet closed) candle."""
    if df.empty:
        return df
    last_open = df.index[-1].to_pydatetime()
    closes_at = last_open + timedelta(minutes=interval_minutes)
    now = datetime.now(timezone.utc)
    if closes_at > now:
        return df.iloc[:-1]
    return df


# ---------------------------------------------------------------------------
# Shift accessor: mirror MQL5 iHigh/iLow/iClose(symbol, tf, shift)
#   shift 0 = most recent (forming) candle, shift 1 = last closed, ...
# Here index -1 is the most recent row in the (already trimmed) frame.
# ---------------------------------------------------------------------------
def val(df: pd.DataFrame, col: str, shift: int):
    idx = -1 - shift
    if -idx > len(df):
        return None
    return float(df[col].iloc[idx])


# ---------------------------------------------------------------------------
# Daily 4H bias (mirror GetDailyBias / FindBiasCandleShift)
#   Bias candle = last completed 4H candle of the previous day.
#   Day boundary at 00:00 UTC == 02:00 SAST (the broker "2 o'clock" candle).
# ---------------------------------------------------------------------------
def daily_bias(h4: pd.DataFrame) -> int:
    """+1 buys only, -1 sells only, 0 none/doji."""
    if h4 is None or h4.empty:
        return 0
    h4 = drop_forming(h4, 240)
    if len(h4) < 2:
        return 0
    # Find the first 4H candle of the current UTC day, bias = the one before it.
    today = datetime.now(timezone.utc).date()
    first_today_pos = None
    for pos in range(len(h4) - 1, -1, -1):
        if h4.index[pos].date() == today and h4.index[pos].hour == 0:
            first_today_pos = pos
            break
    if first_today_pos is not None and first_today_pos >= 1:
        bias_pos = first_today_pos - 1
    else:
        # Fallback: last completed candle of the previous calendar day
        bias_pos = len(h4) - 1
        cur_day = h4.index[bias_pos].date()
        while bias_pos > 0 and h4.index[bias_pos].date() == cur_day:
            bias_pos -= 1
    o = float(h4["Open"].iloc[bias_pos])
    c = float(h4["Close"].iloc[bias_pos])
    if c > o:
        return 1
    if c < o:
        return -1
    return 0


# ---------------------------------------------------------------------------
# Stop loss (mirror CalcStopLoss / FindFvgEdge / FindSwing) on M5
# ---------------------------------------------------------------------------
def find_fvg_edge(df: pd.DataFrame, is_buy: bool):
    for i in range(1, FVG_LOOKBACK + 1):
        h_prev = val(df, "High", i + 1)
        l_prev = val(df, "Low", i + 1)
        h_next = val(df, "High", i - 1)
        l_next = val(df, "Low", i - 1)
        if None in (h_prev, l_prev, h_next, l_next):
            continue
        if is_buy:
            if l_next > h_prev:      # bullish FVG -> bottom edge
                return h_prev
        else:
            if h_next < l_prev:      # bearish FVG -> top edge
                return l_prev
    return None


def find_swing(df: pd.DataFrame, is_buy: bool):
    for i in range(2, SWING_LOOKBACK + 1):
        h = val(df, "High", i)
        l = val(df, "Low", i)
        hL = val(df, "High", i + 1)
        hR = val(df, "High", i - 1)
        lL = val(df, "Low", i + 1)
        lR = val(df, "Low", i - 1)
        if None in (h, l, hL, hR, lL, lR):
            continue
        if is_buy:
            if l < lL and l < lR:
                return l
        else:
            if h > hL and h > hR:
                return h
    # fallback: extreme of lookback window from shift 1
    lows, highs = [], []
    for i in range(1, SWING_LOOKBACK + 1):
        lv = val(df, "Low", i)
        hv = val(df, "High", i)
        if lv is not None:
            lows.append(lv)
        if hv is not None:
            highs.append(hv)
    if is_buy and lows:
        return min(lows)
    if not is_buy and highs:
        return max(highs)
    return None


def min_stop_distance(point: float) -> float:
    # We have no broker stops-level/spread on public data, so use the buffer
    # as a sane minimum distance (mirrors the spirit of EA MinStopDistance()).
    return BUFFER_POINTS * point


def sanitize_stop(price, entry: float, is_buy: bool, is_sl: bool, point: float) -> float:
    """Mirror EA SanitizeStop(): force SL/TP onto the correct side of entry
    and at least the minimum distance away."""
    min_dist = min_stop_distance(point)
    if is_sl:
        if is_buy:   # BUY SL must be BELOW entry
            if price is None or price <= 0 or price > entry - min_dist:
                price = entry - min_dist
        else:        # SELL SL must be ABOVE entry
            if price is None or price <= 0 or price < entry + min_dist:
                price = entry + min_dist
    else:
        if is_buy:   # BUY TP must be ABOVE entry
            if price is None or price <= 0 or price < entry + min_dist:
                price = entry + min_dist
        else:        # SELL TP must be BELOW entry
            if price is None or price <= 0 or price > entry - min_dist:
                price = entry - min_dist
    return price


def calc_stop_loss(df_m5: pd.DataFrame, is_buy: bool, point: float):
    buffer = BUFFER_POINTS * point
    fvg = find_fvg_edge(df_m5, is_buy)
    if fvg is not None and fvg > 0:
        return (fvg - buffer) if is_buy else (fvg + buffer)
    swing = find_swing(df_m5, is_buy)
    if swing is not None and swing > 0:
        return (swing - buffer) if is_buy else (swing + buffer)
    return None


# ---------------------------------------------------------------------------
# TP ladder (mirror BuildLadder) on M15
# ---------------------------------------------------------------------------
def build_ladder(df_m15: pd.DataFrame, is_buy: bool, anchor: float):
    raw: list[float] = []

    def add_unique(v):
        for x in raw:
            if abs(x - v) < 1e-9:
                return
        raw.append(v)

    # swing levels
    for i in range(2, TARGET_SCAN + 1):
        h = val(df_m15, "High", i)
        l = val(df_m15, "Low", i)
        hL = val(df_m15, "High", i + 1)
        hR = val(df_m15, "High", i - 1)
        lL = val(df_m15, "Low", i + 1)
        lR = val(df_m15, "Low", i - 1)
        if None in (h, l, hL, hR, lL, lR):
            continue
        if is_buy:
            if h > hL and h > hR and h > anchor:
                add_unique(h)
        else:
            if l < lL and l < lR and l < anchor:
                add_unique(l)

    # FVG levels
    for i in range(1, TARGET_SCAN + 1):
        h_prev = val(df_m15, "High", i + 1)
        l_prev = val(df_m15, "Low", i + 1)
        l_next = val(df_m15, "Low", i - 1)
        h_next = val(df_m15, "High", i - 1)
        if None in (h_prev, l_prev, l_next, h_next):
            continue
        if is_buy:
            if l_next > h_prev and l_next > anchor:
                add_unique(l_next)
        else:
            if h_next < l_prev and h_next < anchor:
                add_unique(h_next)

    raw.sort(key=lambda x: (x - anchor) if is_buy else (anchor - x))
    return raw


def ladder_or_fallback(df_m15, is_buy, entry, sl):
    ladder = build_ladder(df_m15, is_buy, entry)
    if ladder:
        return ladder[:MAX_LADDER_TPS]
    # Fallback R-multiples (like the EA when structure is missing)
    if sl is None:
        return []
    dist = abs(entry - sl)
    out = []
    for r in (2, 3, 4):
        out.append(entry + dist * r if is_buy else entry - dist * r)
    return out


# ---------------------------------------------------------------------------
# Signal evaluation for one symbol
# ---------------------------------------------------------------------------
@dataclass
class SignalResult:
    symbol: Symbol
    direction: str          # "BUY" / "SELL"
    entry: float
    sl: float
    tps: list
    adx: float
    bias_txt: str
    bar_time_utc: datetime


def evaluate(sym: Symbol, use_bias: bool = True):
    m5 = drop_forming(fetch(sym, "5m", 7), 5)
    if m5.empty or len(m5) < EMA_PERIOD + RSI_SIGNAL + 5:
        return None, "insufficient M5 data"

    close = m5["Close"]
    ema200 = ema(close, EMA_PERIOD)
    rsi = wilder_rsi(close, RSI_FAST)
    sig = rsi_signal_sma(rsi, RSI_SIGNAL)
    adx = wilder_adx(m5["High"], m5["Low"], close, ADX_PERIOD)

    # shift 1 = just-closed candle, shift 2 = the one before
    def s(series, shift):
        return float(series.iloc[-1 - shift])

    close_now, close_prev = s(close, 1), s(close, 2)
    ema_now, ema_prev = s(ema200, 1), s(ema200, 2)
    rsi_now, rsi_prev = s(rsi, 1), s(rsi, 2)
    sig_now, sig_prev = s(sig, 1), s(sig, 2)
    adx_now = s(adx, 1)

    if any(map(lambda v: v != v, [sig_now, sig_prev])):  # NaN guard
        return None, "rsi signal warmup"

    adx_ok = adx_now > ADX_THRESHOLD
    price_cross_up = (close_prev <= ema_prev) and (close_now > ema_now)
    price_cross_dn = (close_prev >= ema_prev) and (close_now < ema_now)
    rsi_cross_up = (rsi_prev <= sig_prev) and (rsi_now > sig_now)
    rsi_cross_dn = (rsi_prev >= sig_prev) and (rsi_now < sig_now)

    buy = adx_ok and price_cross_up and rsi_cross_up and (close_now > ema_now) and (rsi_now > sig_now)
    sell = adx_ok and price_cross_dn and rsi_cross_dn and (close_now < ema_now) and (rsi_now < sig_now)

    # Daily 4H bias filter
    bias_dir = 0
    bias_txt = "off"
    if use_bias:
        h4 = fetch(sym, "4h", 30)
        bias_dir = daily_bias(h4)
        bias_txt = {1: "BUYS only", -1: "SELLS only", 0: "NONE (doji)"}[bias_dir]
        if bias_dir > 0:
            sell = False
        elif bias_dir < 0:
            buy = False
        elif NO_TRADE_DOJI:
            buy = sell = False

    if not (buy or sell):
        return None, f"no signal (ADX={adx_now:.1f}, bias={bias_txt})"

    is_buy = buy
    entry = close_now
    sl = calc_stop_loss(m5, is_buy, sym.point)
    sl = sanitize_stop(sl, entry, is_buy, True, sym.point)

    m15 = drop_forming(fetch(sym, "15m", 12), 15)
    tps = ladder_or_fallback(m15, is_buy, entry, sl) if not m15.empty else \
        ladder_or_fallback(pd.DataFrame(), is_buy, entry, sl)
    # keep only targets on the correct side of entry, then ensure the first
    # one clears the minimum distance (mirrors the EA's TP sanitising)
    tps = [t for t in tps if (t > entry if is_buy else t < entry)]
    if tps:
        tps[0] = sanitize_stop(tps[0], entry, is_buy, False, sym.point)

    bar_time_utc = m5.index[-2].to_pydatetime()
    return SignalResult(
        symbol=sym,
        direction="BUY" if is_buy else "SELL",
        entry=entry,
        sl=sl,
        tps=tps,
        adx=adx_now,
        bias_txt=bias_txt,
        bar_time_utc=bar_time_utc,
    ), "signal"


# ---------------------------------------------------------------------------
# Telegram + message formatting
# ---------------------------------------------------------------------------
def fmt(v: float, digits: int) -> str:
    return f"{v:,.{digits}f}"


def build_message(r: SignalResult) -> str:
    d = r.symbol.digits
    arrow = "🟢" if r.direction == "BUY" else "🔴"
    sast = r.bar_time_utc.replace(tzinfo=timezone.utc).astimezone(SAST)
    lines = [
        f"{arrow} *SINAI SIGNAL — {r.direction}*",
        f"*{r.symbol.name}* · market active",
        f"🕒 {sast.strftime('%Y-%m-%d %H:%M')} SAST (candle close)",
        "",
        f"Entry (approx): `{fmt(r.entry, d)}`",
        f"Stop loss: `{fmt(r.sl, d)}`",
        "Targets — ride the ladder (no fixed TP):",
    ]
    for i, tp in enumerate(r.tps, 1):
        lines.append(f"   • TP{i}: `{fmt(tp, d)}`")
    if not r.tps:
        lines.append("   • (no structural targets found)")
    lines += [
        "",
        f"Bias (4H): *{r.bias_txt}*  |  ADX: {r.adx:.1f}",
        "Logic: EMA200 + RSI(8)/SMA14 same-candle cross (M5)",
        "",
        "⚠️ _Indication from public data. Confirm on your MT5 "
        "(prices/spreads differ) before entering._",
    ]
    return "\n".join(lines)


def send_telegram(token: str, chat_id: str, text: str) -> bool:
    return tg_call(token, "sendMessage", {
        "chat_id": chat_id,
        "text": text,
        "parse_mode": "Markdown",
        "disable_web_page_preview": True,
    }) is not None


# ---------------------------------------------------------------------------
# Telegram group control: lock / unlock who can chat (admin only)
# ---------------------------------------------------------------------------
def tg_call(token: str, method: str, payload: dict | None = None):
    try:
        resp = requests.post(
            f"https://api.telegram.org/bot{token}/{method}",
            json=payload or {}, timeout=30,
        )
        data = resp.json()
    except Exception as e:
        print(f"   Telegram call '{method}' failed: {e}", file=sys.stderr)
        return None
    if not data.get("ok"):
        print(f"   Telegram '{method}' error: {data.get('description')}", file=sys.stderr)
        return None
    return data


_CHAT_PERM_KEYS = [
    "can_send_messages", "can_send_audios", "can_send_documents",
    "can_send_photos", "can_send_videos", "can_send_video_notes",
    "can_send_voice_notes", "can_send_polls", "can_send_other_messages",
    "can_add_web_page_previews",
]


def set_chat_locked(token: str, chat_id: str, locked: bool) -> bool:
    """locked=True -> only admins can post. locked=False -> everyone can chat."""
    allow = not locked
    perms = {k: allow for k in _CHAT_PERM_KEYS}
    return tg_call(token, "setChatPermissions",
                   {"chat_id": chat_id, "permissions": perms}) is not None


def get_admin_ids(token: str, chat_id: str) -> set:
    data = tg_call(token, "getChatAdministrators", {"chat_id": chat_id})
    if not data:
        return set()
    return {m["user"]["id"] for m in data["result"] if "user" in m}


def process_admin_commands(token: str, chat_id: str, state: dict) -> None:
    """Check for /mute|/unmute (a.k.a. /lock|/unlock) from a group admin and
    toggle chat permissions. Runs on each scheduled scan (so up to ~5 min
    delay - we have no always-on server). The bot must be a group admin with
    the 'restrict members' right."""
    offset = int(state.get("_tg_offset", 0))
    data = tg_call(token, "getUpdates",
                   {"offset": offset + 1, "timeout": 0, "allowed_updates": ["message"]})
    if not data:
        return
    admins = None
    last = offset
    for u in data["result"]:
        last = max(last, u["update_id"])
        msg = u.get("message")
        if not msg or str(msg.get("chat", {}).get("id")) != str(chat_id):
            continue
        text = (msg.get("text") or "").strip().lower().split("@")[0]
        if text not in ("/mute", "/lock", "/lockchat", "/unmute", "/unlock", "/unlockchat"):
            continue
        if admins is None:
            admins = get_admin_ids(token, chat_id)
        if msg.get("from", {}).get("id") not in admins:
            send_telegram(token, chat_id, "⛔ Only admins can lock or unlock the chat.")
            continue
        lock = text in ("/mute", "/lock", "/lockchat")
        if set_chat_locked(token, chat_id, lock):
            send_telegram(token, chat_id,
                          "🔒 *Chat locked* — only admins can post now."
                          if lock else
                          "🔓 *Chat unlocked* — everyone can chat again.")
        else:
            send_telegram(token, chat_id,
                          "⚠️ Couldn't change permissions. Make sure I'm an *admin* "
                          "with the 'Ban/restrict users' right.")
    state["_tg_offset"] = last


# ---------------------------------------------------------------------------
# Dedup state
# ---------------------------------------------------------------------------
def load_state(path: str) -> dict:
    if os.path.exists(path):
        try:
            with open(path, "r") as f:
                return json.load(f)
        except Exception:
            return {}
    return {}


def save_state(path: str, state: dict) -> None:
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w") as f:
        json.dump(state, f, indent=2)


# ---------------------------------------------------------------------------
# Main scan
# ---------------------------------------------------------------------------
def send_demo(token: str, chat_id: str, dry_run: bool) -> int:
    """Send two clearly-labelled DUMMY signals so Marcus can confirm the pipe
    works the moment the bot goes live. These are NOT real trades."""
    now = datetime.now(timezone.utc)
    demos = [
        SignalResult(
            symbol=WATCHLIST[0], direction="BUY", entry=2345.60, sl=2342.10,
            tps=[2349.0, 2353.5, 2358.2], adx=31.2, bias_txt="BUYS only",
            bar_time_utc=now,
        ),
        SignalResult(
            symbol=WATCHLIST[2], direction="SELL", entry=61500.0, sl=61980.0,
            tps=[60900.0, 60200.0, 59400.0], adx=28.7, bias_txt="SELLS only",
            bar_time_utc=now,
        ),
    ]
    header = ("🧪 *DUMMY TEST SIGNALS* 🧪\n"
              "_These are fake examples to confirm the bot is connected. "
              "Do NOT trade these — real signals look exactly like this._")
    print("=== Sending DEMO signals ===")
    if dry_run:
        print(header)
        for d in demos:
            print(build_message(d))
        return 0
    ok = send_telegram(token, chat_id, header)
    for d in demos:
        ok = send_telegram(token, chat_id, "🧪 " + build_message(d)) and ok
    print("Demo sent ✓" if ok else "Demo had errors (see above)")
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true",
                    help="Compute and print signals; do NOT send Telegram.")
    ap.add_argument("--state", default="state.json", help="Dedup state file path.")
    ap.add_argument("--no-bias", action="store_true", help="Disable 4H bias filter.")
    ap.add_argument("--ignore-freshness", action="store_true",
                    help="Alert even if the signal candle is not recent (testing).")
    ap.add_argument("--demo", action="store_true",
                    help="Immediately send 2 clearly-labelled DUMMY signals to "
                         "confirm Telegram works, then exit.")
    ap.add_argument("--mute", action="store_true",
                    help="Lock the group chat now (only admins can post).")
    ap.add_argument("--unmute", action="store_true",
                    help="Unlock the group chat now (everyone can chat).")
    args = ap.parse_args()

    token = os.environ.get("TELEGRAM_BOT_TOKEN", "")
    chat_id = os.environ.get("TELEGRAM_CHAT_ID", "")
    if not args.dry_run and (not token or not chat_id):
        print("ERROR: TELEGRAM_BOT_TOKEN / TELEGRAM_CHAT_ID not set.", file=sys.stderr)
        return 2

    if args.mute or args.unmute:
        lock = args.mute
        if set_chat_locked(token, chat_id, lock):
            send_telegram(token, chat_id,
                          "🔒 *Chat locked* — only admins can post now." if lock
                          else "🔓 *Chat unlocked* — everyone can chat again.")
            print("Chat locked." if lock else "Chat unlocked.")
            return 0
        print("Failed - is the bot an admin with restrict rights?", file=sys.stderr)
        return 1

    if args.demo:
        return send_demo(token, chat_id, args.dry_run)

    state = load_state(args.state)
    now_utc = datetime.now(timezone.utc)
    found = 0

    # Pick up any /mute or /unmute commands typed in the group since last run
    if not args.dry_run and token and chat_id:
        try:
            process_admin_commands(token, chat_id, state)
        except Exception as e:
            print(f"admin-command check failed: {e}", file=sys.stderr)

    print(f"=== Sinai Signals scan @ {now_utc.isoformat()} "
          f"({'DRY RUN' if args.dry_run else 'LIVE'}) ===")

    for sym in WATCHLIST:
        try:
            result, reason = evaluate(sym, use_bias=not args.no_bias)
        except Exception as e:
            print(f"[{sym.key:7}] ERROR: {e}")
            continue

        if result is None:
            print(f"[{sym.key:7}] {reason}")
            continue

        bar_iso = result.bar_time_utc.replace(tzinfo=timezone.utc).isoformat()
        # freshness: candle must have closed recently
        closed_at = result.bar_time_utc.replace(tzinfo=timezone.utc) + timedelta(minutes=5)
        age_min = (now_utc - closed_at).total_seconds() / 60.0
        if not args.ignore_freshness and age_min > FRESHNESS_MINUTES:
            print(f"[{sym.key:7}] {result.direction} but stale "
                  f"({age_min:.0f} min old) - skipped")
            continue

        # dedup: same candle already alerted?
        if state.get(sym.key) == bar_iso:
            print(f"[{sym.key:7}] {result.direction} already sent for this candle")
            continue

        found += 1
        msg = build_message(result)
        print(f"[{sym.key:7}] *** {result.direction} SIGNAL *** "
              f"entry={fmt(result.entry, sym.digits)} sl={fmt(result.sl, sym.digits)} "
              f"tps={[round(t, sym.digits) for t in result.tps]}")

        if args.dry_run:
            print("------ message preview ------")
            print(msg)
            print("-----------------------------")
        else:
            if send_telegram(token, chat_id, msg):
                state[sym.key] = bar_iso
                print(f"[{sym.key:7}] sent to Telegram ✓")

    if not args.dry_run:
        save_state(args.state, state)

    print(f"=== scan complete: {found} signal(s) ===")
    return 0


if __name__ == "__main__":
    sys.exit(main())
