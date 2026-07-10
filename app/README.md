# Sinai — Trading Bot Control App

A premium Android app (React Native / Expo) that acts as the control panel for the
**EA_Sinai** MetaTrader 5 Expert Advisor.

> **Phase 1 (this build):** the complete app experience on realistic sample data, plus the
> **mentor / invitation / approval flow (Option A — front-end)**. Live MT5/VPS trading and
> real cross-device approval are Phase 2 (backend), described in the roadmap below.

---

## Features

- **Trade tab** — centered brand emblem (your image), bot ON/OFF, symbol picker, risk
  selector (Low / Medium / High / Eden), live-style chart scanner, open trades.
- **Markets tab** — real interactive **TradingView charts** for each pair, with timeframe
  switching and an ADX(14) study overlaid to match the bot.
- **Account tab** — linked MT5 account, equity, account-growth chart, summary stats.
- **Team tab** — in-app group chat with composer.
- **Profile tab** — name, MT5 login/server, account type, VPS status.
- **Mentor / Invitations** — mentors get an invite code to share, plus an approvals panel to
  **Approve / Reject** people. Members land on a **"Waiting for approval"** screen and the app
  unlocks once approved. (Open it from the ☰ menu when signed in as a Mentor.)
- **Settings (☰)** — dark/light mode, accent color (blue / red), logout.
- **Login** — Member vs Mentor, MT5 number/server/password, Live vs Demo/Paper, invite code.

**Symbols:** Gold, Silver, Bitcoin, US30, US100, US500, Germany 40 (DAX).
**Colors:** blue / red / black / white. Profit = blue, loss = red.

### Try the mentor flow
- Log in as **Mentor** → open ☰ → **Invitations & approvals** to share a code and approve people.
- Log in as **Member** with any invite code → see the approval-lock screen → tap
  *Simulate mentor approval (demo)* to unlock (this becomes automatic in Phase 2).

---

## 1) Add your centerpiece image (do this first)

1. Save your image into `app/assets/` as `hero.png` (e.g. the King of Kings artwork).
2. Open `app/src/assets/heroImage.ts` and change the export to:
   ```ts
   export const HERO_IMAGE = require('../../assets/hero.png');
   ```
That image then appears on Login, the Trade hero, and the approval screen.

> Tip: for the app icon, also replace `app/assets/icon.png` with a square version of the image.

## 2) Build the installable APK

This uses Expo's **free** cloud build (no Android Studio needed). It runs under *your* Expo
account, which is why you run it yourself:

```bash
cd app
npm install
npm install -g eas-cli
eas login                 # create a free Expo account if you don't have one
eas build -p android --profile preview
```

When it finishes (~10–15 min), EAS prints a **link to download the `.apk`**. Open that link on
your Android phone and install it. Share the same link with anyone you invite.

## Preview instantly (no build) while developing

```bash
cd app
npm install
npx expo start
```
Install **Expo Go** from the Play Store and scan the QR code to see the app live on your phone.

---

## Project structure

```
app/
  App.tsx                       # providers + auth gate + approval gate + navigation
  eas.json                      # APK / app-bundle build profiles
  src/
    theme/                      # colors + dark/light + accent (persisted)
    context/                    # Auth (login + role + approval), Bot, Mentor
    components/                 # Card, header, settings sheet, invitations modal, screen
    screens/                    # Login, Trade, Markets, Account, Team, Profile, ApprovalPending
    navigation/Tabs.tsx         # bottom tab bar
    data/mock.ts                # sample data (replaced by live data in Phase 2)
    assets/heroImage.ts         # where you plug in your image
```

---

## Roadmap — going live (Phase 2)

The app runs on sample data and the approval flow is front-end only. To make it real:

1. **Backend** (secure login, per-user accounts). Stores each user's desired bot state and
   their **approval status** server-side, so a mentor approving on their phone unlocks the
   member on *their* phone. Each account is isolated and authenticated.
2. **VPS** running MetaTrader 5 + `EA_Sinai.mq5` 24/7.
3. **EA bridge** — the EA reads its control state (on/off, symbol, risk) and writes
   status/trades/balance back, so the app reflects and controls the live bot.
4. **Live data** — replace `src/data/mock.ts` with backend calls for real balance, equity,
   open trades, and growth.
5. **Scanner** — run the ADX + EMA-cross + RSI-cross logic across the watchlist on the VPS.

### Security note
A user's MT5 password is **never** stored on the device. In production it is sent once over an
encrypted connection to the backend, which links the account on the VPS.

> **No tool can guarantee profits.** The scanner surfaces setups that match the strategy; it
> does not promise returns. Trading involves risk.
