//+------------------------------------------------------------------+
//|                                                    EA_Sinai.mq5  |
//|              Institutional SMC EA - Simultaneous Crossover       |
//|        Symbol-Agnostic | Timeframe-Agnostic | Broker-Independent |
//+------------------------------------------------------------------+
//  v1.30 changes:
//   - Stop-level enforcement: SL/TP are clamped to the broker minimum
//     stop distance so orders are not rejected on Gold/Silver/indices.
//   - After-TP management (3-trade group):
//        * when TP1 is reached  -> remaining trades' SL -> break-even
//        * when TP2 is reached  -> remaining trades' SL -> TP1 (lock-in)
//     Trade 3 then runs to TP3. Managed on every tick.
//   - Big-wick rejection filter: if the signal candle's wick (in the
//     trade direction) already reached the 2nd take-profit level, the
//     trade is skipped (avoid chasing an exhaustion candle).
//   - No per-day trade limit (unlimited signals).
//   NOTE: the 3-trade group design + after-TP management require a
//         HEDGING account so the three trades remain independent.
//+------------------------------------------------------------------+
#property copyright "EA_Sinai"
#property version   "1.30"
#property strict

#include <Trade\Trade.mqh>

//--- Trade object
CTrade trade;

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_RISK_MODE
{
   RISK_LOW    = 0,   // 7% of balance
   RISK_MEDIUM = 1,   // 7% + 50% of calculated lot
   RISK_HIGH   = 2,   // 7% + 100% of calculated lot
   RISK_EDEN   = 3    // 100% of balance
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

input group "=== Trade Management (after TP) ==="
input bool     InpUseTpManagement = true;        // After TP1 -> SL to break-even; after TP2 -> SL to TP1

input group "=== Big-Wick Rejection Filter ==="
input bool     InpUseWickFilter    = true;       // Reject trade if signal candle wick already reached a target
input int      InpWickRejectTarget = 2;          // Reject if the wick reached this target number (2 = TP2)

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

//+------------------------------------------------------------------+
//| Trade-group tracking (for after-TP management)                   |
//+------------------------------------------------------------------+
struct TradeGroup
{
   bool     active;
   bool     isBuy;
   double   entry;
   double   tp1;
   double   tp2;
   double   tp3;
   double   structSL;
   ulong    tickets[3];
   int      stage;        // 0 = initial, 1 = SL at BE (TP1 hit), 2 = SL at TP1 (TP2 hit)
   datetime opened;
};
TradeGroup     g_groups[];

//--- GUI Object Names
#define BTN_LOW     "SINAI_BTN_LOW"
#define BTN_MEDIUM  "SINAI_BTN_MEDIUM"
#define BTN_HIGH    "SINAI_BTN_HIGH"
#define BTN_EDEN    "SINAI_BTN_EDEN"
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
   g_emaHandle = iMA(_Symbol, _Period, InpEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_rsiHandle = iRSI(_Symbol, _Period, InpRsiFast, InpRsiPrice);
   g_adxHandle = iADX(_Symbol, _Period, InpAdxPeriod);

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

   g_lastBarTime = (datetime)iTime(_Symbol, _Period, 0);

   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("WARNING: Account is NOT hedging. The 3-trade group + after-TP ",
            "management assume a HEDGING account. On netting the 3 trades merge into one.");

   Print("=== EA_Sinai v1.30 Initialized === Symbol=", _Symbol, " TF=", EnumToString((ENUM_TIMEFRAMES)_Period),
         " Point=", g_point, " StopLevel=", g_stopLevel, " MinLot=", g_minLot,
         " ADXPeriod=", InpAdxPeriod, " ADXThreshold=", DoubleToString(InpAdxThreshold,1),
         " BiasFilter=", (InpUseBiasFilter ? "ON" : "OFF"),
         " TPmgmt=", (InpUseTpManagement ? "ON" : "OFF"),
         " WickFilter=", (InpUseWickFilter ? "ON" : "OFF"));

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
   //--- Manage open trade groups on EVERY tick (break-even / lock-in)
   ManageGroups();

   //--- Process entry logic only once per new bar (on candle close)
   datetime currentBarTime = (datetime)iTime(_Symbol, _Period, 0);
   if(currentBarTime == g_lastBarTime)
      return;

   g_lastBarTime = currentBarTime;

   ProcessSignal();
}

//+------------------------------------------------------------------+
//| Main signal processing                                           |
//+------------------------------------------------------------------+
void ProcessSignal()
{
   //--- We evaluate the just-closed candle (shift 1) and the prior (shift 2)
   //    to detect a crossover that occurred on the SAME closed candle.
   if(CopyBuffer(g_emaHandle, 0, 0, 4, g_emaBuf) < 4) { Print("WARN: EMA buffer copy failed."); return; }
   if(CopyBuffer(g_rsiHandle, 0, 0, 60, g_rsiBuf) < (InpRsiSignal + 4)) { Print("WARN: RSI buffer copy failed."); return; }
   if(CopyBuffer(g_adxHandle, 0, 0, 4, g_adxBuf) < 2) { Print("WARN: ADX buffer copy failed."); return; }

   //--- Price data
   double closeNow  = iClose(_Symbol, _Period, 1);   // just-closed candle
   double closePrev = iClose(_Symbol, _Period, 2);   // candle before that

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
   //  DAILY 4H BIAS FILTER -- gates the allowed direction only.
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
//|                 DAILY 4H BIAS HELPERS                            |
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

   double o = iOpen(_Symbol,  PERIOD_H4, shift);
   double c = iClose(_Symbol, PERIOD_H4, shift);

   if(o <= 0.0 || c <= 0.0)
      return(0);

   if(c > o) return(+1);   // GREEN bias candle -> buys only
   if(c < o) return(-1);   // RED   bias candle -> sells only
   return(0);              // DOJI (open == close)
}

//+------------------------------------------------------------------+
//| Find the shift (on the H4 series) of the bias candle.            |
//+------------------------------------------------------------------+
int FindBiasCandleShift()
{
   //--- Fixed new-day hour override (optional)
   if(InpBiasNewDayHour >= 0)
   {
      for(int i = 1; i <= MAX_H4_SCAN; i++)
      {
         datetime openT = iTime(_Symbol, PERIOD_H4, i);
         if(openT <= 0) break;

         datetime closeT = openT + PeriodSeconds(PERIOD_H4);
         MqlDateTime dt;
         TimeToStruct(closeT, dt);

         if(dt.hour == InpBiasNewDayHour)
            return(i);   // this candle closes exactly at the configured new-day hour
      }
      return(-1);
   }

   //--- Auto day-boundary detection (default).
   for(int i = 0; i < MAX_H4_SCAN; i++)
   {
      datetime tCur   = iTime(_Symbol, PERIOD_H4, i);
      datetime tOlder = iTime(_Symbol, PERIOD_H4, i + 1);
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
//| Calculate RSI Signal SMA at given shift                          |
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

   //--- 2) Identify structural targets (with skip-logic)
   double targets[];
   int targetCount = IdentifyTargets(isBuy, entryPrice, targets);

   Print("Target identification: found ", targetCount, " usable targets (after skip).");

   //=================================================================
   //  BIG-WICK REJECTION FILTER
   //  If the signal candle's wick (in the trade direction) already
   //  reached the configured take-profit (e.g. TP2), the move that
   //  would hit those targets has already happened in one candle.
   //  Entering now = chasing an exhaustion wick -> SKIP the trade.
   //=================================================================
   if(InpUseWickFilter && InpWickRejectTarget >= 1 && targetCount >= InpWickRejectTarget)
   {
      double wickExtreme = isBuy ? iHigh(_Symbol, _Period, 1)   // upper wick top of signal candle
                                 : iLow(_Symbol,  _Period, 1);  // lower wick bottom of signal candle
      double nthTarget = targets[InpWickRejectTarget - 1];      // e.g. index 1 = TP2

      bool wickTookTargets = isBuy ? (wickExtreme >= nthTarget)
                                   : (wickExtreme <= nthTarget);

      if(wickTookTargets)
      {
         Print("TRADE REJECTED (big-wick filter): signal candle wick=",
               DoubleToString(wickExtreme, g_digits),
               " already reached TP", InpWickRejectTarget, "=",
               DoubleToString(nthTarget, g_digits),
               " -> not chasing exhaustion candle.");
         return;
      }
   }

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

   //--- 4) Open 3 trades, assigning skip-logic targets (2nd, 3rd, 4th)
   ulong  groupTickets[3] = {0, 0, 0};
   double tpUsed[3]       = {0.0, 0.0, 0.0};
   int    openedCount     = 0;

   for(int t = 0; t < 3; t++)
   {
      double tp = 0.0;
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

      tp = NormalizeDouble(ApplyTpBuffer(tp, isBuy), g_digits);
      double slSafe = NormalizeDouble(slPrice, g_digits);

      //--- Enforce broker minimum stop distance so the order is accepted
      ClampStops(isBuy, slSafe, tp);

      tpUsed[t] = tp;

      string comment = StringFormat("Sinai_T%d_%s", t+1, EnumToString(currentRiskMode));

      bool ok = false;
      if(isBuy)
         ok = trade.Buy(perTradeLot, _Symbol, entryPrice, slSafe, tp, comment);
      else
         ok = trade.Sell(perTradeLot, _Symbol, entryPrice, slSafe, tp, comment);

      if(ok)
      {
         groupTickets[t] = LastPositionTicket();
         openedCount++;
         Print("TRADE ", t+1, " OPENED: ", (isBuy?"BUY":"SELL"),
               " Lot=", DoubleToString(perTradeLot,2),
               " SL=", DoubleToString(slSafe,g_digits),
               " TP=", DoubleToString(tp,g_digits),
               " Ticket=", groupTickets[t],
               " Ret=", trade.ResultRetcodeDescription());
      }
      else
         Print("ERROR Trade ", t+1, " FAILED: ", trade.ResultRetcode(),
               " - ", trade.ResultRetcodeDescription());
   }

   //--- 5) Register the group for after-TP management
   if(openedCount > 0 && InpUseTpManagement)
      AddGroup(isBuy, entryPrice, tpUsed[0], tpUsed[1], tpUsed[2], slPrice, groupTickets);
}

//+==================================================================+
//|           STOP-LEVEL ENFORCEMENT & TICKET HELPERS                |
//+==================================================================+

//+------------------------------------------------------------------+
//| Clamp SL/TP so they respect the broker minimum stop distance.    |
//| Without this, indices/metals reject orders with "Invalid stops". |
//+------------------------------------------------------------------+
void ClampStops(const bool isBuy, double &sl, double &tp)
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   double minDist = (double)g_stopLevel * g_point;
   double need    = minDist + (2.0 * g_point);   // small safety pad

   if(isBuy)
   {
      double maxSL = bid - need;        // SL must sit at least 'need' below Bid
      if(sl > maxSL) sl = maxSL;
      double minTP = ask + need;        // TP must sit at least 'need' above Ask
      if(tp < minTP) tp = minTP;
   }
   else
   {
      double minSL = ask + need;        // SL must sit at least 'need' above Ask
      if(sl < minSL) sl = minSL;
      double maxTP = bid - need;        // TP must sit at least 'need' below Bid
      if(tp > maxTP) tp = maxTP;
   }

   sl = NormalizeDouble(sl, g_digits);
   tp = NormalizeDouble(tp, g_digits);
}

//+------------------------------------------------------------------+
//| Resolve the position ticket from the last trade result.          |
//+------------------------------------------------------------------+
ulong LastPositionTicket()
{
   ulong deal = trade.ResultDeal();
   if(deal > 0 && HistoryDealSelect(deal))
   {
      long posid = HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      if(posid > 0)
         return((ulong)posid);
   }
   return(trade.ResultOrder());
}

//+==================================================================+
//|             AFTER-TP TRADE-GROUP MANAGEMENT                      |
//+==================================================================+

//+------------------------------------------------------------------+
//| Register a freshly opened 3-trade group.                         |
//+------------------------------------------------------------------+
void AddGroup(const bool isBuy, const double entry,
              const double tp1, const double tp2, const double tp3,
              const double structSL, const ulong &tk[])
{
   int n = ArraySize(g_groups);
   ArrayResize(g_groups, n + 1);

   g_groups[n].active   = true;
   g_groups[n].isBuy    = isBuy;
   g_groups[n].entry    = entry;
   g_groups[n].tp1      = tp1;
   g_groups[n].tp2      = tp2;
   g_groups[n].tp3      = tp3;
   g_groups[n].structSL = structSL;
   for(int t = 0; t < 3; t++)
      g_groups[n].tickets[t] = (t < ArraySize(tk) ? tk[t] : 0);
   g_groups[n].stage    = 0;
   g_groups[n].opened   = TimeCurrent();

   Print("Group registered for management: TP1=", DoubleToString(tp1,g_digits),
         " TP2=", DoubleToString(tp2,g_digits), " TP3=", DoubleToString(tp3,g_digits));
}

//+------------------------------------------------------------------+
//| Manage all active groups (called every tick).                    |
//|  Stage 0 -> when TP1 reached: remaining SL -> break-even (entry) |
//|  Stage 1 -> when TP2 reached: remaining SL -> TP1 (lock-in)      |
//+------------------------------------------------------------------+
void ManageGroups()
{
   int n = ArraySize(g_groups);
   if(n == 0) return;

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   for(int gi = 0; gi < n; gi++)
   {
      if(!g_groups[gi].active) continue;

      //--- Refresh open tickets; deactivate group when all are closed
      int openCount = 0;
      for(int t = 0; t < 3; t++)
      {
         ulong tk = g_groups[gi].tickets[t];
         if(tk != 0 && PositionSelectByTicket(tk))
            openCount++;
         else
            g_groups[gi].tickets[t] = 0;
      }
      if(openCount == 0)
      {
         g_groups[gi].active = false;
         continue;
      }

      bool   isBuy = g_groups[gi].isBuy;
      double px    = isBuy ? bid : ask;

      //--- Stage 0 -> TP1 reached: move remaining SL to break-even
      if(g_groups[gi].stage == 0)
      {
         bool hit = isBuy ? (px >= g_groups[gi].tp1) : (px <= g_groups[gi].tp1);
         if(hit)
         {
            ModifyGroupSL(gi, g_groups[gi].entry);
            g_groups[gi].stage = 1;
            Print("Group ", gi, ": TP1 reached -> remaining SL -> BREAK-EVEN (",
                  DoubleToString(g_groups[gi].entry, g_digits), ").");
         }
      }

      //--- Stage 1 -> TP2 reached: lock remaining SL to TP1
      if(g_groups[gi].stage == 1)
      {
         bool hit = isBuy ? (px >= g_groups[gi].tp2) : (px <= g_groups[gi].tp2);
         if(hit)
         {
            ModifyGroupSL(gi, g_groups[gi].tp1);
            g_groups[gi].stage = 2;
            Print("Group ", gi, ": TP2 reached -> remaining SL LOCKED to TP1 (",
                  DoubleToString(g_groups[gi].tp1, g_digits), ").");
         }
      }
   }

   CompactGroups();
}

//+------------------------------------------------------------------+
//| Modify the SL of every still-open ticket in a group.             |
//| Only moves SL in the favorable direction and respects the        |
//| broker minimum stop distance from current price.                 |
//+------------------------------------------------------------------+
void ModifyGroupSL(const int gi, const double newSL)
{
   bool   isBuy   = g_groups[gi].isBuy;
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minDist = (double)g_stopLevel * g_point + (2.0 * g_point);
   double px      = isBuy ? bid : ask;
   double targetSL = NormalizeDouble(newSL, g_digits);

   //--- Respect min stop distance from current price
   if(isBuy  && (px - targetSL) < minDist) return;
   if(!isBuy && (targetSL - px) < minDist) return;

   for(int t = 0; t < 3; t++)
   {
      ulong tk = g_groups[gi].tickets[t];
      if(tk == 0) continue;
      if(!PositionSelectByTicket(tk)) { g_groups[gi].tickets[t] = 0; continue; }

      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);

      //--- Only improve (never loosen) the stop
      bool improve = isBuy ? (targetSL > curSL) : (curSL == 0.0 || targetSL < curSL);
      if(!improve) continue;

      if(!trade.PositionModify(tk, targetSL, curTP))
         Print("WARN: PositionModify failed ticket=", tk,
               " newSL=", DoubleToString(targetSL,g_digits),
               " ret=", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Remove inactive groups to keep the array small.                  |
//+------------------------------------------------------------------+
void CompactGroups()
{
   int n = ArraySize(g_groups);
   int w = 0;
   for(int i = 0; i < n; i++)
   {
      if(g_groups[i].active)
      {
         if(w != i) g_groups[w] = g_groups[i];
         w++;
      }
   }
   if(w != n) ArrayResize(g_groups, w);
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
//+------------------------------------------------------------------+
double FindFvgEdge(const bool isBuy)
{
   //--- scan from the just-closed candle backwards
   for(int i = 1; i <= InpFvgLookback; i++)
   {
      double hPrev = iHigh(_Symbol, _Period, i + 1); // older
      double lPrev = iLow(_Symbol,  _Period, i + 1);
      double hNext = iHigh(_Symbol, _Period, i - 1); // newer
      double lNext = iLow(_Symbol,  _Period, i - 1);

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
      double h  = iHigh(_Symbol, _Period, i);
      double l  = iLow(_Symbol,  _Period, i);
      double hL = iHigh(_Symbol, _Period, i + 1);
      double hR = iHigh(_Symbol, _Period, i - 1);
      double lL = iLow(_Symbol,  _Period, i + 1);
      double lR = iLow(_Symbol,  _Period, i - 1);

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
      int idx = iLowest(_Symbol, _Period, MODE_LOW, InpSwingLookback, 1);
      if(idx >= 0) return(iLow(_Symbol, _Period, idx));
   }
   else
   {
      int idx = iHighest(_Symbol, _Period, MODE_HIGH, InpSwingLookback, 1);
      if(idx >= 0) return(iHigh(_Symbol, _Period, idx));
   }
   return(0.0);
}

//+------------------------------------------------------------------+
//| Identify structural targets w/ skip-logic                        |
//+------------------------------------------------------------------+
int IdentifyTargets(const bool isBuy, const double entry, double &outTargets[])
{
   double raw[];
   int rawCount = 0;
   ArrayResize(raw, 0);

   //--- Collect swing-based structural targets across the scan range
   for(int i = 2; i <= InpTargetScan; i++)
   {
      double h  = iHigh(_Symbol, _Period, i);
      double l  = iLow(_Symbol,  _Period, i);
      double hL = iHigh(_Symbol, _Period, i + 1);
      double hR = iHigh(_Symbol, _Period, i - 1);
      double lL = iLow(_Symbol,  _Period, i + 1);
      double lR = iLow(_Symbol,  _Period, i - 1);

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

   //--- Collect FVG-based targets across scan range
   for(int i = 1; i <= InpTargetScan; i++)
   {
      double hPrev = iHigh(_Symbol, _Period, i + 1);
      double lPrev = iLow(_Symbol,  _Period, i + 1);
      double lNext = iLow(_Symbol,  _Period, i - 1);
      double hNext = iHigh(_Symbol, _Period, i - 1);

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

   //--- SKIP-LOGIC: skip the first target, take next three
   ArrayResize(outTargets, 0);
   int taken = 0;
   for(int i = 1; i < rawCount && taken < 3; i++)
   {
      ArrayResize(outTargets, taken + 1);
      outTargets[taken] = raw[i];
      Print("Target ", taken+1, " (skip-logic) = ", DoubleToString(raw[i], g_digits));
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
//|                        GUI / DASHBOARD                           |
//+==================================================================+

//+------------------------------------------------------------------+
//| Create dashboard                                                 |
//+------------------------------------------------------------------+
void CreateDashboard()
{
   //--- Background panel (room for title + 4 buttons + status + ADX + bias)
   int panelH = GUI_Y + (BTN_H + BTN_GAP) * 4 + 92;
   CreateRectLabel(PANEL_BG, GUI_X - 8, 8, BTN_W + 16, panelH, CLR_PANEL);

   //--- Title
   CreateTextLabel(LBL_TITLE, GUI_X, 12, "EA SINAI - RISK", clrGold, 10);

   //--- Buttons (clean vertical spacing)
   int y = GUI_Y;
   CreateButton(BTN_LOW,    GUI_X, y, BTN_W, BTN_H, "LOW");    y += BTN_H + BTN_GAP;
   CreateButton(BTN_MEDIUM, GUI_X, y, BTN_W, BTN_H, "MEDIUM"); y += BTN_H + BTN_GAP;
   CreateButton(BTN_HIGH,   GUI_X, y, BTN_W, BTN_H, "HIGH");   y += BTN_H + BTN_GAP;
   CreateButton(BTN_EDEN,   GUI_X, y, BTN_W, BTN_H, "EDEN");   y += BTN_H + BTN_GAP;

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
   string names[] = {PANEL_BG, LBL_TITLE, LBL_STATUS, LBL_ADX, LBL_BIAS, BTN_LOW, BTN_MEDIUM, BTN_HIGH, BTN_EDEN};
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
   ObjectSetInteger(0, BTN_LOW,    OBJPROP_BGCOLOR, (currentRiskMode == RISK_LOW)    ? CLR_ACTIVE : CLR_INACTIVE);
   ObjectSetInteger(0, BTN_MEDIUM, OBJPROP_BGCOLOR, (currentRiskMode == RISK_MEDIUM) ? CLR_ACTIVE : CLR_INACTIVE);
   ObjectSetInteger(0, BTN_HIGH,   OBJPROP_BGCOLOR, (currentRiskMode == RISK_HIGH)   ? CLR_ACTIVE : CLR_INACTIVE);
   ObjectSetInteger(0, BTN_EDEN,   OBJPROP_BGCOLOR, (currentRiskMode == RISK_EDEN)   ? C'200,40,40' : CLR_INACTIVE);

   //--- reset button states (un-press)
   ObjectSetInteger(0, BTN_LOW,    OBJPROP_STATE, false);
   ObjectSetInteger(0, BTN_MEDIUM, OBJPROP_STATE, false);
   ObjectSetInteger(0, BTN_HIGH,   OBJPROP_STATE, false);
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
      case RISK_LOW:    mode = "LOW (7%)";         break;
      case RISK_MEDIUM: mode = "MEDIUM (7%+50%)";  break;
      case RISK_HIGH:   mode = "HIGH (7%+100%)";   break;
      case RISK_EDEN:   mode = "EDEN (100%)";      break;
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
      case RISK_LOW:    name = "LOW (7%)";               break;
      case RISK_MEDIUM: name = "MEDIUM (7% + 50% lot)";  break;
      case RISK_HIGH:   name = "HIGH (7% + 100% lot)";   break;
      case RISK_EDEN:   name = "EDEN (100% of balance)"; break;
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
   //--- Keyboard hotkeys: 1=LOW, 2=MEDIUM, 3=HIGH, 4=EDEN
   if(id == CHARTEVENT_KEYDOWN)
   {
      switch((int)lparam)
      {
         case 49: case 97:  SetRiskMode(RISK_LOW,    "key 1"); break; // '1' / numpad 1
         case 50: case 98:  SetRiskMode(RISK_MEDIUM, "key 2"); break; // '2' / numpad 2
         case 51: case 99:  SetRiskMode(RISK_HIGH,   "key 3"); break; // '3' / numpad 3
         case 52: case 100: SetRiskMode(RISK_EDEN,   "key 4"); break; // '4' / numpad 4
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
   else if(sparam == BTN_EDEN)
      SetRiskMode(RISK_EDEN, "button");
}
//+------------------------------------------------------------------+
