"""Marcus interim signal bot.

A free, phone-friendly stand-in for the EA_Sinai MT5 Expert Advisor.
It replicates the EA's entry logic (EMA200 + RSI8/SMA14 simultaneous
crossover + ADX14 filter + daily 4H bias) and sends BUY/SELL alerts to
Telegram, so you can trade manually on the MT5 mobile app while the real
EA waits for a VPS.
"""

__version__ = "1.0.0"
