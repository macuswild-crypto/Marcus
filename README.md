# Marcus

Interim BUY/SELL signal bot — a free, phone-friendly stand-in for the
**EA_Sinai** MetaTrader 5 Expert Advisor, to use **while you wait for the VPS**
that will run the real EA.

It watches **Bitcoin, Gold and Silver**, applies the *exact same entry logic* as
EA_Sinai, and sends you a loud **Telegram alert** the moment a signal fires. You
then place the trade yourself on the MT5 mobile app. No VPS, no server, no cost.

---

## How it mirrors EA_Sinai

| EA_Sinai rule | This bot |
|---|---|
| EMA(200) on close | ✅ same |
| RSI(8) vs its 14-period SMA signal line | ✅ same |
| ADX(14) must be **> 25** | ✅ same |
| **BUY** = price crosses **above** EMA **and** RSI crosses **above** its signal on the **same** closed candle | ✅ same |
| **SELL** = the mirror image | ✅ same |
| Daily **4H bias** gate (last 4H candle of previous day: green=buys, red=sells, doji=no trade) | ✅ same |
| **Stop loss** — Fair Value Gap edge, else recent swing, else window extreme | ✅ same logic, sent in the alert |
| **3 take profits** — nearest structural M15 targets (swings + FVGs), R-multiple fallback (2R/3R/4R) | ✅ same logic, sent in the alert |
| Lot sizing / 3-order split / live order placement | ❌ not included — this is **alert-only**; you place/manage the trade |

### What every alert contains
A confirmed signal sends you a Telegram message with:
- Direction (🟢 BUY / 🔴 SELL), symbol, timeframe and price
- **Entry** (≈ signal candle close)
- 🛑 **Stop Loss** + where it came from (`FVG` or `swing`)
- 🎯 **TP1 / TP2 / TP3** — three *different* take profits, each with its reward-to-risk (e.g. `2.4R`) and whether it's a `structural` level or an R-multiple fallback
- RSI / signal / ADX readout and the day's 4H bias

> The stop loss is measured on your signal timeframe; the take-profit targets are
> read from the **M15** chart, exactly like the EA.

### The two kinds of alert you'll get
Both arrive through the same bot, so they make the same loud notification:

1. 🟢/🔴 **Entry signal** — the confirmed BUY/SELL, split into **3 trades**
   (same entry and stop loss, one per take-profit: TP1, TP2, TP3).
2. 🎯/🛑 **TP / SL hit** — after an entry, the bot keeps watching that trade and
   pings you the instant price reaches **TP1, TP2, TP3 or the Stop Loss**.

### What's different (and why)
- **Data source:** free Yahoo Finance. Gold/Silver use the **futures** symbols
  `GC=F` / `SI=F` (Yahoo's spot `XAUUSD=X`/`XAGUSD=X` return no data). Futures
  track spot closely enough for crossover alerts, but prices will differ slightly
  from your broker's MT5 feed — **treat alerts as a heads-up, then confirm on MT5.**
- **Timing:** signals are evaluated on **closed candles**, checked every ~5 min by
  GitHub Actions. The strategy runs on **5m** entries with **15m** take-profit
  zones and a **4H** daily bias. Because the free scheduler only fires every
  ~5 minutes (and can be a few minutes late), 5m alerts may arrive **slightly
  late** — fine as a heads-up, but real-time 5m execution belongs on the VPS.

---

## One-time setup (about 10 minutes, all free)

### 1. Create your Telegram bot

> **Why you have to create it (I can't hand you a ready-made channel):** the bot
> token and chat must live on *your own* Telegram account — that's what keeps the
> alerts private to you and lets the bot message you. It only takes about 3
> minutes. You end up with your own private alert feed.

1. In Telegram, message **@BotFather** → send `/newbot` → follow the prompts.
2. Copy the **bot token** it gives you (looks like `123456:ABC-DEF...`).
3. Send any message (e.g. `hi`) to your new bot so it can reply to you.
4. Get your **chat id**: open this URL in a browser (paste your token in):
   `https://api.telegram.org/bot<YOUR_TOKEN>/getUpdates`
   Look for `"chat":{"id":123456789}` — that number is your chat id.

#### Prefer a "channel" you just open? (optional)
If you'd rather the alerts land in a dedicated **channel** (so it looks like a
signals channel you scroll through):
1. Create a new **Channel** in Telegram (can be private).
2. Add your bot as an **Administrator** of the channel.
3. Use the **channel's** chat id as `TELEGRAM_CHAT_ID` (for channels it's a
   negative number like `-1001234567890`; get it from the same `getUpdates` URL
   after posting in the channel, or via @userinfobot).

Everything else stays the same — the bot posts the BUY/SELL alerts into that
channel and you just open it.

### 2. Add the secrets to GitHub
In this repo: **Settings → Secrets and variables → Actions → New repository secret**
- `TELEGRAM_BOT_TOKEN` = your bot token
- `TELEGRAM_CHAT_ID` = your chat id

### 3. Turn the schedule on
- Go to the **Actions** tab and enable workflows if prompted.
- Open **Marcus Signals** → **Run workflow** to test it once immediately.
- After that it runs itself every ~5 minutes.

### 4. Make the alert LOUD on your phone
In the Telegram app: open the chat with your bot → tap its name →
**Notifications/Sound** → pick a loud custom tone and disable mute. That's your
"signal."

---

## Configuration

All settings live in the `env:` block of
[`.github/workflows/signals.yml`](.github/workflows/signals.yml) and default to
the EA_Sinai values:

| Variable | Default | Meaning |
|---|---|---|
| `SYMBOLS` | `BTC-USD:BTC,GC=F:GOLD,SI=F:SILVER` | `yahooSymbol:Label` pairs (separator is `:`) |
| `SIGNAL_TIMEFRAME` | `5m` | entry-signal candle timeframe (`5m`, `15m`, `30m`, `1h`) |
| `EMA_PERIOD` | `200` | EMA period |
| `RSI_FAST` | `8` | RSI period |
| `RSI_SIGNAL` | `14` | SMA period of the RSI signal line |
| `ADX_PERIOD` | `14` | ADX period |
| `ADX_THRESHOLD` | `25` | minimum ADX for a valid signal |
| `USE_BIAS_FILTER` | `true` | enable the daily 4H bias gate |
| `BIAS_NO_TRADE_DOJI` | `true` | block trades on a doji bias candle |
| `BIAS_TZ_OFFSET_HOURS` | `0` | shift UTC to match your broker's server day start |
| `TARGET_TIMEFRAME` | `15m` | timeframe the take-profit targets are read from |
| `FVG_LOOKBACK` | `3` | candles scanned for the stop-loss Fair Value Gap |
| `SWING_LOOKBACK` | `20` | candles scanned for the stop-loss swing |
| `TARGET_SCAN` | `50` | M15 candles scanned for take-profit targets |
| `BUFFER_PCT` | `0.0` | cushion beyond SL/TP, as a fraction of price (e.g. `0.0005` = 0.05%) |
| `TRACK_TRADES` | `true` | alert when TP1/TP2/TP3 or the stop loss is reached |

> **Tip:** if your MT5 broker's server day doesn't start at 00:00 UTC, set
> `BIAS_TZ_OFFSET_HOURS` so the 4H bias candle matches what EA_Sinai sees.

---

## Run it locally / on your phone (Termux) instead

You can also run it on demand without GitHub:

```bash
pip install -r requirements.txt

export TELEGRAM_BOT_TOKEN="123456:ABC..."
export TELEGRAM_CHAT_ID="123456789"

python -m bot.main
```

Without the Telegram variables set, signals are printed to the screen — handy for
testing. On Android, the same commands work inside the **Termux** app.

---

## Backtesting

Replay the exact strategy over recent history to see how it would have done:

```bash
# Last 10 days (default), most-faithful 15-minute outcome simulation
python -m bot.backtest

# Longer sample. Free 15m data is only ~60 days, so for a wider window set
# the outcome timeframe to 1h (coarser, more pessimistic on ambiguous candles)
BACKTEST_DAYS=170 SIM_TIMEFRAME=1h python -m bot.backtest
```

It prints a day-by-day won/lost breakdown plus a summary (win rate, days
won/lost, TP1/TP2/TP3 hit counts, total R).

### See the history in Telegram
Run the **Marcus History** workflow from the Actions tab (pick how many days),
and it posts every backtested trade — entry, stop, all 3 TPs and the outcome —
into your Telegram chat so you can scroll through them. Locally:

```bash
BACKTEST_DAYS=30 BACKTEST_SEND_TELEGRAM=true python -m bot.backtest
```

> **Read results with care.** This uses free Yahoo data (gold/silver = futures,
> not your broker's spot), can't know intrabar order (a single candle that spans
> both a TP and the stop is scored as a stop = worst case), and ignores
> spread/commission/slippage. Treat it as a rough sanity check — the definitive
> test is MT5's Strategy Tester with your broker's quality data.

---

## Project layout

```
bot/
  indicators.py   EMA, Wilder RSI, RSI signal SMA, Wilder ADX (match MT5)
  strategy.py     simultaneous-crossover signal + daily 4H bias
  levels.py       structural stop loss (FVG/swing) + 3 take profits (M15)
  monitor.py      tracks an open trade and detects TP/SL hits
  data.py         free Yahoo Finance OHLC + 4H resampling
  notify.py       Telegram delivery (falls back to stdout)
  main.py         orchestration, config, per-candle de-duplication
  backtest.py     walk-forward backtest of the full strategy
.github/workflows/signals.yml   free scheduled run (cron every 5 min)
requirements.txt
```

---

## ⚠️ Disclaimer

This is an **alerting aid**, not financial advice and not an auto-trader. It can
miss or mistime signals (free data, best-effort scheduling, futures vs spot
differences). Always confirm on your MT5 chart before entering, and manage your
own risk. The full automated execution stays in the EA_Sinai EA on your VPS.
