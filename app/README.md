# Sinai — Trading Bot Control App

A premium Android app (React Native / Expo) that acts as the control panel for the
**EA_Sinai** MetaTrader 5 Expert Advisor. View your bot, switch the symbol it trades,
change risk management, turn the bot on/off, run a chart scanner, track account growth,
and chat with the team — all from your phone.

> **Phase 1 (this build):** the complete app UI with realistic sample data.
> The bot controls and figures are not yet wired to a live MT5 account — that is
> Phase 2 (backend + VPS bridge), described in the roadmap below.

---

## Features

- **Trade tab** — centered brand emblem (drop in your own image), bot ON/OFF switch,
  symbol picker, risk selector (Low / Medium / High / Eden), a live-style **chart scanner**
  with strength bars, and your open trades.
- **Account tab** — linked MT5 account, equity, an account-growth chart, and summary stats.
- **Team tab** — an in-app group chat (no external Telegram/links) with a message composer.
- **Profile tab** — your name, MT5 login/server, account type, and VPS connection status.
- **Settings** — tap the menu (☰) on the top left to switch dark/light mode, change the
  accent color (blue / red), or log out.
- **Login** — connect with your MT5 account number, server, and password; choose **Live** or **Demo/Paper**.

**Colors:** blue, red, black, and white throughout. Profit is shown in blue, loss in red.

---

## Run it on your Android phone (fastest way)

You do **not** need Android Studio to preview it.

1. Install **Expo Go** from the Google Play Store on your phone.
2. On a computer, from this folder:
   ```bash
   cd app
   npm install
   npx expo start
   ```
3. Scan the QR code shown in the terminal with the Expo Go app. The app opens live on your phone.

## Build a real installable APK

Uses Expo's free cloud build service (EAS):
```bash
cd app
npm install -g eas-cli
eas login
eas build -p android --profile preview
```
EAS returns a link to download the `.apk` you can install on any Android device.

## Use your own centerpiece image

1. Put your image file in `app/assets/` (e.g. `app/assets/hero.png`).
2. In `app/src/assets/heroImage.ts`, change the export to:
   ```ts
   export const HERO_IMAGE = require('../../assets/hero.png');
   ```
That image then shows on the Login and Trade screens.

---

## Project structure

```
app/
  App.tsx                     # providers + auth gate + navigation
  src/
    theme/                    # colors + dark/light + accent (persisted)
    context/                  # AuthContext (login), BotContext (bot state)
    components/               # Card, buttons, header, settings sheet, screen wrapper
    screens/                  # Login, Trade, Account, Team, Profile
    navigation/Tabs.tsx       # bottom tab bar
    data/mock.ts              # sample data (replaced by live data in Phase 2)
    assets/heroImage.ts       # where you plug in your image
```

---

## Roadmap — wiring it to live trading (Phase 2+)

The app currently runs on sample data. To make the buttons actually control your bot:

1. **Backend service** (Node/Python) with secure login. Stores each user's desired state
   (on/off, symbol, risk) and relays it. Each account is isolated and authenticated, so no
   one can access another person's bot.
2. **VPS** running MetaTrader 5 + `EA_Sinai.mq5` 24/7.
3. **EA bridge** — extend the EA to read its control state and write status/trades/balance
   back through a shared channel (file or HTTP), so the app reflects and controls the live bot.
4. **Live data** — replace `src/data/mock.ts` with calls to the backend for real balance,
   equity, open trades, and account growth.
5. **Scanner** — run the same ADX + EMA-cross + RSI-cross logic across the watchlist on the
   VPS and surface matches in the app.

### Security note
A user's MT5 password is **never** stored on the device. In production it is sent once over
an encrypted connection to the backend, which links the account on the VPS. This app handles
real trading credentials, so the backend must use proper encryption, per-user isolation, and
authentication.

> **No tool can guarantee profits.** The scanner surfaces setups that match the strategy; it
> does not promise returns. Trading involves risk.
