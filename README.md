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
| FVG/swing stop-loss, M15 targets, 3-trade split, lot sizing | ❌ not included — this is **alert-only**; you place/manage the trade |

### What's different (and why)
- **Data source:** free Yahoo Finance. Gold/Silver use the **futures** symbols
  `GC=F` / `SI=F` (Yahoo's spot `XAUUSD=X`/`XAGUSD=X` return no data). Futures
  track spot closely enough for crossover alerts, but prices will differ slightly
  from your broker's MT5 feed — **treat alerts as a heads-up, then confirm on MT5.**
- **Timing:** signals are evaluated on **closed candles**, checked every ~5 min by
  GitHub Actions. Best for **15m / 1h / 4h** strategies (not sub-minute scalping).

---

## One-time setup (about 10 minutes, all free)

### 1. Create your Telegram bot
1. In Telegram, message **@BotFather** → send `/newbot` → follow the prompts.
2. Copy the **bot token** it gives you (looks like `123456:ABC-DEF...`).
3. Send any message (e.g. `hi`) to your new bot so it can reply to you.
4. Get your **chat id**: open this URL in a browser (paste your token in):
   `https://api.telegram.org/bot<YOUR_TOKEN>/getUpdates`
   Look for `"chat":{"id":123456789}` — that number is your chat id.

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
| `SIGNAL_TIMEFRAME` | `1h` | candle timeframe (`15m`, `30m`, `1h`, `90m`, `1d`) |
| `EMA_PERIOD` | `200` | EMA period |
| `RSI_FAST` | `8` | RSI period |
| `RSI_SIGNAL` | `14` | SMA period of the RSI signal line |
| `ADX_PERIOD` | `14` | ADX period |
| `ADX_THRESHOLD` | `25` | minimum ADX for a valid signal |
| `USE_BIAS_FILTER` | `true` | enable the daily 4H bias gate |
| `BIAS_NO_TRADE_DOJI` | `true` | block trades on a doji bias candle |
| `BIAS_TZ_OFFSET_HOURS` | `0` | shift UTC to match your broker's server day start |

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

## Project layout

```
bot/
  indicators.py   EMA, Wilder RSI, RSI signal SMA, Wilder ADX (match MT5)
  strategy.py     simultaneous-crossover signal + daily 4H bias
  data.py         free Yahoo Finance OHLC + 4H resampling
  notify.py       Telegram delivery (falls back to stdout)
  main.py         orchestration, config, per-candle de-duplication
.github/workflows/signals.yml   free scheduled run (cron every 5 min)
requirements.txt
```

---

## ⚠️ Disclaimer

This is an **alerting aid**, not financial advice and not an auto-trader. It can
miss or mistime signals (free data, best-effort scheduling, futures vs spot
differences). Always confirm on your MT5 chart before entering, and manage your
own risk. The full automated execution stays in the EA_Sinai EA on your VPS.
