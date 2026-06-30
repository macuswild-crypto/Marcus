# Sinai Signals — Telegram Signal Bot (master reference)

This document locks in EVERYTHING about the Telegram signal bot so we can
always come back and fix or change any part. It is SEPARATE from:
  * `EA_Sinai.mq5` (the MetaTrader 5 Expert Advisor that places trades), and
  * Marcus's older "Sinai" Telegram bot.

The Telegram bot here is **alert-only** — it scans markets and sends signal
messages. It does NOT place trades.

---

## 1. The big picture (how it runs)

- It runs **free on GitHub Actions** (the cloud). **No PC and no VPS needed.**
- A scheduled workflow wakes up every few minutes, runs a Python script that
  fetches market data, checks the strategy, and posts to Telegram if a fresh
  signal appears.
- Marcus works from a phone, so everything is operated from the GitHub
  **Actions tab** and from inside the Telegram group.

```
GitHub Actions (cron)  ->  Python scanner  ->  Dukascopy data
                                           ->  Telegram Bot API  ->  your group
```

---

## 2. Files and what each one does

| File | Purpose |
|------|---------|
| `sinai_signals/sinai_signals.py` | The live scanner: data fetch, indicators, signal logic, SL/TP, Telegram send, demo signals, chat lock/unlock. |
| `sinai_signals/backtest.py` | Replays ~50 days, simulates the TP-ladder outcome of each trade, posts history + summary to Telegram. |
| `sinai_signals/requirements.txt` | Python deps: `dukascopy-python`, `pandas`, `numpy`, `requests`. |
| `sinai_signals/.gitignore` | Ignores `__pycache__`, `*.pyc`, `state.json`. |
| `.github/workflows/sinai-signals.yml` | The every-5-min live scanner (cron `*/5`). |
| `.github/workflows/sinai-tools.yml` | Manual buttons: `demo`, `backtest`, `backtest_me`, `mute`, `unmute`. |

---

## 3. Data source (IMPORTANT — this is what makes prices accurate)

- Data comes from **Dukascopy** (a real Swiss ECN broker, free historical feed)
  via the `dukascopy-python` library. This gives **spot prices that closely
  match TradingView / MT5**, NOT Yahoo futures.
- **Requires Python 3.10+** (the workflows use 3.12). Do NOT downgrade.
- Why we switched: Yahoo gave gold/index *futures* (gold was ~$20 off spot),
  which made signals and the backtest "completely off".
- Instruments are mapped per symbol via the `duka` field on each `Symbol`
  in `sinai_signals.py` (e.g. gold = `INSTRUMENT_FX_METALS_XAU_USD`,
  DAX = `INSTRUMENT_IDX_EUROPE_E_DAAX`).
- Timeframes fetched natively: 5m (signals + stop), 15m (TP ladder),
  4H (daily bias). No resampling.
- Honest note: Dukascopy is very close to but NOT identical to Marcus's own
  broker. Every signal still says "confirm on your MT5 before entering".

---

## 4. The strategy (mirrors EA_Sinai)

Constants live at the top of `sinai_signals.py`:
- `EMA_PERIOD=200`, `RSI_FAST=8`, `RSI_SIGNAL=14` (SMA of RSI),
  `ADX_PERIOD=14`, `ADX_THRESHOLD=25.0`
- `FVG_LOOKBACK=3`, `SWING_LOOKBACK=20`, `TARGET_SCAN=50`, `BUFFER_POINTS=20`
- `MAX_LADDER_TPS=5` (how many TPs shown), `FRESHNESS_MINUTES=20`

Logic:
- **Entry (M5):** same-candle crossover of price/EMA(200) AND RSI(8)/its
  14-SMA signal, with ADX(14) > 25. See `evaluate()`.
- **Bias (H4):** last completed 4H candle of the previous day. Green = buys
  only, red = sells only, doji = no trades. Day boundary = 00:00 UTC =
  02:00 SAST. See `daily_bias()`.
- **Stop (M5):** FVG edge (last 3) else recent swing (20-bar) + buffer, forced
  onto the correct side via `sanitize_stop()`. See `calc_stop_loss()`.
- **Targets (M15):** swing highs/lows + FVG edges beyond entry = the TP ladder.
  See `build_ladder()` / `ladder_or_fallback()`.

Indicators use Wilder smoothing to match MetaTrader: `wilder_rsi()`,
`wilder_adx()`, `ema()`.

---

## 5. Watchlist (which markets are scanned)

In `sinai_signals.py`:
- `ALL_SYMBOLS` = all 14 defined markets (gold, silver, BTC, 7 FX majors,
  US30, GER40, US500, US100).
- `ACTIVE_KEYS` = the ones actually scanned. **Currently trimmed to the
  best-behaving ones:** `["XAUUSD","XAGUSD","BTCUSD","USDCHF","NZDUSD","GER40"]`.
- To scan more/fewer markets: just edit `ACTIVE_KEYS`. (Selection is
  curve-fit/biased — past winners are not guaranteed future winners.)

---

## 6. Secrets (set in GitHub repo Settings -> Secrets and variables -> Actions)

| Secret | What it is |
|--------|-----------|
| `TELEGRAM_BOT_TOKEN` | The bot token from @BotFather. |
| `TELEGRAM_CHAT_ID` | The **group** chat id (negative number, e.g. `-100...`). |
| `TELEGRAM_PERSONAL_CHAT_ID` | (optional) Marcus's private chat id (positive number) for `backtest_me`. The bot must have been "Started" in a private chat first. |

---

## 7. Telegram setup recap (one-time, from the phone)

1. @BotFather -> `/newbot` -> get token. Then `/setprivacy` -> **Disable**
   (so the bot can read `/mute` `/unmute` in the group).
2. Create a Telegram **group**, add the bot, and **promote it to admin** with
   "Ban/restrict users" rights (needed for mute/unmute).
3. Get the group id: open the browser to
   `https://api.telegram.org/bot<TOKEN>/getUpdates` after sending a message
   in the group; look for `"chat":{"id":-100...}`.
4. Save the secrets (section 6).
5. Test from Actions tab -> "Sinai Tools" -> `demo`.
6. To show people it works, share the **group invite link** (group -> name ->
   Invite via Link), NOT the bot link (the bot link only shows a "Start" page).

---

## 8. Controls (day-to-day use)

- **Live signals:** `sinai-signals.yml` runs automatically every 5 min.
- **Lock chat:** type `/mute` (or `/lock`) in the group. Picked up on the next
  scan (~5 min). Instant version: Actions -> Sinai Tools -> `mute`.
- **Unlock chat:** `/unmute` (or `/unlock`), or Sinai Tools -> `unmute`.
- **Dummy test signals:** Sinai Tools -> `demo`.
- **50-day history to group:** Sinai Tools -> `backtest`.
- **50-day history to me privately:** Sinai Tools -> `backtest_me`.
- Only group **admins** can mute/unmute.

---

## 9. How to change common things

| Want to change... | Do this |
|---|---|
| How often it scans | Edit the `cron` in `.github/workflows/sinai-signals.yml` (e.g. `*/15`). 5-min needs a **public** repo (free unlimited minutes); private burns the free 2000 min/month in days. |
| Which markets | Edit `ACTIVE_KEYS` in `sinai_signals.py`. |
| ADX filter strength | `ADX_THRESHOLD` in `sinai_signals.py`. |
| How many TPs shown | `MAX_LADDER_TPS`. |
| "Market active" freshness window | `FRESHNESS_MINUTES`. |
| Signal message wording | `build_message()` in `sinai_signals.py`. |
| Backtest message wording | `fmt_trade_msg()` in `backtest.py`. |
| Backtest length | `LOOKBACK_DAYS` in `backtest.py`. |
| Send live signals to a 2nd chat too | Not built yet — would extend `send_telegram` calls / add a second chat id. |

---

## 10. Backtest snapshot (on accurate Dukascopy data, 6 trimmed markets)

- 106 signals, **54% hit rate, +31.8R total, avg +0.30R/trade**.
- Per market: XAUUSD +9.1R, XAGUSD +4.1R, BTCUSD -1.4R, USDCHF +2.1R,
  NZDUSD +10.2R, GER40 +7.8R.
- HONEST: ignores spread/slippage/swaps (which lower the real result), small
  50-day sample, selection-biased. R = multiples of risk, NOT Rand.
  Past != future. Indication only — confirm on MT5.

---

## 11. Hard limits / honest truths (do not forget)

- The bot is **alert-only**; it never trades.
- MT5 mobile cannot run EAs or send WebRequests; the live-trade path still
  needs the EA on a Windows desktop/VPS.
- The only way to match Marcus's EXACT broker prices is his broker's own MT5
  data (needs a VPS). Dukascopy is the closest free substitute.
- GitHub cron is best-effort (can lag a few minutes).
- Never fabricate returns. Always label public-data results as indications.

---

## 12. Running it locally (for debugging)

```
cd sinai_signals
python3.12 -m pip install -r requirements.txt
python3.12 sinai_signals.py --dry-run --ignore-freshness   # print, no send
python3.12 backtest.py                                      # print backtest
```
(`--dry-run` prints instead of sending; `backtest.py --post --to group|me`
sends to Telegram.)
