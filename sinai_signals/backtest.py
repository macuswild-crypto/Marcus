#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Sinai Signals - 50-day backtest / history replay.

Replays the EXACT same EA_Sinai strategy bar-by-bar over roughly the last
50 days on every market in the watchlist, simulates how each trade would have
managed with the TP-ladder trailing stop, and (optionally) posts each past
signal into your Telegram group so you can scroll up and see them.

==========================  BRUTALLY HONEST NOTE  ==========================
These are NOT real results and NOT a promise of money.
  * Data is FREE PUBLIC Yahoo data, NOT your broker. Spreads, slippage,
    swaps and exact fills are ignored. Real results will differ.
  * Yahoo only gives ~60 days of 5-minute history, and it has gaps
    (weekends / missing bars), so the replay is approximate.
  * Outcomes are measured in R-multiples (multiples of the risk on the
    trade), NOT Rand. 1R win means you made what you risked; -1R means you
    lost what you risked. Past behaviour does not predict the future.
Use this to SEE how the strategy behaves, not as a profit forecast.
============================================================================
"""

from __future__ import annotations

import argparse
import os
import sys
import time
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

import numpy as np
import pandas as pd

import sinai_signals as s

LOOKBACK_DAYS = 50
MAX_TRADE_BARS = 1500     # cap a simulated trade at ~5 trading days of M5
WIN_EPS = 0.05            # |R| below this counts as break-even


@dataclass
class Trade:
    symbol: s.Symbol
    direction: str
    time_utc: datetime
    entry: float
    sl: float
    tps: list
    r_multiple: float
    tps_hit: int
    outcome: str          # WIN / LOSS / BREAKEVEN / OPEN


# ---------------------------------------------------------------------------
# Per-date 4H bias map (bias for day D = sign of last completed H4 of day D-1)
# ---------------------------------------------------------------------------
def build_bias_map(h4: pd.DataFrame):
    h4 = s.drop_forming(h4, 240)
    by_date = {}
    for ts, row in h4.iterrows():
        by_date[ts.date()] = 1 if row["Close"] > row["Open"] else (-1 if row["Close"] < row["Open"] else 0)
    dates = sorted(by_date.keys())
    return by_date, dates


def bias_for(ts_utc, by_date, dates) -> int:
    """Bias for the day of ts = sign of the most recent prior calendar day."""
    d = ts_utc.date()
    prev = None
    for dd in dates:
        if dd < d:
            prev = dd
        else:
            break
    if prev is None:
        return 0
    return by_date[prev]


# ---------------------------------------------------------------------------
# Trade simulation with the TP-ladder trailing stop
# ---------------------------------------------------------------------------
def simulate(highs, lows, closes, i, entry, sl, ladder, is_buy):
    risk = (entry - sl) if is_buy else (sl - entry)
    if risk <= 0:
        return None
    sl_cur = sl
    k = 0   # next ladder index to reach
    n = len(highs)
    end = min(n, i + 1 + MAX_TRADE_BARS)
    for j in range(i + 1, end):
        hi, lo = highs[j], lows[j]
        if is_buy:
            if lo <= sl_cur:
                exit_px = sl_cur
                return (exit_px - entry) / risk, k, "exit"
            while k < len(ladder) and hi >= ladder[k]:
                k += 1
                sl_cur = entry if k == 1 else ladder[k - 2]
        else:
            if hi >= sl_cur:
                exit_px = sl_cur
                return (entry - exit_px) / risk, k, "exit"
            while k < len(ladder) and lo <= ladder[k]:
                k += 1
                sl_cur = entry if k == 1 else ladder[k - 2]
    # never stopped within horizon -> mark to last close
    exit_px = closes[end - 1]
    r = (exit_px - entry) / risk if is_buy else (entry - exit_px) / risk
    return r, k, "open"


# ---------------------------------------------------------------------------
# Replay one symbol
# ---------------------------------------------------------------------------
def backtest_symbol(sym: s.Symbol, use_bias: bool = True):
    m5 = s.drop_forming(s.fetch(sym, "5m", 60), 5)
    if m5.empty or len(m5) < s.EMA_PERIOD + s.RSI_SIGNAL + 10:
        return [], "insufficient M5 data"
    m15 = s.drop_forming(s.fetch(sym, "15m", 60), 15)
    h4 = s.drop_forming(s.fetch(sym, "4h", 60), 240)
    by_date, dates = build_bias_map(h4)

    close = m5["Close"]
    ema = s.ema(close, s.EMA_PERIOD).to_numpy()
    rsi = s.wilder_rsi(close, s.RSI_FAST)
    sig = s.rsi_signal_sma(rsi, s.RSI_SIGNAL).to_numpy()
    rsi = rsi.to_numpy()
    adx = s.wilder_adx(m5["High"], m5["Low"], close, s.ADX_PERIOD).to_numpy()
    c = close.to_numpy()
    highs = m5["High"].to_numpy()
    lows = m5["Low"].to_numpy()
    times = m5.index

    cutoff = datetime.now(timezone.utc) - timedelta(days=LOOKBACK_DAYS)
    start = max(s.EMA_PERIOD + s.RSI_SIGNAL + 2, 3)
    trades = []

    for i in range(start, len(m5) - 1):
        t = times[i].to_pydatetime()
        if t < cutoff:
            continue
        if np.isnan(sig[i]) or np.isnan(sig[i - 1]):
            continue
        adx_ok = adx[i] > s.ADX_THRESHOLD
        if not adx_ok:
            continue
        price_up = (c[i - 1] <= ema[i - 1]) and (c[i] > ema[i])
        price_dn = (c[i - 1] >= ema[i - 1]) and (c[i] < ema[i])
        rsi_up = (rsi[i - 1] <= sig[i - 1]) and (rsi[i] > sig[i])
        rsi_dn = (rsi[i - 1] >= sig[i - 1]) and (rsi[i] < sig[i])
        buy = price_up and rsi_up and (c[i] > ema[i]) and (rsi[i] > sig[i])
        sell = price_dn and rsi_dn and (c[i] < ema[i]) and (rsi[i] < sig[i])

        if use_bias:
            b = bias_for(t, by_date, dates)
            if b > 0:
                sell = False
            elif b < 0:
                buy = False
            else:
                buy = sell = False
        if not (buy or sell):
            continue

        is_buy = buy
        entry = c[i]
        m5_slice = m5.iloc[: i + 2]
        sl = s.sanitize_stop(s.calc_stop_loss(m5_slice, is_buy, sym.point),
                             entry, is_buy, True, sym.point)
        m15_slice = m15.loc[: times[i]]
        tps = s.ladder_or_fallback(m15_slice, is_buy, entry, sl) if not m15_slice.empty \
            else s.ladder_or_fallback(pd.DataFrame(), is_buy, entry, sl)
        tps = [x for x in tps if (x > entry if is_buy else x < entry)]
        if tps:
            tps[0] = s.sanitize_stop(tps[0], entry, is_buy, False, sym.point)

        sim = simulate(highs, lows, c, i, entry, sl, tps, is_buy)
        if sim is None:
            continue
        r, hit, status = sim
        outcome = ("OPEN" if status == "open" else
                   "WIN" if r > WIN_EPS else "LOSS" if r < -WIN_EPS else "BREAKEVEN")
        trades.append(Trade(sym, "BUY" if is_buy else "SELL", t, entry, sl,
                            tps, round(r, 2), hit, outcome))
    return trades, "ok"


# ---------------------------------------------------------------------------
# Reporting + optional Telegram posting
# ---------------------------------------------------------------------------
def fmt_trade_msg(tr: Trade) -> str:
    d = tr.symbol.digits
    arrow = "🟢" if tr.direction == "BUY" else "🔴"
    sast = tr.time_utc.replace(tzinfo=timezone.utc).astimezone(s.SAST)
    emoji = {"WIN": "✅", "LOSS": "❌", "BREAKEVEN": "➖", "OPEN": "⏳"}[tr.outcome]
    lines = [
        f"📜 *[BACKTEST]* {arrow} {tr.direction} — *{tr.symbol.name}*",
        f"🗓 {sast.strftime('%a %d %b %Y · %H:%M')} SAST (this already happened)",
        f"Result: {emoji} *{tr.outcome}*  ({tr.r_multiple:+.2f}R)",
        f"Entry `{s.fmt(tr.entry, d)}`  ·  SL `{s.fmt(tr.sl, d)}`",
        "Take-profits:",
    ]
    if tr.tps:
        for idx, tp in enumerate(tr.tps, 1):
            hit = idx <= tr.tps_hit
            mark = "✅ hit" if hit else "❌ not reached"
            lines.append(f"   • TP{idx} `{s.fmt(tp, d)}` — {mark}")
    else:
        lines.append("   • (no structural targets found)")
    lines.append("_Simulated on public data — not a real fill._")
    return "\n".join(lines)


def summarise(all_trades):
    if not all_trades:
        return "No signals fired in the last 50 days on public data."
    wins = [t for t in all_trades if t.outcome == "WIN"]
    losses = [t for t in all_trades if t.outcome == "LOSS"]
    be = [t for t in all_trades if t.outcome == "BREAKEVEN"]
    op = [t for t in all_trades if t.outcome == "OPEN"]
    total_r = sum(t.r_multiple for t in all_trades)
    n = len(all_trades)
    wr = 100.0 * len(wins) / n if n else 0
    lines = [
        "📊 *SINAI 50-DAY BACKTEST SUMMARY*",
        f"Total signals: *{n}*",
        f"Wins: {len(wins)}  |  Losses: {len(losses)}  |  BE: {len(be)}  |  Still open: {len(op)}",
        f"Hit rate: {wr:.0f}%",
        f"Total: *{total_r:+.1f}R*   (avg {total_r/n:+.2f}R per trade)",
        "",
        "⚠️ _Public data, no spread/slippage/swaps. R = multiples of risk, "
        "NOT Rand. Past != future. Confirm everything on MT5._",
    ]
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--post", action="store_true",
                    help="Post the backtest history + summary to Telegram.")
    ap.add_argument("--throttle", type=float, default=3.0,
                    help="Seconds between Telegram messages (rate-limit safety).")
    ap.add_argument("--max-post", type=int, default=80,
                    help="Max individual history messages to post.")
    ap.add_argument("--no-bias", action="store_true")
    ap.add_argument("--to", choices=["group", "me"], default="group",
                    help="Where to post: 'group' (TELEGRAM_CHAT_ID) or "
                         "'me' (TELEGRAM_PERSONAL_CHAT_ID, your private chat).")
    args = ap.parse_args()

    token = os.environ.get("TELEGRAM_BOT_TOKEN", "")
    if args.to == "me":
        chat_id = os.environ.get("TELEGRAM_PERSONAL_CHAT_ID", "") \
            or os.environ.get("TELEGRAM_CHAT_ID", "")
    else:
        chat_id = os.environ.get("TELEGRAM_CHAT_ID", "")
    if args.post and (not token or not chat_id):
        print("ERROR: TELEGRAM_BOT_TOKEN / TELEGRAM_CHAT_ID not set.", file=sys.stderr)
        return 2

    all_trades = []
    print(f"=== Sinai 50-day backtest ({'POST' if args.post else 'DRY RUN'}) ===")
    for sym in s.WATCHLIST:
        try:
            trades, reason = backtest_symbol(sym, use_bias=not args.no_bias)
        except Exception as e:
            print(f"[{sym.key:7}] ERROR: {e}")
            continue
        all_trades.extend(trades)
        tot = sum(t.r_multiple for t in trades)
        print(f"[{sym.key:7}] {len(trades):3d} signals  {tot:+.1f}R  ({reason})")

    all_trades.sort(key=lambda t: t.time_utc)
    print()
    print(summarise(all_trades).replace("*", "").replace("_", ""))

    if args.post:
        print("\nPosting to Telegram (oldest first)...")
        s.send_telegram(token, chat_id,
                        "📜 *Loading 50-day backtest history below...* "
                        "(these trades already happened)")
        time.sleep(args.throttle)
        for tr in all_trades[-args.max_post:]:
            s.send_telegram(token, chat_id, fmt_trade_msg(tr))
            time.sleep(args.throttle)
        s.send_telegram(token, chat_id, summarise(all_trades))
        print("Done.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
