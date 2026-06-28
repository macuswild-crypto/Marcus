"""Marcus interim signal scanner.

Loops over the configured symbols, evaluates the EA_Sinai entry rule on the
most recently closed candle, applies the daily 4H bias gate, de-duplicates so
each closed candle alerts at most once, and pushes BUY/SELL alerts to Telegram.

Designed to run on a schedule (e.g. GitHub Actions cron every 5 minutes).

Configuration (all optional, via environment variables):
    SIGNAL_TIMEFRAME     "1h" (also 15m, 30m, 90m, 1d)
    SYMBOLS              "BTC-USD:BTC,GC=F:GOLD,SI=F:SILVER"  (yahoo:label,...)
    EMA_PERIOD           200
    RSI_FAST             8
    RSI_SIGNAL           14
    ADX_PERIOD           14
    ADX_THRESHOLD        25
    USE_BIAS_FILTER      "true"
    BIAS_NO_TRADE_DOJI   "true"
    BIAS_TZ_OFFSET_HOURS 0      (shift UTC to your broker's server day start)
    TARGET_TIMEFRAME     "15m"  (timeframe used for take-profit targets)
    FVG_LOOKBACK         3       (candles scanned for the stop-loss FVG)
    SWING_LOOKBACK       20      (candles scanned for the stop-loss swing)
    TARGET_SCAN          50      (M15 candles scanned for take-profit targets)
    BUFFER_PCT           0.0     (cushion beyond SL/TP, as fraction of price)
    TRACK_TRADES         "true"  (alert when TP1/2/3 or SL is reached)
    WATCH_ALERTS         "true"  (early "setup forming" heads-up alerts)
    WATCH_ADX_FACTOR     0.85    (ADX must exceed threshold*this for a watch)
    WATCH_EMA_PCT        0.0015  (price within this fraction of EMA = "near")
    WATCH_RSI_GAP        3.0     (RSI within this of its signal = "near")
    TELEGRAM_BOT_TOKEN   -
    TELEGRAM_CHAT_ID     -
"""

from __future__ import annotations

import json
import os

from . import data, levels, monitor, strategy
from .notify import send_telegram

STATE_DIR = "state"
STATE_FILE = os.path.join(STATE_DIR, "state.json")

# Note: Yahoo symbols like "GC=F" contain "=", so the label separator is ":".
DEFAULT_SYMBOLS = "BTC-USD:BTC,GC=F:GOLD,SI=F:SILVER"


# --------------------------------------------------------------------------- #
# Config helpers
# --------------------------------------------------------------------------- #
def _env_int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, default))
    except (TypeError, ValueError):
        return default


def _env_float(name: str, default: float) -> float:
    try:
        return float(os.environ.get(name, default))
    except (TypeError, ValueError):
        return default


def _env_bool(name: str, default: bool) -> bool:
    val = os.environ.get(name)
    if val is None:
        return default
    return val.strip().lower() in ("1", "true", "yes", "on")


def _parse_symbols(raw: str) -> list[tuple[str, str]]:
    """Parse "yahoo:label,yahoo:label" -> [(yahoo, label), ...].

    The separator is ":" (not "=") because Yahoo symbols such as "GC=F"
    contain an "=" character.
    """
    pairs: list[tuple[str, str]] = []
    for chunk in raw.split(","):
        chunk = chunk.strip()
        if not chunk:
            continue
        if ":" in chunk:
            sym, label = chunk.split(":", 1)
            pairs.append((sym.strip(), label.strip()))
        else:
            pairs.append((chunk, chunk))
    return pairs


# --------------------------------------------------------------------------- #
# State (dedup) persistence
# --------------------------------------------------------------------------- #
def load_state() -> dict:
    try:
        with open(STATE_FILE, "r", encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return {}


def save_state(state: dict) -> None:
    os.makedirs(STATE_DIR, exist_ok=True)
    with open(STATE_FILE, "w", encoding="utf-8") as fh:
        json.dump(state, fh, indent=2)


# --------------------------------------------------------------------------- #
# Formatting
# --------------------------------------------------------------------------- #
def _decimals(price: float) -> int:
    """Pick a sensible number of decimals based on price magnitude."""
    p = abs(price)
    if p >= 100:
        return 2
    if p >= 10:
        return 3
    if p >= 1:
        return 4
    return 5


def format_message(label, symbol, tf, direction, sig, bias, plan) -> str:
    emoji = "\U0001F7E2" if direction == "BUY" else "\U0001F534"  # green / red circle
    bias_name = "BUYS only" if bias > 0 else ("SELLS only" if bias < 0 else "neutral")
    dp = _decimals(sig["close"])

    lines = [
        f"{emoji} <b>{direction} SIGNAL — {label}</b>",
        f"Symbol: <code>{symbol}</code>   TF: {tf}",
        f"Price: <b>{sig['close']:.{dp}f}</b>",
    ]

    if plan is not None:
        lines.append(f"Entry ~ <b>{plan['entry']:.{dp}f}</b>")
        lines.append(f"\U0001F6D1 Stop Loss: <b>{plan['stop']:.{dp}f}</b>  ({plan['stop_source']})")
        for i, tp in enumerate(plan["take_profits"], start=1):
            lines.append(
                f"\U0001F3AF TP{i}: <b>{tp['price']:.{dp}f}</b>  "
                f"({tp['rr']:.1f}R, {tp['kind']})"
            )
    else:
        lines.append("\u26A0\uFE0F Could not derive a structural stop loss for this signal.")

    lines.append(f"\u2014 RSI {sig['rsi']:.2f} / sig {sig['rsi_sig']:.2f} | ADX {sig['adx']:.2f}")
    lines.append(f"4H bias: {bias_name}")
    lines.append(f"Candle: {sig['bar_time']} UTC")
    lines.append("\u26A0\uFE0F Alert only — confirm and place the trade on MT5 yourself.")
    return "\n".join(lines)


def format_watch(label, symbol, tf, direction, w, bias) -> str:
    """Early heads-up that a BUY/SELL setup is forming (not yet confirmed)."""
    dp = _decimals(w["close"])
    side = direction.lower()
    return (
        f"\U0001F7E1 <b>POSSIBLE {direction} SETUP FORMING — {label}</b>\n"
        f"Symbol: <code>{symbol}</code>   TF: {tf}\n"
        f"Price: {w['close']:.{dp}f}   EMA: {w['ema']:.{dp}f}\n"
        f"RSI {w['rsi']:.2f} / sig {w['rsi_sig']:.2f} | ADX {w['adx']:.2f}\n"
        f"A {side} signal may trigger soon — the crossover is close.\n"
        f"\u23F3 Get ready, but this is NOT confirmed yet. Wait for the entry alert.\n"
        f"Candle: {w['bar_time']} UTC"
    )


def format_hit(label, symbol, trade, event) -> str:
    """Alert that price reached a take-profit or the stop loss of an open trade."""
    dp = _decimals(trade["entry"])
    direction = trade["direction"]

    if event == "SL":
        return (
            f"\U0001F6D1 <b>STOP LOSS HIT — {label}</b> ({direction})\n"
            f"Symbol: <code>{symbol}</code>\n"
            f"Price reached your stop at <b>{trade['stop']:.{dp}f}</b>.\n"
            f"Trade is done — exit now if you haven't already."
        )

    i = int(event[2:])
    level = trade["tps"][i - 1]
    dist = trade.get("stop_distance") or 0.0
    rr = abs(level - trade["entry"]) / dist if dist else 0.0
    final = "  (final target — trade complete)" if i == 3 else ""
    return (
        f"\U0001F3AF <b>TAKE PROFIT {i} HIT — {label}</b> ({direction})\n"
        f"Symbol: <code>{symbol}</code>\n"
        f"Price reached TP{i} at <b>{level:.{dp}f}</b>  (+{rr:.1f}R).{final}\n"
        f"Consider securing profit / moving your stop to lock it in."
    )


# --------------------------------------------------------------------------- #
# Per-symbol processing
# --------------------------------------------------------------------------- #
def _apply_bias(direction, bias, cfg):
    """Return (allowed_direction, block_reason)."""
    if not direction or not cfg["use_bias"]:
        return direction, None
    if bias > 0 and direction == "SELL":
        return None, "bias is BUYS-only"
    if bias < 0 and direction == "BUY":
        return None, "bias is SELLS-only"
    if bias == 0 and cfg["no_trade_doji"]:
        return None, "bias is neutral (doji)"
    return direction, None


def process_symbol(symbol, label, tf, cfg, state) -> None:
    df = data.fetch_ohlc(symbol, tf)
    min_rows = cfg["ema_period"] + cfg["rsi_signal"] + 5
    if len(df) < min_rows:
        print(f"[{label}] not enough data ({len(df)} rows, need {min_rows}) — skipping.")
        return

    # Drop the still-forming candle so iloc[-1] is the just-closed one.
    df_closed = df.iloc[:-1]
    indf = strategy.compute_indicators(
        df_closed, cfg["ema_period"], cfg["rsi_fast"], cfg["rsi_signal"], cfg["adx_period"]
    )
    sig = strategy.evaluate_signal(indf, cfg["adx_threshold"])
    watch = (
        strategy.evaluate_watch(indf, cfg["adx_threshold"], cfg)
        if cfg["enable_watch"]
        else {"direction": None}
    )

    # Daily 4H bias (always derived from 1h data resampled to 4H).
    bias = 0
    if cfg["use_bias"]:
        df_1h = data.fetch_ohlc(symbol, "1h")
        df_4h = data.resample_4h(df_1h)
        if len(df_4h) >= 2:
            bias = strategy.compute_bias(df_4h.iloc[:-1], cfg["bias_tz_offset"])

    # Per-symbol state; discard any old flat-format entry.
    st = state.get(symbol) or {}
    if "signal" not in st and "trade" not in st and "watch" not in st and st:
        st = {}

    # ---- 1) Manage an open trade: alert on TP/SL hits ----
    if cfg["track_trades"] and st.get("trade"):
        try:
            df_hits = data.fetch_ohlc(symbol, cfg["target_tf"])
            new_events, closed = monitor.check_trade_hits(st["trade"], df_hits)
            for ev in new_events:
                send_telegram(format_hit(label, symbol, st["trade"], ev))
                st["trade"].setdefault("hits", []).append(ev)
                print(f"[{label}] >>> {ev} HIT alert sent <<<")
            if closed:
                print(f"[{label}] trade closed (SL or final TP reached).")
                st.pop("trade", None)
        except Exception as exc:
            print(f"[{label}] hit-check error: {exc}")

    # ---- direction gating for a confirmed signal ----
    direction, blocked = _apply_bias(sig["direction"], bias, cfg)
    outcome = direction or (f"BLOCKED ({blocked})" if blocked else "no signal")
    print(
        f"[{label}] bar={sig['bar_time']} close={sig['close']:.5f} ema={sig['ema']:.5f} "
        f"rsi={sig['rsi']:.2f} sig={sig['rsi_sig']:.2f} adx={sig['adx']:.2f} "
        f"raw={sig['direction']} bias={bias} -> {outcome} | watch={watch['direction']}"
    )

    # ---- 2) Confirmed entry ----
    if direction:
        last = st.get("signal") or {}
        if last.get("bar_time") == sig["bar_time"] and last.get("direction") == direction:
            print(f"[{label}] entry already alerted for this candle — skipping.")
        else:
            entry = sig["close"]
            df_m15 = data.fetch_ohlc(symbol, cfg["target_tf"])
            df_m15_closed = df_m15.iloc[:-1] if len(df_m15) > 1 else df_m15
            plan = levels.build_trade_plan(direction, entry, df_closed, df_m15_closed, cfg)

            send_telegram(format_message(label, symbol, tf, direction, sig, bias, plan))
            print(f"[{label}] >>> {direction} ENTRY alert sent <<<")

            st["signal"] = {"bar_time": sig["bar_time"], "direction": direction}
            st.pop("watch", None)
            if cfg["track_trades"] and plan is not None:
                entry_time = (sig["bar_ts"] + monitor.tf_to_timedelta(tf)).isoformat()
                st["trade"] = {
                    "direction": direction,
                    "entry": plan["entry"],
                    "stop": plan["stop"],
                    "stop_distance": plan["stop_distance"],
                    "tps": [tp["price"] for tp in plan["take_profits"]],
                    "entry_time": entry_time,
                    "hits": [],
                }
        state[symbol] = st
        return

    # ---- 3) Early "setup forming" pre-alert ----
    if cfg["enable_watch"] and watch["direction"] and not st.get("trade"):
        wdir, _ = _apply_bias(watch["direction"], bias, cfg)
        if wdir:
            lastw = st.get("watch") or {}
            if lastw.get("bar_time") == watch["bar_time"] and lastw.get("direction") == wdir:
                print(f"[{label}] watch already alerted for this candle — skipping.")
            else:
                send_telegram(format_watch(label, symbol, tf, wdir, watch, bias))
                print(f"[{label}] >>> WATCH ({wdir}) pre-alert sent <<<")
                st["watch"] = {"bar_time": watch["bar_time"], "direction": wdir}

    state[symbol] = st


# --------------------------------------------------------------------------- #
# Entry point
# --------------------------------------------------------------------------- #
def main() -> None:
    cfg = {
        "ema_period": _env_int("EMA_PERIOD", 200),
        "rsi_fast": _env_int("RSI_FAST", 8),
        "rsi_signal": _env_int("RSI_SIGNAL", 14),
        "adx_period": _env_int("ADX_PERIOD", 14),
        "adx_threshold": _env_float("ADX_THRESHOLD", 25.0),
        "use_bias": _env_bool("USE_BIAS_FILTER", True),
        "no_trade_doji": _env_bool("BIAS_NO_TRADE_DOJI", True),
        "bias_tz_offset": _env_int("BIAS_TZ_OFFSET_HOURS", 0),
        "target_tf": os.environ.get("TARGET_TIMEFRAME", "15m").strip(),
        "fvg_lookback": _env_int("FVG_LOOKBACK", 3),
        "swing_lookback": _env_int("SWING_LOOKBACK", 20),
        "target_scan": _env_int("TARGET_SCAN", 50),
        "buffer_pct": _env_float("BUFFER_PCT", 0.0),
        "track_trades": _env_bool("TRACK_TRADES", True),
        "enable_watch": _env_bool("WATCH_ALERTS", True),
        "watch_adx_factor": _env_float("WATCH_ADX_FACTOR", 0.85),
        "watch_ema_pct": _env_float("WATCH_EMA_PCT", 0.0015),
        "watch_rsi_gap": _env_float("WATCH_RSI_GAP", 3.0),
    }
    tf = os.environ.get("SIGNAL_TIMEFRAME", "1h").strip()
    symbols = _parse_symbols(os.environ.get("SYMBOLS", DEFAULT_SYMBOLS))

    print(
        f"=== Marcus scanner === TF={tf} symbols={[s for s, _ in symbols]} "
        f"EMA={cfg['ema_period']} RSI={cfg['rsi_fast']}/{cfg['rsi_signal']} "
        f"ADX={cfg['adx_period']}>{cfg['adx_threshold']} bias={cfg['use_bias']}"
    )

    state = load_state()
    for symbol, label in symbols:
        try:
            process_symbol(symbol, label, tf, cfg, state)
        except Exception as exc:  # never let one symbol kill the run
            print(f"[{label}] ERROR: {exc}")
    save_state(state)
    print("=== scan complete ===")


if __name__ == "__main__":
    main()
