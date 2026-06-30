//+------------------------------------------------------------------+
//|                                                    EA_Sinai.mq5  |
//|              Institutional SMC EA - Simultaneous Crossover       |
//|        Symbol-Agnostic | Timeframe-Agnostic | Broker-Independent |
//+------------------------------------------------------------------+
#property copyright "EA_Sinai"
#property version   "1.60"
#property strict

#include <Trade\Trade.mqh>

//--- Trade object
CTrade trade;

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_RISK_MODE
{
   RISK_LOW      = 0,   // 7% of balance
   RISK_MEDIUM   = 1,   // 7% + 50% of calculated lot
   RISK_HIGH     = 2,   // 7% + 100% of calculated lot
   RISK_EDEN     = 3,   // 100% of balance
   RISK_HIGHSAFE = 4    // 7.5% + (100% or 50%) of last batch's profit
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== Indicator Settings ==="
input int      InpEmaPeriod      = 200;          // EMA Period
input int      InpRsiFast        = 8;            // RSI Fast Period
input int      InpRsiSignal      = 14;           // RSI Signal SMA Period
input ENUM_APPLIED_PRICE InpRsiPrice = PRICE_CLOSE; // RSI Applied Price

input group "=== ADX Filter Settings ==="
input int      InpAdxPeriod      = 14;           // ADX Period
input double   InpAdxThreshold   = 25.0;         // ADX Minimum (trend strength filter)

input group "=== Structure Settings ==="
input int      InpFvgLookback    = 3;            // FVG Lookback (candles)
input int      InpSwingLookback  = 20;           // Swing High/Low Lookback (bars)
input int      InpTargetScan     = 50;           // Target Scan Range (bars)

input group "=== Execution Settings ==="
input int      InpBufferPoints   = 20;           // SL/TP Buffer (points)
input ulong    InpMagicNumber    = 20240601;     // Magic Number
input int      InpSlippage       = 30;           // Slippage (points)
input ENUM_RISK_MODE InpDefaultRisk = RISK_LOW;  // Default Risk Mode

input group "=== Daily 4H Bias Filter ==="
input bool     InpUseBiasFilter   = true;        // Enable daily 4H bias filter
input int      InpBiasNewDayHour  = -1;          // New-day hour (server time). -1 = auto-detect day start
input bool     InpBiasNoTradeDoji = true;        // No trades when the 4H bias candle is a doji (open==close)
input bool     InpWaitForNewDay   = true;        // Wait for the new-day 4H bias candle to open before taking ANY trade

input group "=== Strategy Timeframes (fixed - independent of the chart) ==="
input ENUM_TIMEFRAMES InpBiasTF   = PERIOD_H4;   // Daily bias timeframe
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_M5;   // Entry / signal timeframe (EMA+RSI+ADX)
input ENUM_TIMEFRAMES InpStopTF   = PERIOD_M5;   // Stop-loss structure timeframe
input ENUM_TIMEFRAMES InpTargetTF = PERIOD_M15;  // Take-profit zones timeframe

input group "=== Trade Management (structure trailing) ==="
input bool     InpUseTrailing  = true;           // Trail SL through the TP ladder (BE at TP1, then TP1, TP2...)

//+------------------------------------------------------------------+
//| Global Variables                                                 |
//+------------------------------------------------------------------+
int            g_emaHandle       = INVALID_HANDLE;
int            g_rsiHandle       = INVALID_HANDLE;
int            g_adxHandle       = INVALID_HANDLE;

double         g_emaBuf[];
double         g_rsiBuf[];
double         g_adxBuf[];

datetime       g_lastBarTime     = 0;

ENUM_RISK_MODE currentRiskMode    = RISK_LOW;

double         g_point           = 0.0;
int            g_digits          = 0;
double         g_tickSize        = 0.0;
double         g_tickValue       = 0.0;
double         g_minLot          = 0.0;
double         g_maxLot          = 0.0;
double         g_lotStep         = 0.0;
long           g_stopLevel       = 0;

double         g_lastAdx         = 0.0;   // last evaluated ADX value (for dashboard)

int            g_biasDir         = 0;     // daily 4H bias: +1 buys-only, -1 sells-only, 0 none/doji

datetime       g_initDayStart    = 0;     // open time of the day's first 4H candle when EA attached
bool           g_tradingEnabled  = false; // becomes true once a NEW day's 4H candle opens after attach

//--- GUI Object Names
#define BTN_LOW     "SINAI_BTN_LOW"
#define BTN_MEDIUM  "SINAI_BTN_MEDIUM"
#define BTN_HIGH    "SINAI_BTN_HIGH"
#define BTN_EDEN    "SINAI_BTN_EDEN"
#define BTN_SAFE    "SINAI_BTN_SAFE"
#define LBL_TITLE   "SINAI_LBL_TITLE"
#define LBL_STATUS  "SINAI_LBL_STATUS"
#define LBL_ADX     "SINAI_LBL_ADX"
#define LBL_BIAS    "SINAI_LBL_BIAS"
#define PANEL_BG    "SINAI_PANEL_BG"

//--- Daily bias scan depth (how many H4 candles back to search)
#define MAX_H4_SCAN 200

//--- GUI Layout Constants
#define GUI_X        15
#define GUI_Y        25
#define BTN_W        130
#define BTN_H        38
#define BTN_GAP      14

//--- Colors
#define CLR_INACTIVE   C'45,45,55'
#define CLR_ACTIVE     C'0,160,90'
#define CLR_TEXT       clrWhite
#define CLR_PANEL      C'25,25,30'

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   //--- Cache symbol properties (broker-independent)
   g_point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_digits    = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   g_tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   g_tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   g_minLot    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   g_maxLot    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   g_lotStep   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   g_stopLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);

   if(g_tickSize <= 0.0) g_tickSize = g_point;

   //--- Create indicator handles
   g_emaHandle = iMA(_Symbol, InpSignalTF, InpEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_rsiHandle = iRSI(_Symbol, InpSignalTF, InpRsiFast, InpRsiPrice);
   g_adxHandle = iADX(_Symbol, InpSignalTF, InpAdxPeriod);

   if(g_emaHandle == INVALID_HANDLE || g_rsiHandle == INVALID_HANDLE || g_adxHandle == INVALID_HANDLE)
   {
      Print("ERROR: Failed to create indicator handles. EMA=", g_emaHandle,
            " RSI=", g_rsiHandle, " ADX=", g_adxHandle);
      return(INIT_FAILED);
   }

   //--- Configure CTrade
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippage);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetAsyncMode(false);

   //--- Arrays as series
   ArraySetAsSeries(g_emaBuf, true);
   ArraySetAsSeries(g_rsiBuf, true);
   ArraySetAsSeries(g_adxBuf, true);

   //--- Risk mode default
   currentRiskMode = InpDefaultRisk;

   //--- Build GUI
   CreateDashboard();
   UpdateButtonColors();
   UpdateStatusLabel();

   g_lastBarTime = (datetime)iTime(_Symbol, InpSignalTF, 0);

   //--- Wait-for-new-day: remember the current day's first 4H candle open at attach.
   //    Trading stays OFF until the NEXT new-day 4H candle opens (the "2 o'clock" candle).
   g_initDayStart   = CurrentDayFirstCandleOpen();
   g_tradingEnabled = false;

   Print("=== EA_Sinai Initialized === Symbol=", _Symbol, " SignalTF=", EnumToString(InpSignalTF),
         " BiasTF=", EnumToString(InpBiasTF), " StopTF=", EnumToString(InpStopTF), " TargetTF=", EnumToString(InpTargetTF),
         " Point=", g_point, " StopLevel=", g_stopLevel, " MinLot=", g_minLot,
         " ADXPeriod=", InpAdxPeriod, " ADXThreshold=", DoubleToString(InpAdxThreshold,1),
         " BiasFilter=", (InpUseBiasFilter ? "ON" : "OFF"));

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   //--- Release indicator handles
   if(g_emaHandle != INVALID_HANDLE) IndicatorRelease(g_emaHandle);
   if(g_rsiHandle != INVALID_HANDLE) IndicatorRelease(g_rsiHandle);
   if(g_adxHandle != INVALID_HANDLE) IndicatorRelease(g_adxHandle);

   //--- Remove GUI objects
   DeleteDashboard();
   ChartRedraw();

   Print("=== EA_Sinai Deinitialized === Reason=", reason);
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   //--- Manage already-open trades on EVERY tick (structure trailing / break-even ladder)
   ManageOpenTrades();

   //--- Process only once per new bar (on candle close)
   datetime currentBarTime = (datetime)iTime(_Symbol, InpSignalTF, 0);
   if(currentBarTime == g_lastBarTime)
      return;

   g_lastBarTime = currentBarTime;

   //--- Run entry logic on completed bar
   ProcessSignal();
}

//+------------------------------------------------------------------+
//| Main signal processing                                           |
//+------------------------------------------------------------------+
void ProcessSignal()
{
   //=================================================================
   //  WAIT FOR THE NEW-DAY 4H CANDLE before taking ANY position.
   //  No matter when the EA is attached, it holds fire until the
   //  next new trading day's first 4H candle (the "2 o'clock" candle)
   //  opens. Works on any broker/timezone (uses broker server time)
   //  and on any chart timeframe.
   //=================================================================
   if(InpWaitForNewDay && !g_tradingEnabled)
   {
      datetime ds = CurrentDayFirstCandleOpen();
      if(ds > 0 && ds > g_initDayStart)
      {
         g_tradingEnabled = true;
         Print("New-day 4H candle has opened -> trading ENABLED.");
      }
      else
      {
         Print("Waiting for new-day 4H candle before taking positions...");
         return;
      }
   }

   //--- We evaluate the just-closed candle (shift 1) and the prior (shift 2)
   //    to detect a crossover that occurred on the SAME closed candle.
   if(CopyBuffer(g_emaHandle, 0, 0, 4, g_emaBuf) < 4) { Print("WARN: EMA buffer copy failed."); return; }
   if(CopyBuffer(g_rsiHandle, 0, 0, 60, g_rsiBuf) < (InpRsiSignal + 4)) { Print("WARN: RSI buffer copy failed."); return; }
   if(CopyBuffer(g_adxHandle, 0, 0, 4, g_adxBuf) < 2) { Print("WARN: ADX buffer copy failed."); return; }

   //--- Price data
   double closeNow  = iClose(_Symbol, InpSignalTF, 1);   // just-closed candle
   double closePrev = iClose(_Symbol, InpSignalTF, 2);   // candle before that

   double emaNow  = g_emaBuf[1];
   double emaPrev = g_emaBuf[2];

   //--- RSI fast values
   double rsiNow  = g_rsiBuf[1];
   double rsiPrev = g_rsiBuf[2];

   //--- ADX main line on the just-closed candle (trend-strength filter)
   double adxNow  = g_adxBuf[1];
   g_lastAdx      = adxNow;
   bool   adxOk   = (adxNow > InpAdxThreshold);

   //--- Keep dashboard ADX readout fresh
   UpdateAdxLabel();

   //--- RSI signal SMA (14-period SMA of RSI) at shift 1 and shift 2
   double sigNow  = CalcRsiSignal(1);
   double sigPrev = CalcRsiSignal(2);

   if(sigNow == EMPTY_VALUE || sigPrev == EMPTY_VALUE)
   {
      Print("WARN: RSI signal calculation incomplete.");
      return;
   }

   //--- Price/EMA crossover on the SAME candle
   bool priceCrossUp   = (closePrev <= emaPrev) && (closeNow > emaNow);
   bool priceCrossDown = (closePrev >= emaPrev) && (closeNow < emaNow);

   //--- RSI/Signal crossover on the SAME candle
   bool rsiCrossUp   = (rsiPrev <= sigPrev) && (rsiNow > sigNow);
   bool rsiCrossDown = (rsiPrev >= sigPrev) && (rsiNow < sigNow);

   Print("--- Signal Eval [Bar=", TimeToString(g_lastBarTime), "] ---",
         " Close=", DoubleToString(closeNow, g_digits),
         " EMA=", DoubleToString(emaNow, g_digits),
         " RSI=", DoubleToString(rsiNow, 2),
         " Sig=", DoubleToString(sigNow, 2),
         " ADX=", DoubleToString(adxNow, 2), " (>", DoubleToString(InpAdxThreshold,1), "? ", adxOk, ")",
         " | PxUp=", priceCrossUp, " PxDn=", priceCrossDown,
         " RsiUp=", rsiCrossUp, " RsiDn=", rsiCrossDown);

   //--- STRICT: both crossovers must occur on the SAME candle AND ADX above threshold
   bool buySignal  = adxOk && priceCrossUp   && rsiCrossUp   && (closeNow > emaNow) && (rsiNow > sigNow);
   bool sellSignal = adxOk && priceCrossDown && rsiCrossDown && (closeNow < emaNow) && (rsiNow < sigNow);

   //=================================================================
   //  DAILY 4H BIAS FILTER (added) -- does NOT change the strategy.
   //  It only gates the direction the strategy is allowed to trade:
   //    - bias candle GREEN (close>open) -> buys only for the day
   //    - bias candle RED   (close<open) -> sells only for the day
   //    - bias candle DOJI  (close==open)-> no trades (configurable)
   //  The "bias candle" is the last completed 4H candle of the
   //  previous day (the 4H candle immediately before the first 4H
   //  candle of the new day). Detected from broker SERVER time so it
   //  adapts to any broker/timezone and any chart timeframe.
   //=================================================================
   g_biasDir = GetDailyBias();
   UpdateBiasLabel();

   if(InpUseBiasFilter)
   {
      if(g_biasDir > 0)        // bullish bias day -> allow buys only
      {
         if(sellSignal)
            Print("SELL blocked by daily 4H bias (bias = BUYS only for today).");
         sellSignal = false;
      }
      else if(g_biasDir < 0)   // bearish bias day -> allow sells only
      {
         if(buySignal)
            Print("BUY blocked by daily 4H bias (bias = SELLS only for today).");
         buySignal = false;
      }
      else                     // doji / undetermined bias
      {
         if(InpBiasNoTradeDoji)
         {
            if(buySignal || sellSignal)
               Print("Signal blocked: daily 4H bias is NEUTRAL (doji) -> no trades today.");
            buySignal  = false;
            sellSignal = false;
         }
      }
   }
   //=================================================================

   if(buySignal)
   {
      Print(">>> BUY SIGNAL CONFIRMED (simultaneous crossover + ADX>", DoubleToString(InpAdxThreshold,1), ") <<<");
      ExecuteTrades(ORDER_TYPE_BUY);
   }
   else if(sellSignal)
   {
      Print(">>> SELL SIGNAL CONFIRMED (simultaneous crossover + ADX>", DoubleToString(InpAdxThreshold,1), ") <<<");
      ExecuteTrades(ORDER_TYPE_SELL);
   }
   else
   {
      //--- Distinguish an ADX block from no-crossover for clearer logs
      if(!adxOk && ((priceCrossUp && rsiCrossUp) || (priceCrossDown && rsiCrossDown)))
         Print("Signal BLOCKED by ADX filter: ADX=", DoubleToString(adxNow,2),
               " <= ", DoubleToString(InpAdxThreshold,1));
      else
         Print("No valid simultaneous crossover signal this bar.");
   }
}

//+==================================================================+
//|                 DAILY 4H BIAS HELPERS (added)                    |
//+==================================================================+

//+------------------------------------------------------------------+
//| Determine today's directional bias from the 4H bias candle.      |
//| Returns: +1 = buys only, -1 = sells only, 0 = none/doji          |
//+------------------------------------------------------------------+
int GetDailyBias()
{
   int shift = FindBiasCandleShift();
   if(shift < 0)
      return(0);

   double o = iOpen(_Symbol,  InpBiasTF, shift);
   double c = iClose(_Symbol, InpBiasTF, shift);

   if(o <= 0.0 || c <= 0.0)
      return(0);

   if(c > o) return(+1);   // GREEN bias candle -> buys only
   if(c < o) return(-1);   // RED   bias candle -> sells only
   return(0);              // DOJI (open == close)
}

//+------------------------------------------------------------------+
//| Find the shift (on the H4 series) of the bias candle.            |
//| Bias candle = last completed 4H candle of the PREVIOUS day,      |
//| i.e. the 4H candle right before the first 4H candle of today.    |
//|                                                                  |
//| Auto mode (InpBiasNewDayHour < 0): detect the day change from    |
//| the broker's server time -> fully timezone/broker adaptive.      |
//| Fixed mode (InpBiasNewDayHour >= 0): bias candle is the most     |
//| recent completed H4 candle that CLOSES at that server hour.      |
//+------------------------------------------------------------------+
int FindBiasCandleShift()
{
   //--- Fixed new-day hour override (optional)
   if(InpBiasNewDayHour >= 0)
   {
      for(int i = 1; i <= MAX_H4_SCAN; i++)
      {
         datetime openT = iTime(_Symbol, InpBiasTF, i);
         if(openT <= 0) break;

         datetime closeT = openT + PeriodSeconds(InpBiasTF);
         MqlDateTime dt;
         TimeToStruct(closeT, dt);

         if(dt.hour == InpBiasNewDayHour)
            return(i);   // this candle closes exactly at the configured new-day hour
      }
      return(-1);
   }

   //--- Auto day-boundary detection (default).
   //    Walk back from the most recent H4 bar; the first place the
   //    calendar day changes marks the first H4 bar of the current
   //    day. The bar immediately older than it is the bias candle.
   for(int i = 0; i < MAX_H4_SCAN; i++)
   {
      datetime tCur   = iTime(_Symbol, InpBiasTF, i);
      datetime tOlder = iTime(_Symbol, InpBiasTF, i + 1);
      if(tCur <= 0 || tOlder <= 0) break;

      MqlDateTime dCur, dOlder;
      TimeToStruct(tCur,   dCur);
      TimeToStruct(tOlder, dOlder);

      if(dCur.day != dOlder.day)
         return(i + 1);   // bar (i+1) = last H4 of the previous day = bias candle
   }
   return(-1);
}

//+------------------------------------------------------------------+
//| Open time of the CURRENT day's first bias-TF (4H) candle         |
//| i.e. the candle right AFTER the bias candle (the "2 o'clock"      |
//| new-day candle). Returns 0 if it can't be determined.            |
//+------------------------------------------------------------------+
datetime CurrentDayFirstCandleOpen()
{
   int s = FindBiasCandleShift();   // shift of the bias candle (last candle of prev day)
   if(s < 1) return(0);
   return(iTime(_Symbol, InpBiasTF, s - 1)); // shift s-1 = first candle of current day
}

//+------------------------------------------------------------------+
//| Calculate RSI Signal SMA at given shift                          |
//| (Simple Moving Average of RSI fast over InpRsiSignal periods)    |
//+------------------------------------------------------------------+
double CalcRsiSignal(const int shift)
{
   int needed = shift + InpRsiSignal;
   if(ArraySize(g_rsiBuf) < needed)
      return(EMPTY_VALUE);

   double sum = 0.0;
   for(int i = shift; i < shift + InpRsiSignal; i++)
      sum += g_rsiBuf[i];

   return(sum / (double)InpRsiSignal);
}

//+------------------------------------------------------------------+
//| Minimum allowed distance (in price) for SL/TP from entry.        |
//| Respects the broker's stops level AND current spread, plus the   |
//| user buffer. Works on any symbol/broker.                         |
//+------------------------------------------------------------------+
double MinStopDistance()
{
   double stopsLvl = (double)g_stopLevel;                 // broker min stop (points)
   double ask      = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid      = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double spreadPts = (g_point > 0.0) ? (ask - bid) / g_point : 0.0;

   //--- need at least the broker stop level, and never less than the spread
   double pts = MathMax(stopsLvl, spreadPts) + (double)InpBufferPoints;
   if(pts < (double)InpBufferPoints) pts = (double)InpBufferPoints;

   return(pts * g_point);
}

//+------------------------------------------------------------------+
//| Sanitize an SL or TP price:                                      |
//|  - forces it onto the correct side of entry                      |
//|  - ensures it is at least MinStopDistance() away                 |
//| isSL=true  -> SL (protective side), isSL=false -> TP (target).   |
//+------------------------------------------------------------------+
double SanitizeStop(double price, const double entry, const bool isBuy, const bool isSL)
{
   double minDist = MinStopDistance();

   if(isSL)
   {
      //--- BUY SL must be BELOW entry; SELL SL must be ABOVE entry
      if(isBuy)
      {
         if(price <= 0.0 || price > entry - minDist)
            price = entry - minDist;
      }
      else
      {
         if(price <= 0.0 || price < entry + minDist)
            price = entry + minDist;
      }
   }
   else
   {
      //--- BUY TP must be ABOVE entry; SELL TP must be BELOW entry
      if(isBuy)
      {
         if(price <= 0.0 || price < entry + minDist)
            price = entry + minDist;
      }
      else
      {
         if(price <= 0.0 || price > entry - minDist)
            price = entry - minDist;
      }
   }

   return(NormalizeDouble(price, g_digits));
}

//+------------------------------------------------------------------+
//| Execute the 3 independent trades                                 |
//+------------------------------------------------------------------+
void ExecuteTrades(const ENUM_ORDER_TYPE type)
{
   bool isBuy = (type == ORDER_TYPE_BUY);

   double entryPrice = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                             : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   entryPrice = NormalizeDouble(entryPrice, g_digits);

   //--- 1) Structural Stop Loss
   double slPrice = CalcStopLoss(isBuy);
   if(slPrice <= 0.0)
   {
      Print("ERROR: Could not determine valid Stop Loss. Aborting trades.");
      return;
   }

   //--- SAFETY: make sure SL is on the correct side of entry AND at least the
   //    broker's minimum stop distance away (prevents "Invalid stops" rejects
   //    and wrong-side stop losses). Works on any symbol/broker.
   slPrice = SanitizeStop(slPrice, entryPrice, isBuy, true);

   //--- 2) Identify structural targets (TP zones on the target timeframe)
   double targets[];
   int targetCount = IdentifyTargets(isBuy, entryPrice, targets);

   Print("Target identification: found ", targetCount, " usable targets (nearest, TargetTF).");

   //--- 3) Calculate total risk lot, divided equally over 3 trades
   double totalLot = CalcRiskLot(entryPrice, slPrice);
   double perTradeLot = NormalizeLot(totalLot / 3.0);

   if(perTradeLot < g_minLot)
   {
      Print("WARN: Per-trade lot (", DoubleToString(perTradeLot,2),
            ") below broker min (", DoubleToString(g_minLot,2), "). Clamping to min.");
      perTradeLot = g_minLot;
   }

   Print("Risk calc: Mode=", EnumToString(currentRiskMode),
         " TotalLot=", DoubleToString(totalLot,2),
         " PerTrade=", DoubleToString(perTradeLot,2),
         " Entry=", DoubleToString(entryPrice,g_digits),
         " SL=", DoubleToString(slPrice,g_digits));

   //--- 4) Open 3 trades, assigning the nearest structural targets
   for(int t = 0; t < 3; t++)
   {
      //--- Take Profit: when trailing is ON we open with NO fixed TP (exits are
      //    handled by the structure trailing ladder). When OFF, use structural TPs.
      double tp = 0.0;
      if(!InpUseTrailing)
      {
         if(t < targetCount)
            tp = targets[t];
         else
         {
            //--- Fallback TP: project SL distance as R-multiple if not enough targets
            double slDist = MathAbs(entryPrice - slPrice);
            double rMult  = (double)(t + 2); // escalate
            tp = isBuy ? entryPrice + slDist * rMult
                       : entryPrice - slDist * rMult;
            Print("INFO: Trade ", t+1, " missing structural target -> fallback R-multiple TP.");
         }
         tp = ApplyTpBuffer(tp, isBuy);
         tp = SanitizeStop(tp, entryPrice, isBuy, false);
      }
      double slSafe = NormalizeDouble(slPrice, g_digits);

      string comment = StringFormat("Sinai_T%d_%s", t+1, EnumToString(currentRiskMode));

      bool ok = false;
      if(isBuy)
         ok = trade.Buy(perTradeLot, _Symbol, entryPrice, slSafe, tp, comment);
      else
         ok = trade.Sell(perTradeLot, _Symbol, entryPrice, slSafe, tp, comment);

      if(ok)
         Print("TRADE ", t+1, " OPENED: ", (isBuy?"BUY":"SELL"),
               " Lot=", DoubleToString(perTradeLot,2),
               " SL=", DoubleToString(slSafe,g_digits),
               " TP=", DoubleToString(tp,g_digits),
               " Ret=", trade.ResultRetcodeDescription());
      else
         Print("ERROR Trade ", t+1, " FAILED: ", trade.ResultRetcode(),
               " - ", trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Structural Stop Loss: FVG (last 3) -> else Swing (20-bar)        |
//+------------------------------------------------------------------+
double CalcStopLoss(const bool isBuy)
{
   double buffer = InpBufferPoints * g_point;

   //--- PRIMARY: Fair Value Gap within last InpFvgLookback candles
   double fvgEdge = FindFvgEdge(isBuy);
   if(fvgEdge > 0.0)
   {
      double sl = isBuy ? (fvgEdge - buffer) : (fvgEdge + buffer);
      sl = NormalizeDouble(sl, g_digits);
      Print("SL source: FVG edge=", DoubleToString(fvgEdge,g_digits),
            " -> SL=", DoubleToString(sl,g_digits));
      return(sl);
   }

   //--- SECONDARY: most recent swing high/low within InpSwingLookback
   double swing = FindSwing(isBuy);
   if(swing > 0.0)
   {
      double sl = isBuy ? (swing - buffer) : (swing + buffer);
      sl = NormalizeDouble(sl, g_digits);
      Print("SL source: Swing=", DoubleToString(swing,g_digits),
            " -> SL=", DoubleToString(sl,g_digits));
      return(sl);
   }

   Print("WARN: No FVG or swing found for SL.");
   return(0.0);
}

//+------------------------------------------------------------------+
//| Find Fair Value Gap edge within last N candles                   |
//| Bullish FVG: low[i-1] > high[i+1] (gap between them)             |
//| For BUY  -> use bottom edge (high[i+1])                          |
//| For SELL -> use top edge (low[i+1]) of bearish FVG               |
//+------------------------------------------------------------------+
double FindFvgEdge(const bool isBuy)
{
   //--- scan from the just-closed candle backwards
   for(int i = 1; i <= InpFvgLookback; i++)
   {
      double hPrev = iHigh(_Symbol, InpStopTF, i + 1); // older
      double lPrev = iLow(_Symbol,  InpStopTF, i + 1);
      double hNext = iHigh(_Symbol, InpStopTF, i - 1); // newer
      double lNext = iLow(_Symbol,  InpStopTF, i - 1);

      if(isBuy)
      {
         //--- Bullish FVG: newer low above older high
         if(lNext > hPrev)
         {
            Print("FVG (bullish) detected at shift ", i, " bottom edge=", DoubleToString(hPrev,g_digits));
            return(hPrev); // bottom edge anchor for buys
         }
      }
      else
      {
         //--- Bearish FVG: newer high below older low
         if(hNext < lPrev)
         {
            Print("FVG (bearish) detected at shift ", i, " top edge=", DoubleToString(lPrev,g_digits));
            return(lPrev); // top edge anchor for sells
         }
      }
   }
   return(0.0);
}

//+------------------------------------------------------------------+
//| Find recent swing high/low within lookback                      |
//+------------------------------------------------------------------+
double FindSwing(const bool isBuy)
{
   //--- 3-bar fractal swing detection within lookback
   for(int i = 2; i <= InpSwingLookback; i++)
   {
      double h  = iHigh(_Symbol, InpStopTF, i);
      double l  = iLow(_Symbol,  InpStopTF, i);
      double hL = iHigh(_Symbol, InpStopTF, i + 1);
      double hR = iHigh(_Symbol, InpStopTF, i - 1);
      double lL = iLow(_Symbol,  InpStopTF, i + 1);
      double lR = iLow(_Symbol,  InpStopTF, i - 1);

      if(isBuy)
      {
         //--- swing low (support below) for buy SL
         if(l < lL && l < lR)
            return(l);
      }
      else
      {
         //--- swing high (resistance above) for sell SL
         if(h > hL && h > hR)
            return(h);
      }
   }

   //--- fallback: extreme of lookback window
   if(isBuy)
   {
      int idx = iLowest(_Symbol, InpStopTF, MODE_LOW, InpSwingLookback, 1);
      if(idx >= 0) return(iLow(_Symbol, InpStopTF, idx));
   }
   else
   {
      int idx = iHighest(_Symbol, InpStopTF, MODE_HIGH, InpSwingLookback, 1);
      if(idx >= 0) return(iHigh(_Symbol, InpStopTF, idx));
   }
   return(0.0);
}

//+------------------------------------------------------------------+
//| Identify structural targets (TP zones)                           |
//| TP zones are ALWAYS read from the 15-MINUTE (M15) timeframe, no   |
//| matter which chart timeframe the EA runs on (1m, 5m, etc.).       |
//| Collects swing highs/lows + FVGs ahead, sorts nearest-first, and  |
//| takes the nearest three (no skip).                                |
//+------------------------------------------------------------------+
int IdentifyTargets(const bool isBuy, const double entry, double &outTargets[])
{
   double raw[];
   int rawCount = 0;
   ArrayResize(raw, 0);

   //--- TP zones are computed on M15, independent of the chart timeframe
   ENUM_TIMEFRAMES tpTf = InpTargetTF;

   //--- Collect swing-based structural targets across the scan range (M15)
   for(int i = 2; i <= InpTargetScan; i++)
   {
      double h  = iHigh(_Symbol, tpTf, i);
      double l  = iLow(_Symbol,  tpTf, i);
      double hL = iHigh(_Symbol, tpTf, i + 1);
      double hR = iHigh(_Symbol, tpTf, i - 1);
      double lL = iLow(_Symbol,  tpTf, i + 1);
      double lR = iLow(_Symbol,  tpTf, i - 1);

      if(isBuy)
      {
         //--- swing highs ABOVE entry = upside targets
         if(h > hL && h > hR && h > entry)
            AppendUnique(raw, rawCount, h);
      }
      else
      {
         //--- swing lows BELOW entry = downside targets
         if(l < lL && l < lR && l < entry)
            AppendUnique(raw, rawCount, l);
      }
   }

   //--- Collect FVG-based targets across scan range (M15)
   for(int i = 1; i <= InpTargetScan; i++)
   {
      double hPrev = iHigh(_Symbol, tpTf, i + 1);
      double lPrev = iLow(_Symbol,  tpTf, i + 1);
      double lNext = iLow(_Symbol,  tpTf, i - 1);
      double hNext = iHigh(_Symbol, tpTf, i - 1);

      if(isBuy)
      {
         //--- bullish FVG top edge as target if above entry
         if(lNext > hPrev && lNext > entry)
            AppendUnique(raw, rawCount, lNext);
      }
      else
      {
         //--- bearish FVG bottom edge as target if below entry
         if(hNext < lPrev && hNext < entry)
            AppendUnique(raw, rawCount, hNext);
      }
   }

   if(rawCount == 0)
   {
      ArrayResize(outTargets, 0);
      return(0);
   }

   //--- Sort: ascending for buys (nearest above first), descending for sells
   SortTargets(raw, rawCount, isBuy);

   //--- Take the NEAREST three structural levels (no skip)
   ArrayResize(outTargets, 0);
   int taken = 0;
   for(int i = 0; i < rawCount && taken < 3; i++)
   {
      ArrayResize(outTargets, taken + 1);
      outTargets[taken] = raw[i];
      Print("Target ", taken+1, " (nearest) = ", DoubleToString(raw[i], g_digits));
      taken++;
   }

   return(taken);
}

//+------------------------------------------------------------------+
//| Append value if not already present (avoid duplicates)           |
//+------------------------------------------------------------------+
void AppendUnique(double &arr[], int &count, const double val)
{
   for(int i = 0; i < count; i++)
      if(MathAbs(arr[i] - val) < g_point)
         return;
   ArrayResize(arr, count + 1);
   arr[count] = val;
   count++;
}

//+------------------------------------------------------------------+
//| Sort targets by distance from current direction                 |
//| Buy: ascending (nearest above first). Sell: descending.          |
//+------------------------------------------------------------------+
void SortTargets(double &arr[], const int count, const bool isBuy)
{
   for(int i = 0; i < count - 1; i++)
      for(int j = i + 1; j < count; j++)
      {
         bool swap = isBuy ? (arr[j] < arr[i]) : (arr[j] > arr[i]);
         if(swap)
         {
            double tmp = arr[i];
            arr[i] = arr[j];
            arr[j] = tmp;
         }
      }
}

//+------------------------------------------------------------------+
//| Apply buffer to a TP level                                       |
//+------------------------------------------------------------------+
double ApplyTpBuffer(const double tp, const bool isBuy)
{
   double buffer = InpBufferPoints * g_point;
   //--- pull TP slightly inward so it fills reliably
   return(isBuy ? (tp - buffer) : (tp + buffer));
}

//+------------------------------------------------------------------+
//| Combined realized profit of this EA's LAST BATCH (3 trades).      |
//| Sums profit + swap + commission of the most recent 3 closed       |
//| positions for this symbol + magic. Returns 0 if none / on error.  |
//| (Used by the HIGH SAFE risk mode.)                                |
//+------------------------------------------------------------------+
double GetLastBatchProfit()
{
   //--- look back over a generous window of history
   datetime from = TimeCurrent() - (datetime)(60 * 60 * 24 * 60); // ~60 days
   if(!HistorySelect(from, TimeCurrent() + 1))
      return(0.0);

   int totalDeals = HistoryDealsTotal();
   int counted    = 0;
   double sum     = 0.0;

   //--- walk deals newest -> oldest, take the last 3 closing (OUT) deals
   for(int i = totalDeals - 1; i >= 0 && counted < 3; i--)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;

      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;
      if(HistoryDealGetInteger(ticket, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;

      sum += HistoryDealGetDouble(ticket, DEAL_PROFIT)
           + HistoryDealGetDouble(ticket, DEAL_SWAP)
           + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      counted++;
   }

   return(sum);
}

//+------------------------------------------------------------------+
//| Calculate total risk lot based on risk mode                      |
//+------------------------------------------------------------------+
double CalcRiskLot(const double entry, const double sl)
{
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double slDistPoints = MathAbs(entry - sl) / g_point;

   if(slDistPoints <= 0.0)
   {
      Print("ERROR: Invalid SL distance for risk calc.");
      return(g_minLot);
   }

   //--- Value of 1 point per 1 lot
   double pointValue = (g_tickValue / g_tickSize) * g_point;
   if(pointValue <= 0.0)
   {
      Print("WARN: pointValue invalid, defaulting to min lot.");
      return(g_minLot);
   }

   //--- Base 7% risk lot
   double baseRiskMoney = balance * 0.07;
   double baseLot = baseRiskMoney / (slDistPoints * pointValue);

   double finalLot = baseLot;

   switch(currentRiskMode)
   {
      case RISK_LOW:
         finalLot = baseLot;                         // 7%
         break;
      case RISK_MEDIUM:
         finalLot = baseLot + (baseLot * 0.50);       // 7% + 50% of calc lot
         break;
      case RISK_HIGH:
         finalLot = baseLot + (baseLot * 1.00);       // 7% + 100% of calc lot
         break;
      case RISK_EDEN:
      {
         //--- 100% of balance as risk exposure
         double edenMoney = balance * 1.00;
         finalLot = edenMoney / (slDistPoints * pointValue);
         break;
      }
      case RISK_HIGHSAFE:
      {
         //--- 7.5% of balance + a portion of the LAST BATCH's profit.
         //    factor = 100% normally, but 50% if the last batch made
         //    >= 50% of the account (throttle after a big win).
         //    On a loss/no-history, just use the 7.5% base.
         double prevProfit = GetLastBatchProfit();
         double baseMoney  = balance * 0.075;
         double riskMoney  = baseMoney;

         if(prevProfit > 0.0)
         {
            double factor = (prevProfit >= balance * 0.50) ? 0.50 : 1.00;
            riskMoney = baseMoney + factor * prevProfit;
         }

         finalLot = riskMoney / (slDistPoints * pointValue);

         Print("HIGH SAFE: prevBatchProfit=", DoubleToString(prevProfit,2),
               " base(7.5%)=", DoubleToString(baseMoney,2),
               " riskMoney=", DoubleToString(riskMoney,2));
         break;
      }
   }

   Print("Risk detail: Balance=", DoubleToString(balance,2),
         " SLpts=", DoubleToString(slDistPoints,1),
         " PointVal=", DoubleToString(pointValue,5),
         " BaseLot=", DoubleToString(baseLot,2),
         " FinalLot=", DoubleToString(finalLot,2));

   return(NormalizeLot(finalLot));
}

//+------------------------------------------------------------------+
//| Normalize lot to broker constraints                              |
//+------------------------------------------------------------------+
double NormalizeLot(double lot)
{
   if(g_lotStep <= 0.0) g_lotStep = 0.01;
   lot = MathFloor(lot / g_lotStep) * g_lotStep;
   if(lot < g_minLot) lot = g_minLot;
   if(lot > g_maxLot) lot = g_maxLot;
   return(NormalizeDouble(lot, 2));
}

//+==================================================================+
//|                 TRADE MANAGEMENT (structure trailing)            |
//+==================================================================+

//+------------------------------------------------------------------+
//| Build the full structure ladder (TP1..TPn) on the target TF,     |
//| in the profit direction beyond the anchor (entry) price.         |
//| Sells: lows + bearish-FVG bottoms BELOW anchor (nearest first).  |
//| Buys : highs + bullish-FVG tops ABOVE anchor (nearest first).    |
//+------------------------------------------------------------------+
int BuildLadder(const bool isBuy, const double anchor, double &out[])
{
   double raw[];
   int n = 0;
   ArrayResize(raw, 0);

   ENUM_TIMEFRAMES tf = InpTargetTF;

   //--- swing levels
   for(int i = 2; i <= InpTargetScan; i++)
   {
      double h  = iHigh(_Symbol, tf, i);
      double l  = iLow(_Symbol,  tf, i);
      double hL = iHigh(_Symbol, tf, i + 1);
      double hR = iHigh(_Symbol, tf, i - 1);
      double lL = iLow(_Symbol,  tf, i + 1);
      double lR = iLow(_Symbol,  tf, i - 1);

      if(isBuy)
      {
         if(h > hL && h > hR && h > anchor) AppendUnique(raw, n, h);
      }
      else
      {
         if(l < lL && l < lR && l < anchor) AppendUnique(raw, n, l);
      }
   }

   //--- FVG levels
   for(int i = 1; i <= InpTargetScan; i++)
   {
      double hPrev = iHigh(_Symbol, tf, i + 1);
      double lPrev = iLow(_Symbol,  tf, i + 1);
      double lNext = iLow(_Symbol,  tf, i - 1);
      double hNext = iHigh(_Symbol, tf, i - 1);

      if(isBuy)
      {
         if(lNext > hPrev && lNext > anchor) AppendUnique(raw, n, lNext);
      }
      else
      {
         if(hNext < lPrev && hNext < anchor) AppendUnique(raw, n, hNext);
      }
   }

   if(n == 0) { ArrayResize(out, 0); return(0); }

   SortTargets(raw, n, isBuy);   // nearest-first

   ArrayResize(out, n);
   for(int i = 0; i < n; i++) out[i] = raw[i];
   return(n);
}

//+------------------------------------------------------------------+
//| Loop over this EA's open positions and trail each one.           |
//+------------------------------------------------------------------+
void ManageOpenTrades()
{
   if(!InpUseTrailing) return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      TrailPosition(ticket);
   }
}

//+------------------------------------------------------------------+
//| Trail a single position through the TP ladder:                   |
//|   price reaches TP1 -> SL to break-even (entry)                  |
//|   price reaches TP2 -> SL to TP1                                 |
//|   price reaches TP3 -> SL to TP2 ... rides the trend.            |
//| Only ever tightens the stop; never widens it.                    |
//+------------------------------------------------------------------+
void TrailPosition(const ulong ticket)
{
   if(!PositionSelectByTicket(ticket)) return;

   bool   isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSL = PositionGetDouble(POSITION_SL);
   double curTP = PositionGetDouble(POSITION_TP);

   double ladder[];
   int n = BuildLadder(isBuy, entry, ladder);
   if(n <= 0) return;

   //--- Profit-side price (conservative)
   double price = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_BID)
                        : SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   //--- How many consecutive ladder rungs (from nearest) has price passed?
   int stage = 0;
   for(int k = 0; k < n; k++)
   {
      bool reached = isBuy ? (price >= ladder[k]) : (price <= ladder[k]);
      if(reached) stage = k + 1;
      else        break;
   }
   if(stage <= 0) return;   // not even TP1 reached yet

   //--- Desired stop: TP1 reached -> break-even; TPk reached -> TP(k-1)
   double desiredSL = (stage == 1) ? entry : ladder[stage - 2];
   desiredSL = NormalizeDouble(desiredSL, g_digits);

   //--- Must be protective (tightening only) and respect broker min distance
   double minDist = MinStopDistance();
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double eps = g_point * 0.5;

   bool ok = false;
   if(isBuy)
      ok = (desiredSL < bid - minDist) && (curSL == 0.0 || desiredSL > curSL + eps);
   else
      ok = (desiredSL > ask + minDist) && (curSL == 0.0 || desiredSL < curSL - eps);

   if(!ok) return;

   if(trade.PositionModify(ticket, desiredSL, curTP))
      Print("TRAIL ticket=", ticket, " stage=", stage,
            " -> SL=", DoubleToString(desiredSL, g_digits));
   else
      Print("TRAIL modify FAILED ticket=", ticket,
            " ret=", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
}

//+==================================================================+
//|                        GUI / DASHBOARD                           |
//+==================================================================+

//+------------------------------------------------------------------+
//| Create dashboard                                                 |
//+------------------------------------------------------------------+
void CreateDashboard()
{
   //--- Background panel (room for title + 5 buttons + status + ADX + bias)
   int panelH = GUI_Y + (BTN_H + BTN_GAP) * 5 + 92;
   CreateRectLabel(PANEL_BG, GUI_X - 8, 8, BTN_W + 16, panelH, CLR_PANEL);

   //--- Title
   CreateTextLabel(LBL_TITLE, GUI_X, 12, "EA SINAI - RISK", clrGold, 10);

   //--- Buttons (clean vertical spacing)
   int y = GUI_Y;
   CreateButton(BTN_LOW,    GUI_X, y, BTN_W, BTN_H, "LOW");       y += BTN_H + BTN_GAP;
   CreateButton(BTN_MEDIUM, GUI_X, y, BTN_W, BTN_H, "MEDIUM");    y += BTN_H + BTN_GAP;
   CreateButton(BTN_HIGH,   GUI_X, y, BTN_W, BTN_H, "HIGH");      y += BTN_H + BTN_GAP;
   CreateButton(BTN_SAFE,   GUI_X, y, BTN_W, BTN_H, "HIGH SAFE"); y += BTN_H + BTN_GAP;
   CreateButton(BTN_EDEN,   GUI_X, y, BTN_W, BTN_H, "EDEN");      y += BTN_H + BTN_GAP;

   //--- Status label
   CreateTextLabel(LBL_STATUS, GUI_X, y + 4, "Mode: LOW", clrSilver, 9);

   //--- ADX filter readout
   CreateTextLabel(LBL_ADX, GUI_X, y + 24, "ADX: --", clrSilver, 9);

   //--- Daily 4H bias readout
   CreateTextLabel(LBL_BIAS, GUI_X, y + 44, "BIAS: --", clrSilver, 9);

   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Delete dashboard objects                                         |
//+------------------------------------------------------------------+
void DeleteDashboard()
{
   string names[] = {PANEL_BG, LBL_TITLE, LBL_STATUS, LBL_ADX, LBL_BIAS, BTN_LOW, BTN_MEDIUM, BTN_HIGH, BTN_SAFE, BTN_EDEN};
   for(int i = 0; i < ArraySize(names); i++)
      if(ObjectFind(0, names[i]) >= 0)
         ObjectDelete(0, names[i]);
}

//+------------------------------------------------------------------+
//| Create a button                                                  |
//+------------------------------------------------------------------+
void CreateButton(const string name, const int x, const int y,
                  const int w, const int h, const string text)
{
   ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 11);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(0, name, OBJPROP_COLOR, CLR_TEXT);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, CLR_INACTIVE);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, clrBlack);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
//| Create a text label                                              |
//+------------------------------------------------------------------+
void CreateTextLabel(const string name, const int x, const int y,
                     const string text, const color clr, const int fontSize)
{
   ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
//| Create a rectangle label (panel background)                      |
//+------------------------------------------------------------------+
void CreateRectLabel(const string name, const int x, const int y,
                     const int w, const int h, const color bg)
{
   ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clrDimGray);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
//| Update button colors based on active mode                        |
//+------------------------------------------------------------------+
void UpdateButtonColors()
{
   ObjectSetInteger(0, BTN_LOW,    OBJPROP_BGCOLOR, (currentRiskMode == RISK_LOW)      ? CLR_ACTIVE : CLR_INACTIVE);
   ObjectSetInteger(0, BTN_MEDIUM, OBJPROP_BGCOLOR, (currentRiskMode == RISK_MEDIUM)   ? CLR_ACTIVE : CLR_INACTIVE);
   ObjectSetInteger(0, BTN_HIGH,   OBJPROP_BGCOLOR, (currentRiskMode == RISK_HIGH)     ? CLR_ACTIVE : CLR_INACTIVE);
   ObjectSetInteger(0, BTN_SAFE,   OBJPROP_BGCOLOR, (currentRiskMode == RISK_HIGHSAFE) ? C'0,120,160' : CLR_INACTIVE);
   ObjectSetInteger(0, BTN_EDEN,   OBJPROP_BGCOLOR, (currentRiskMode == RISK_EDEN)     ? C'200,40,40' : CLR_INACTIVE);

   //--- reset button states (un-press)
   ObjectSetInteger(0, BTN_LOW,    OBJPROP_STATE, false);
   ObjectSetInteger(0, BTN_MEDIUM, OBJPROP_STATE, false);
   ObjectSetInteger(0, BTN_HIGH,   OBJPROP_STATE, false);
   ObjectSetInteger(0, BTN_SAFE,   OBJPROP_STATE, false);
   ObjectSetInteger(0, BTN_EDEN,   OBJPROP_STATE, false);

   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Update status label                                              |
//+------------------------------------------------------------------+
void UpdateStatusLabel()
{
   string mode = "";
   switch(currentRiskMode)
   {
      case RISK_LOW:      mode = "LOW (7%)";          break;
      case RISK_MEDIUM:   mode = "MEDIUM (7%+50%)";   break;
      case RISK_HIGH:     mode = "HIGH (7%+100%)";    break;
      case RISK_HIGHSAFE: mode = "HIGH SAFE (7.5%+profit)"; break;
      case RISK_EDEN:     mode = "EDEN (100%)";       break;
   }
   ObjectSetString(0, LBL_STATUS, OBJPROP_TEXT, "Mode: " + mode);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Update ADX readout label (shows value + pass/block vs threshold) |
//+------------------------------------------------------------------+
void UpdateAdxLabel()
{
   bool ok = (g_lastAdx > InpAdxThreshold);
   string txt = StringFormat("ADX: %.1f  %s", g_lastAdx, (ok ? "OK" : "WAIT"));
   ObjectSetString(0, LBL_ADX, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, LBL_ADX, OBJPROP_COLOR, (ok ? clrLime : clrTomato));
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Update daily 4H bias readout label                               |
//+------------------------------------------------------------------+
void UpdateBiasLabel()
{
   string txt;
   color  clr;

   if(g_biasDir > 0)      { txt = "BIAS: BUYS";  clr = clrLime; }
   else if(g_biasDir < 0) { txt = "BIAS: SELLS"; clr = clrTomato; }
   else                   { txt = "BIAS: NONE";  clr = clrSilver; }

   if(!InpUseBiasFilter)  txt += " (off)";

   ObjectSetString(0, LBL_BIAS, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, LBL_BIAS, OBJPROP_COLOR, clr);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Apply a risk-mode change from button or keyboard                 |
//+------------------------------------------------------------------+
void SetRiskMode(const ENUM_RISK_MODE mode, const string source)
{
   currentRiskMode = mode;
   string name = "";
   switch(mode)
   {
      case RISK_LOW:      name = "LOW (7%)";                       break;
      case RISK_MEDIUM:   name = "MEDIUM (7% + 50% lot)";          break;
      case RISK_HIGH:     name = "HIGH (7% + 100% lot)";           break;
      case RISK_HIGHSAFE: name = "HIGH SAFE (7.5% + batch profit)"; break;
      case RISK_EDEN:     name = "EDEN (100% of balance)";         break;
   }
   Print("Risk mode changed via ", source, " -> ", name);
   UpdateButtonColors();
   UpdateStatusLabel();
}

//+------------------------------------------------------------------+
//| Chart event handler - button clicks & keyboard hotkeys           |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   //--- Keyboard hotkeys: 1=LOW, 2=MEDIUM, 3=HIGH, 4=EDEN, 5=HIGH SAFE
   if(id == CHARTEVENT_KEYDOWN)
   {
      switch((int)lparam)
      {
         case 49: case 97:  SetRiskMode(RISK_LOW,      "key 1"); break; // '1' / numpad 1
         case 50: case 98:  SetRiskMode(RISK_MEDIUM,   "key 2"); break; // '2' / numpad 2
         case 51: case 99:  SetRiskMode(RISK_HIGH,     "key 3"); break; // '3' / numpad 3
         case 52: case 100: SetRiskMode(RISK_EDEN,     "key 4"); break; // '4' / numpad 4
         case 53: case 101: SetRiskMode(RISK_HIGHSAFE, "key 5"); break; // '5' / numpad 5
         default: break;
      }
      return;
   }

   //--- Button clicks
   if(id != CHARTEVENT_OBJECT_CLICK)
      return;

   if(sparam == BTN_LOW)
      SetRiskMode(RISK_LOW, "button");
   else if(sparam == BTN_MEDIUM)
      SetRiskMode(RISK_MEDIUM, "button");
   else if(sparam == BTN_HIGH)
      SetRiskMode(RISK_HIGH, "button");
   else if(sparam == BTN_SAFE)
      SetRiskMode(RISK_HIGHSAFE, "button");
   else if(sparam == BTN_EDEN)
      SetRiskMode(RISK_EDEN, "button");
}
//+------------------------------------------------------------------+
