---
inclusion: always
---

# EA_Sinai Project — Full Context (saved for continuity)

This file captures everything worked on so a future session can continue seamlessly.

## Repo / files
- Repo: `macuswild-crypto/Marcus`
- Main file: `EA_Sinai.mq5` (MQL5 MetaTrader 5 Expert Advisor)
- Work lives on branch `add-daily-4h-bias-filter` -> Pull Request #2 (NOT on `main`, which only has README).
- Current version property: 1.60.

## The user (Marcus)
- Based in South Africa (SAST = UTC+2). Works mostly from his PHONE; has no Windows PC / VPS.
- Cannot view files on a filesystem — prefers the full code pasted into chat to copy, or reviewing via GitHub PR.
- Account is small (R200 ZAR ~= $12). Wants to run the bot on GOLD, SILVER and BITCOIN at the SAME TIME on ONE account.
- Has a Telegram bot called "Sinai" (separate, not in this repo). Wanted Telegram->MT5 auto-execution discussed; the only realistic free path is a broker free VPS (he has no PC). Telegram code was never actually in the repo (only GitHub repo "secrets" TELEGRAM_BOT_TOKEN / TELEGRAM_CHAT_ID exist under Settings; the program that uses them was never committed).
- IMPORTANT: be brutally honest, never fabricate backtest numbers or returns.

## Strategy (as implemented)
- ENTRY (timeframe = M5, fixed regardless of chart): simultaneous crossover on the SAME candle of
  (1) price crossing EMA(200) and (2) RSI(8) crossing its 14-period SMA signal line, PLUS ADX(14) > 25.
  On a signal it opens 3 trades.
- DAILY BIAS (timeframe = H4): bias candle = the last completed 4H candle of the previous day
  (the 4H candle right before the first 4H candle of the new day; user's broker shows new-day candle at ~02:00 SAST).
  GREEN (close>open) -> buys only that day; RED -> sells only; DOJI -> no trades (configurable).
  Day boundary auto-detected from broker SERVER time -> works on any broker/timezone.
- STOP LOSS (timeframe = M5): previous swing high / bearish-FVG top (sells) or swing low / bullish-FVG bottom (buys).
- TAKE-PROFIT ZONES (timeframe = M15): swing highs/lows + FVG edges. "skip the first level" logic was REMOVED -> takes nearest levels.
- Fixed strategy timeframes via inputs: InpBiasTF=H4, InpSignalTF=M5, InpStopTF=M5, InpTargetTF=M15.

## Trade management (trailing ladder)
- With InpUseTrailing=true the 3 trades open with NO fixed TP; exits are handled by trailing:
  price reaches TP1 -> move SL to BREAK-EVEN (exactly entry, ZERO cushion — user confirmed 0);
  TP2 -> SL to TP1; TP3 -> SL to TP2; ... rides the trend; ladder extends as new structure forms.
  Trades only close when the trailing stop is hit. Only ever tightens the stop.
- NO TRADE LIMIT (it stacks new signals).

## Risk modes (dashboard buttons + hotkeys 1-5; risk split into 3 trades)
- LOW = 7%; MEDIUM = 7% + 50% of calc lot; HIGH = 7% + 100% (~14%); EDEN = 100% (very dangerous).
- HIGH SAFE (button + hotkey 5): 7.5% of balance + portion of LAST BATCH's profit.
  factor = 100% normally; 50% if the last batch made >= 50% of the account (throttle after a big win);
  reverts to 100% when a batch doesn't hit 50%. On a loss/no-history -> just the 7.5% base.
  "Last batch" = combined realized profit (profit+swap+commission) of the last 3 closed trades (user chose option a).

## Wait-for-new-day rule (added v1.60)
- Input InpWaitForNewDay=true. The EA takes NO positions until the new trading day's first 4H candle
  (the "2 o'clock" candle) opens — even right after being attached it waits for the next new-day candle.
  Uses broker server time; universal across brokers/timeframes.

## Safety fixes done
- SanitizeStop(): forces SL/TP onto the correct side of entry AND at least the broker minimum stop distance away
  (prevents "invalid stops" rejects + wrong-side stops). MinStopDistance() respects stops level + spread + buffer.

## Backtesting reality (be honest about this)
- This sandbox is Linux: NO MetaTrader5, NO MetaEditor, NO Strategy Tester, NO compiler. Cannot run/compile the EA here.
- We built a Python approximation (yfinance 5m data: GC=F gold, SI=F silver, BTC-USD, ZAR=X) in /projects/sandbox/backtest*.py.
  This is an INDICATION only — public futures data != the user's broker spot/spreads.
- Key honest findings to remember:
  * R200 is far too small: the broker MINIMUM LOT (0.03 total) forces massive over-leverage on a ~$12 account;
    a real broker would reject most orders (esp. BTC) for lack of margin. The huge "+2789%/5K" numbers from the
    first Yahoo sim were an ARTIFACT of that min-lot over-leverage — NOT real.
  * With proper R-multiples (the user's own MT5 R-based backtest), wins are mostly 0.1R–1.8R and full losses = -1.00R.
    Compounding R200 at 7%–14% per R gives only MODEST growth (~R250–320 over ~24 visible trades), not 5K.
  * Raising risk does NOT reach 5K — past ~20% per trade the account goes DOWN because -1R losses scale up too
    (e.g. 50% risk -> ~94% drawdown).
  * The combined gold+silver+BTC account is one numbered trade list (1..~60) hitting one balance; compounding the
    whole list already accounts for all three markets. We only ever saw trades 1–25 (missing #12 and 26+).
- The ONLY trustworthy numbers come from the user's MT5 Strategy Tester on his broker (real spreads + margin).

## Outstanding / next steps
- User may send the full ~60 Net R values to compound the exact R200 result (confirm 1R = which risk %).
- Possible: run a realistic-balance test (e.g. R20,000) so sizing obeys the % risk instead of min-lot.
- Possible: implement Telegram alerts/notifications inside the EA via WebRequest (needs api.telegram.org whitelisted,
  bot token + chat id as EA inputs since the EA can't read GitHub secrets).
- Always remind: compile in MetaEditor + run Strategy Tester (visual mode) before any live use.
