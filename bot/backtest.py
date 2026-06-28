"""Backtest the EA_Sinai strategy on free historical data.

This replays the *exact same* functions the live bot uses
(strategy.evaluate_signal, strategy.compute_bias, levels.build_trade_plan) bar
by bar, with no look-ahead, then simulates each signal's outcome on 15-minute
candles to see whether the stop loss or take profits were reached first.

Each signal is treated as 3 equal trades (same entry & stop, one per target),
matching the EA's 3-position split.

Outcome rules (conservative):
- A trade wins its target if price reaches that TP before the stop.
- If a single candle spans both the TP and the stop, we assume the STOP came
  first (worst case) so the win rate is not flattered.
- Trades still open when the window ends are scored as 0 (scratch).

Run:  python -m bot.backtest            (defaults: 10 days, 1h)
      BACKTEST_DAYS=60 python -m bot.backtest

IMPORTANT: this uses free Yahoo Finance data — crypto for BTC and *futures*
(GC=F, SI=F) for gold/silver — so prices differ slightly from your MT5 broker
and results are indicative, not exact. Short windows also give very few trades.
"""

from __future__ import annotations

import os
import time
from collections import defaultdict

import pandas as pd

from . import data, levels, strategy
from .notify import send_telegram

_TF_DELTA = {"15m": 15, "30m": 30, "60m": 60, "1h": 60, "90m": 90, "1d": 1440}


def _default_cfg() -> dict:
    return {
        "ema_period": 200,
        "rsi_fast": 8,
        "rsi_signal": 14,
        "adx_period": 14,
        "adx_threshold": 25.0,
        "use_bias": True,
        "no_trade_doji": True,
        "bias_tz_offset": 0,
        "fvg_lookback": 3,
        "swing_lookback": 20,
        "target_scan": 50,
        "buffer_pct": 0.0,
    }


def _apply_bias(direction, bias, cfg):
    if not direction or not cfg["use_bias"]:
        return direction
    if bias > 0 and direction == "SELL":
        return None
    if bias < 0 and direction == "BUY":
        return None
    if bias == 0 and cfg["no_trade_doji"]:
        return None
    return direction


def _simulate(plan, df_sim, entry_time):
    """Simulate the 3 trades with breakeven-after-TP1 management.

    Rule: all three positions share the original stop until TP1 prints. The
    instant TP1 is reached, Trade 1 banks its profit and the remaining two
    positions have their stop moved to entry (breakeven) — so they can only
    finish at their target (win) or at breakeven (0), never a full loss.

    A signal is therefore only a losing signal if the original stop is hit
    BEFORE TP1. Returns (outcomes, net_r, per_trade_r).
    Per-trade outcome is one of: 'TP', 'SL', 'BE', 'OPEN'.
    Ambiguous candles (range spans both levels) resolve to the stop side
    (conservative).
    """
    after = df_sim[df_sim.index > entry_time]
    is_buy = plan["direction"] == "BUY"
    entry = plan["entry"]
    stop = plan["stop"]
    tps = [tp["price"] for tp in plan["take_profits"]]
    rrs = [tp["rr"] for tp in plan["take_profits"]]

    open_ = [True, True, True]
    r = [0.0, 0.0, 0.0]
    outcomes = ["OPEN", "OPEN", "OPEN"]
    be_active = False

    def _close(i, value, tag):
        open_[i] = False
        r[i] = value
        outcomes[i] = tag

    for _, row in after.iterrows():
        hi, lo = float(row["high"]), float(row["low"])

        if not be_active:
            tp1_reached = (hi >= tps[0]) if is_buy else (lo <= tps[0])
            stop_reached = (lo <= stop) if is_buy else (hi >= stop)

            # Original stop before TP1 (or ambiguous same candle) -> full loss.
            if stop_reached and not tp1_reached:
                for i in range(3):
                    if open_[i]:
                        _close(i, -1.0, "SL")
                break
            if stop_reached and tp1_reached:
                for i in range(3):
                    if open_[i]:
                        _close(i, -1.0, "SL")
                break

            if tp1_reached:
                _close(0, rrs[0], "TP")          # Trade 1 banks TP1
                be_active = True                  # move runners to breakeven
                for i in (1, 2):                  # same candle may spike further
                    tp_i = (hi >= tps[i]) if is_buy else (lo <= tps[i])
                    if tp_i:
                        _close(i, rrs[i], "TP")
                continue
            continue

        # Breakeven active: runners stop at entry.
        be_stop = (lo <= entry) if is_buy else (hi >= entry)
        for i in (1, 2):
            if not open_[i]:
                continue
            tp_i = (hi >= tps[i]) if is_buy else (lo <= tps[i])
            if be_stop:                           # conservative: breakeven first
                _close(i, 0.0, "BE")
            elif tp_i:
                _close(i, rrs[i], "TP")
        if not open_[1] and not open_[2]:
            break

    net_r = sum(r) / 3.0
    return outcomes, net_r, r


def backtest_symbol(symbol, label, tf, days, cfg, target_tf="15m", sim_tf="5m"):
    df = data.fetch_ohlc(symbol, tf)
    if len(df) < cfg["ema_period"] + 30:
        print(f"[{label}] not enough data to backtest ({len(df)} rows).")
        return []

    indf = strategy.compute_indicators(
        df, cfg["ema_period"], cfg["rsi_fast"], cfg["rsi_signal"], cfg["adx_period"]
    )
    df_4h = data.resample_4h(df) if tf in ("1h", "60m") else data.resample_4h(data.fetch_ohlc(symbol, "1h"))
    df_targets = data.fetch_ohlc(symbol, target_tf)   # take-profit zones (15m)
    df_sim = data.fetch_ohlc(symbol, sim_tf)           # outcome simulation

    tf_delta = pd.Timedelta(minutes=_TF_DELTA.get(tf, 60))
    h4_delta = pd.Timedelta(hours=4)

    last_time = df.index[-1]
    window_start = last_time - pd.Timedelta(days=days)

    results = []
    warmup = cfg["ema_period"] + cfg["rsi_signal"] + 2

    # Iterate candidate signal bars (exclude the final, still-forming bar).
    for p in range(warmup, len(df) - 1):
        bar_time = df.index[p]
        if bar_time < window_start:
            continue

        sig = strategy.evaluate_signal(indf.iloc[p - 1 : p + 1], cfg["adx_threshold"])
        if sig["direction"] is None:
            continue

        entry_time = bar_time + tf_delta

        # Historical 4H bias (only candles fully closed by entry time).
        bias = 0
        if cfg["use_bias"]:
            closed_4h = df_4h[df_4h.index + h4_delta <= entry_time]
            if len(closed_4h) >= 2:
                bias = strategy.compute_bias(closed_4h, cfg["bias_tz_offset"])

        direction = _apply_bias(sig["direction"], bias, cfg)
        if direction is None:
            continue

        # Build the plan from data available at entry (no look-ahead).
        df_sl = df.iloc[: p + 1]
        df_t_hist = df_targets[df_targets.index <= entry_time]
        if len(df_t_hist) < 5:
            continue
        plan = levels.build_trade_plan(direction, sig["close"], df_sl, df_t_hist, cfg)
        if plan is None:
            continue

        outcomes, net_r, per_trade_r = _simulate(plan, df_sim, entry_time)

        results.append(
            {
                "symbol": label,
                "date": entry_time.strftime("%Y-%m-%d"),
                "time": entry_time.strftime("%Y-%m-%d %H:%M"),
                "direction": direction,
                "entry": plan["entry"],
                "stop": plan["stop"],
                "tps": [tp["price"] for tp in plan["take_profits"]],
                "rrs": [tp["rr"] for tp in plan["take_profits"]],
                "outcomes": outcomes,
                "net_r": net_r,
                "per_trade_r": per_trade_r,
            }
        )

    return results


def _print_report(all_results, days, tf):
    print("=" * 64)
    print(f"BACKTEST REPORT — last {days} days, {tf} signals")
    print("(free Yahoo data; gold/silver = futures; indicative only)")
    print("=" * 64)

    if not all_results:
        print("\nNo signals triggered in this window.")
        print("The strategy is strict (simultaneous EMA + RSI crossover, ADX>25,")
        print("aligned with the 4H bias), so short windows often produce 0 trades.")
        print("Try a longer window, e.g.  BACKTEST_DAYS=90 python -m bot.backtest")
        return

    all_results.sort(key=lambda r: r["time"])

    # Per-day breakdown.
    by_day = defaultdict(list)
    for r in all_results:
        by_day[r["date"]].append(r)

    print("\n--- DAY-BY-DAY ---")
    for day in sorted(by_day):
        day_r = sum(r["net_r"] for r in by_day[day])
        tag = "WON" if day_r > 0 else ("LOST" if day_r < 0 else "FLAT")
        print(f"\n{day}   ->  {tag}   (net {day_r:+.2f}R)")
        for r in by_day[day]:
            hits = ",".join(
                f"TP{i+1}:{oc}" for i, oc in enumerate(r["outcomes"])
            )
            print(
                f"   {r['symbol']:6s} {r['direction']:4s} @ {r['entry']:.4f}  "
                f"SL {r['stop']:.4f}  [{hits}]  net {r['net_r']:+.2f}R"
            )

    # Totals.
    wins = [r for r in all_results if r["net_r"] > 0]
    losses = [r for r in all_results if r["net_r"] < 0]
    flats = [r for r in all_results if r["net_r"] == 0]
    decided = len(wins) + len(losses)
    total_r = sum(r["net_r"] for r in all_results)

    # Per-target hit stats.
    tp_hits = [0, 0, 0]
    sl_first = 0
    for r in all_results:
        for i, oc in enumerate(r["outcomes"]):
            if oc == "TP":
                tp_hits[i] += 1
        if r["outcomes"][0] == "SL":
            sl_first += 1

    won_days = sum(1 for d in by_day if sum(x["net_r"] for x in by_day[d]) > 0)
    lost_days = sum(1 for d in by_day if sum(x["net_r"] for x in by_day[d]) < 0)

    print("\n" + "=" * 64)
    print("SUMMARY")
    print("=" * 64)
    print(f"Signals taken      : {len(all_results)}")
    print(f"Wins / Losses      : {len(wins)} / {len(losses)}  (flat: {len(flats)})")
    if decided:
        print(f"Win rate           : {len(wins) / decided * 100:.1f}%  (of decided signals)")
    print(f"Days won / lost    : {won_days} / {lost_days}")
    print(f"TP1 / TP2 / TP3 hit: {tp_hits[0]} / {tp_hits[1]} / {tp_hits[2]}")
    print(f"Stopped before TP1 : {sl_first}")
    print(f"Total result       : {total_r:+.2f}R")
    print("\nR = multiples of the stop-loss risk. Each signal = 3 equal trades.")


def _stats(all_results):
    by_day = defaultdict(list)
    for r in all_results:
        by_day[r["date"]].append(r)
    wins = sum(1 for r in all_results if r["net_r"] > 0)
    losses = sum(1 for r in all_results if r["net_r"] < 0)
    decided = wins + losses
    total_r = sum(r["net_r"] for r in all_results)
    won_days = sum(1 for d in by_day if sum(x["net_r"] for x in by_day[d]) > 0)
    lost_days = sum(1 for d in by_day if sum(x["net_r"] for x in by_day[d]) < 0)
    win_rate = (wins / decided * 100) if decided else 0.0
    return {
        "wins": wins, "losses": losses, "total_r": total_r,
        "won_days": won_days, "lost_days": lost_days, "win_rate": win_rate,
    }


def _fmt_history_trade(n, r):
    """One Telegram message describing a single backtested trade."""
    e = abs(r["entry"])
    dp = 2 if e >= 100 else (3 if e >= 10 else (4 if e >= 1 else 5))
    side = "\U0001F7E2" if r["direction"] == "BUY" else "\U0001F534"
    res = "\u2705 WON" if r["net_r"] > 0 else ("\u274C LOST" if r["net_r"] < 0 else "\u2796 FLAT")
    oc_map = {"TP": "\u2705", "SL": "\U0001F6D1", "BE": "\U0001F7E6", "OPEN": "\u23F3"}
    tps = "   ".join(
        f"TP{i+1} {tp:.{dp}f} {oc_map.get(oc, oc)}"
        for i, (tp, oc) in enumerate(zip(r["tps"], r["outcomes"]))
    )
    return (
        f"{side} <b>#{n} {r['symbol']} {r['direction']}</b>  —  {res} ({r['net_r']:+.2f}R)\n"
        f"{r['time']} UTC\n"
        f"Entry {r['entry']:.{dp}f}   |   SL {r['stop']:.{dp}f}\n"
        f"{tps}"
    )


def send_history_to_telegram(all_results, days):
    """Post the backtested trade history to Telegram, oldest first."""
    all_results.sort(key=lambda r: r["time"])
    s = _stats(all_results)

    send_telegram(
        f"\U0001F4DC <b>Marcus trade history — last {days} days</b>\n"
        f"{len(all_results)} trades · {s['wins']}W / {s['losses']}L · "
        f"win rate {s['win_rate']:.0f}% · total {s['total_r']:+.2f}R\n"
        f"\u26A0\uFE0F Simulated on free data (gold/silver = futures) — indicative only."
    )
    time.sleep(0.4)

    for n, r in enumerate(all_results, start=1):
        send_telegram(_fmt_history_trade(n, r))
        time.sleep(0.4)

    send_telegram(
        f"\u2705 End of history — {len(all_results)} trades, "
        f"{s['win_rate']:.0f}% win rate, {s['total_r']:+.2f}R total. "
        f"Scroll up to review each one."
    )


def write_history_markdown(all_results, days, path, tf):
    """Write a Markdown table of every backtested trade (date/hour/minute)."""
    all_results.sort(key=lambda r: r["time"])
    s = _stats(all_results)

    lines = [
        "# Marcus — Simulated Trade History",
        "",
        f"_Last {days} days · signal timeframe {tf} · 15m targets · 4H bias._  ",
        "_Simulated on free Yahoo data (gold/silver = futures) — indicative only, "
        "not your broker's exact fills._",
        "",
        f"**{len(all_results)} trades · {s['wins']} wins / {s['losses']} losses · "
        f"{s['win_rate']:.0f}% win rate · {s['total_r']:+.2f}R total**",
        "",
        "Each signal = 3 trades (same entry & stop, one per target). "
        "Outcome shows TP1/TP2/TP3 as `TP` (hit), `SL` (stopped), `BE` (breakeven), `OPEN`.",
        "",
        "| # | Date | Time (UTC) | Symbol | Dir | Entry | Stop | TP1 | TP2 | TP3 | Outcome | Net R |",
        "|---|------|-----------|--------|-----|-------|------|-----|-----|-----|---------|-------|",
    ]

    for n, r in enumerate(all_results, start=1):
        e = abs(r["entry"])
        dp = 2 if e >= 100 else (3 if e >= 10 else (4 if e >= 1 else 5))
        date, t = r["time"].split(" ")
        oc = "/".join(r["outcomes"])
        res = "✅WIN" if r["net_r"] > 0 else ("❌LOSS" if r["net_r"] < 0 else "➖FLAT")
        tp = r["tps"]
        lines.append(
            f"| {n} | {date} | {t} | {r['symbol']} | {r['direction']} | "
            f"{r['entry']:.{dp}f} | {r['stop']:.{dp}f} | "
            f"{tp[0]:.{dp}f} | {tp[1]:.{dp}f} | {tp[2]:.{dp}f} | "
            f"{res} ({oc}) | {r['net_r']:+.2f} |"
        )

    with open(path, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")


def main():
    days = int(os.environ.get("BACKTEST_DAYS", "10"))
    tf = os.environ.get("SIGNAL_TIMEFRAME", "5m").strip()
    target_tf = os.environ.get("TARGET_TIMEFRAME", "15m").strip()
    # Outcome simulation timeframe (finest available is most accurate).
    sim_tf = os.environ.get("SIM_TIMEFRAME", "5m").strip()
    cfg = _default_cfg()

    symbols = [("BTC-USD", "BTC"), ("GC=F", "GOLD"), ("SI=F", "SILVER")]
    all_results = []
    for symbol, label in symbols:
        try:
            all_results.extend(
                backtest_symbol(symbol, label, tf, days, cfg, target_tf=target_tf, sim_tf=sim_tf)
            )
        except Exception as exc:
            print(f"[{label}] backtest error: {exc}")

    _print_report(all_results, days, tf)
    print(f"(signal {tf} | targets {target_tf} | outcome {sim_tf})")

    # Optionally write a Markdown history file (date/hour/minute per trade).
    md_path = os.environ.get("BACKTEST_WRITE_MD", "").strip()
    if md_path and all_results:
        write_history_markdown(all_results, days, md_path, tf)
        print(f"Wrote trade history to {md_path}")

    # Optionally post the trade history to Telegram so it can be scrolled.
    send = os.environ.get("BACKTEST_SEND_TELEGRAM", "").strip().lower() in (
        "1", "true", "yes", "on",
    )
    if send and all_results:
        send_history_to_telegram(all_results, days)
        print(f"Sent {len(all_results)} history messages to Telegram.")
    elif send:
        send_telegram(
            f"\U0001F4DC Marcus history — no trades found in the last {days} days "
            f"on the {tf} timeframe."
        )


if __name__ == "__main__":
    main()
