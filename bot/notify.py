"""Telegram delivery for BUY/SELL alerts.

Reads credentials from the environment:
    TELEGRAM_BOT_TOKEN  - token from @BotFather
    TELEGRAM_CHAT_ID    - your chat id (DM the bot, then read getUpdates)

If credentials are missing, messages are printed to stdout instead so the
bot can be tested locally without Telegram.
"""

from __future__ import annotations

import os

import requests

_API = "https://api.telegram.org/bot{token}/sendMessage"


def send_telegram(text: str) -> bool:
    token = os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
    chat_id = os.environ.get("TELEGRAM_CHAT_ID", "").strip()

    if not token or not chat_id:
        print("[notify] Telegram not configured — message would be:\n" + text)
        return False

    try:
        resp = requests.post(
            _API.format(token=token),
            data={"chat_id": chat_id, "text": text, "parse_mode": "HTML"},
            timeout=30,
        )
    except Exception as exc:  # network error
        print(f"[notify] Telegram request failed: {exc}")
        return False

    if resp.status_code != 200:
        print(f"[notify] Telegram error {resp.status_code}: {resp.text}")
        return False

    return True
