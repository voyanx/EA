//+------------------------------------------------------------------+
//|                    SentinelFXEngine.mq5                           |
//|                    Sentinel FX Engine                              |
//|         Institutional Multi-Pair Intraday Trading EA              |
//|                                                                    |
//|  Architecture:                                                     |
//|    MainEA (this file) → PortfolioManager → per-symbol engines     |
//|    TrendEngine | VolatilityEngine | StructureEngine |              |
//|    LiquidityEngine | RiskManager | TradeManager | Logging          |
//|                                                                    |
//|  Principles: Deterministic, explainable, survivable.              |
//|  No martingale, no grid, no black-box ML.                         |
//+------------------------------------------------------------------+
#property copyright   "Sentinel FX Engine"
#property version     "2.00"
#property description "Intraday EA — M30 Entry + H1 Trend + 1:2 RR + 50%+ Win Rate"
#property strict

//+------------------------------------------------------------------+
//| Includes                                                          |
//+------------------------------------------------------------------+
#include "Include\Logging.mqh"
#include "Include\VolatilityEngine.mqh"
#include "Include\TrendEngine.mqh"
#include "Include\StructureEngine.mqh"
#include "Include\LiquidityEngine.mqh"
#include "Include\RiskManager.mqh"
#include "Include\TradeManager.mqh"
#include "Include\PortfolioManager.mqh"

//+------------------------------------------------------------------+
//| INPUT PARAMETERS — Grouped by function                            |
//+------------------------------------------------------------------+

//--- General
input string   InpEATag               = "SentinelFX";    // EA identifier tag
input int      InpMagicBase           = 100000;           // Magic number base
input int      InpMagicStep           = 1000;             // Magic step per symbol

//--- Symbols (comma-separated)
input string   InpSymbols             = "EURUSD,GBPUSD,USDJPY,AUDUSD";

//--- Timeframes (Intraday: H1 trend, M15 entry)
input ENUM_TIMEFRAMES InpTF_Trend     = PERIOD_H1;        // Trend timeframe (H1)
input ENUM_TIMEFRAMES InpTF_Entry     = PERIOD_M30;       // Entry timeframe (M30 — less noise)
input ENUM_TIMEFRAMES InpTF_StructH1  = PERIOD_M30;       // Structure TF primary (M30)
input ENUM_TIMEFRAMES InpTF_StructH4  = PERIOD_H1;        // Structure TF confirmation (H1)

//--- Session Filter (Intraday)
input int      InpSessionStartHour    = 8;                // Session start (UTC, London-NY overlap)
input int      InpSessionEndHour      = 16;               // Session end (UTC, peak hours only)
input int      InpNoEntryMinsBefore   = 30;               // No new entries within N min of session end

//--- Trend Engine (H1)
input int      InpEMA200_Period       = 200;              // EMA200 period
input int      InpEMA50_Period        = 50;               // EMA50 period
input int      InpSlopeWindow         = 8;                // Slope calculation window (bars)
input double   InpSlopeThreshold      = 1.5;              // Min slope for directional bias (points/bar)
input double   InpFlatThreshold       = 0.8;              // Below this slope = FLAT

//--- Volatility Engine (M15 primary, H1 secondary)
input int      InpATR_Period          = 14;               // ATR period
input int      InpATR_MA_Period       = 30;               // ATR smoothing MA period
input double   InpAlpha1              = 0.70;             // Compression threshold (ATR/ATR_MA)
input double   InpAlpha2              = 0.90;             // Expansion threshold (lower = more entries)
input double   InpAlpha3              = 1.80;             // Exhaustion threshold
input double   InpRangeSpikeMultiplier = 2.0;             // Range spike detection multiplier

//--- Structure Engine
input int      InpStructLookback      = 5;                // Fractal lookback (bars each side)

//--- Liquidity Engine
input double   InpWickThreshold       = 0.5;              // Min wick length as fraction of ATR
input double   InpLiqRangeMultiplier  = 1.5;              // Range spike vs ATR multiplier
input double   InpEqualLevelTolerance = 0.10;             // Equal level tolerance (fraction of ATR)
input int      InpConfirmWindow       = 4;                // Max bars for sweep confirmation

//--- Entry Engine
input double   InpPullbackPct         = 2.5;              // Pullback zone (multiple of ATR from EMA50)
input double   InpRSI_BuyThreshold    = 40.0;             // RSI buy zone low bound
input double   InpRSI_SellThreshold   = 60.0;             // RSI sell zone high bound
input int      InpRSI_Period          = 14;               // RSI period
input bool     InpRequireSweep        = false;            // Require liquidity sweep for entry

//--- Risk Management
input double   InpRiskPercent         = 0.8;              // Risk per trade (%)
input ENUM_SIZING_MODE InpSizingMode  = SIZING_EQUAL_WEIGHT; // Position sizing mode
input int      InpMaxTradesPerPair    = 2;                // Max simultaneous trades per pair
input int      InpMaxTradesPortfolio  = 4;                // Max simultaneous trades total
input double   InpMaxPortfolioRiskPct = 4.0;              // Max portfolio risk (%)
input double   InpDailyLossLimit      = 2.5;              // Daily loss limit (%)
input double   InpOverallDDLimit      = 8.0;              // Overall drawdown limit (%)
input int      InpConsecutiveLossLimit = 3;               // Consecutive loss pause threshold
input int      InpPauseHours          = 4;                // Pause duration after loss streak (hours)
input double   InpCorrThreshold       = 0.75;             // Correlation threshold for scaling
input double   InpCorrScaleDown       = 0.50;             // Scale factor when correlated
input int      InpCorrWindow          = 30;               // Correlation calculation window (bars)

//--- Trade Management
input int      InpSlippage            = 20;               // Max slippage (points)
input double   InpMaxSpread           = 20.0;             // Max spread filter (points)
input int      InpTimeLimitBars       = 16;               // Time kill after N bars (M30 = 8 hours)
input double   InpPartialCloseRatio   = 0.0;              // Partial close fraction (0=disabled for clean 1:2)
input double   InpPartialCloseR       = 1.0;              // R-multiple for partial close
input double   InpMoveToBE_R          = 1.0;              // R-multiple for BE move
input double   InpTP_Multiplier       = 2.0;              // TP = SL * this multiplier (1:2 RR)
input bool     InpUseTrailing         = true;             // Enable ATR trailing stop
input double   InpTrailingStartR      = 1.8;              // Start trailing after this R (let winners reach 2R)
input double   InpTrailingATRMult     = 1.0;              // Trailing distance = ATR * mult

//--- Logging
input ENUM_LOG_LEVEL InpLogLevel      = LOG_INFO;         // Logging verbosity
input bool     InpCSVLogging          = true;             // Enable CSV trade logging
input bool     InpEquitySnapshots     = true;             // Enable equity snapshots
input int      InpEquitySnapMinutes   = 15;               // Equity snapshot interval (minutes)

//--- News Filter (placeholder)
input bool     InpNewsFilter          = false;            // Enable news filter

//--- Safe Mode (prop-firm compatible)
input bool     InpSafeMode            = false;            // Enable safe mode overrides
input double   InpSafe_DailyDD        = 2.0;              // Safe mode: daily DD limit (%)
input double   InpSafe_OverallDD      = 6.0;              // Safe mode: overall DD limit (%)
input double   InpSafe_RiskPercent    = 0.50;             // Safe mode: risk per trade (%)
input int      InpSafe_MaxPortfolio   = 3;                // Safe mode: max portfolio trades

//+------------------------------------------------------------------+
//| Global module instances                                           |
//+------------------------------------------------------------------+
CLogger           g_logger;
CRiskManager      g_risk;
CTradeManager     g_trade;
CPortfolioManager g_portfolio;

//+------------------------------------------------------------------+
//| Parse comma-separated symbol string                               |
//+------------------------------------------------------------------+
int ParseSymbols(string input_str, string &result[])
{
   string temp = input_str;
   StringReplace(temp, " ", "");
   int count = 0;
   ArrayResize(result, 0);

   while(StringLen(temp) > 0)
   {
      int pos = StringFind(temp, ",");
      string sym;
      if(pos >= 0)
      {
         sym = StringSubstr(temp, 0, pos);
         temp = StringSubstr(temp, pos + 1);
      }
      else
      {
         sym = temp;
         temp = "";
      }

      if(StringLen(sym) > 0)
      {
         ArrayResize(result, count + 1);
         result[count] = sym;
         count++;
      }
   }
   return count;
}

//+------------------------------------------------------------------+
int OnInit()
{
   // --- Logger ---
   g_logger.Init(InpEATag, InpLogLevel, InpCSVLogging, InpEquitySnapshots,
                 InpEquitySnapMinutes);
   g_logger.Info("Main", "=== Sentinel FX Engine v2.00 Intraday Initializing ===");

   // --- Parse symbols ---
   string symbols[];
   int pairCount = ParseSymbols(InpSymbols, symbols);
   if(pairCount == 0)
   {
      g_logger.Error("Main", "No valid symbols parsed from input");
      return INIT_FAILED;
   }

   for(int i = 0; i < pairCount; i++)
      g_logger.Info("Main", "Symbol[" + IntegerToString(i) + "] = " + symbols[i]);

   // --- Apply safe mode overrides ---
   double riskPct      = InpSafeMode ? InpSafe_RiskPercent  : InpRiskPercent;
   double dailyDD      = InpSafeMode ? InpSafe_DailyDD      : InpDailyLossLimit;
   double overallDD    = InpSafeMode ? InpSafe_OverallDD     : InpOverallDDLimit;
   int    maxPortfolio = InpSafeMode ? InpSafe_MaxPortfolio  : InpMaxTradesPortfolio;

   if(InpSafeMode)
      g_logger.Warn("Main", "SAFE MODE active — prop-firm compatible parameters applied");

   // --- Risk Manager ---
   g_risk.Init(riskPct, InpSizingMode,
               InpMaxTradesPerPair, maxPortfolio,
               InpMaxPortfolioRiskPct,
               dailyDD, overallDD,
               InpConsecutiveLossLimit, InpPauseHours,
               InpCorrThreshold, InpCorrScaleDown,
               &g_logger);

   // --- Trade Manager ---
   g_trade.Init(InpSlippage, InpMaxSpread, InpTimeLimitBars,
                InpPartialCloseRatio, InpPartialCloseR,
                InpMoveToBE_R, InpTP_Multiplier,
                InpUseTrailing, InpTrailingStartR, InpTrailingATRMult,
                &g_risk, &g_logger);

   // --- Portfolio Manager ---
   if(!g_portfolio.Init(symbols, pairCount,
      InpMagicBase, InpMagicStep,
      InpTF_Trend, InpTF_Entry, InpTF_StructH1, InpTF_StructH4,
      InpATR_Period, InpATR_MA_Period,
      InpAlpha1, InpAlpha2, InpAlpha3, InpRangeSpikeMultiplier,
      InpEMA200_Period, InpEMA50_Period,
      InpSlopeWindow, InpSlopeThreshold, InpFlatThreshold,
      InpStructLookback,
      InpWickThreshold, InpLiqRangeMultiplier,
      InpEqualLevelTolerance, InpConfirmWindow,
      InpPullbackPct, InpRSI_BuyThreshold, InpRSI_SellThreshold,
      InpRSI_Period, InpRequireSweep,
      InpSizingMode, InpCorrWindow,
      InpNewsFilter,
      InpSessionStartHour, InpSessionEndHour, InpNoEntryMinsBefore,
      &g_risk, &g_trade, &g_logger))
   {
      g_logger.Error("Main", "Portfolio initialization failed");
      return INIT_FAILED;
   }

   g_logger.Info("Main", "=== Sentinel FX Engine Intraday Initialized Successfully ===");
   g_logger.Info("Main", "Pairs=" + IntegerToString(pairCount) +
      " Risk=" + DoubleToString(riskPct, 2) + "%" +
      " DailyDD=" + DoubleToString(dailyDD, 1) + "%" +
      " OverallDD=" + DoubleToString(overallDD, 1) + "%" +
      " Session=" + IntegerToString(InpSessionStartHour) + ":00-" +
      IntegerToString(InpSessionEndHour) + ":00 UTC");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   g_logger.Info("Main", "Sentinel FX Engine deinitializing, reason=" +
      IntegerToString(reason));

   g_portfolio.Deinit();
   g_trade.Deinit();
   g_logger.Deinit();
}

//+------------------------------------------------------------------+
void OnTick()
{
   g_portfolio.OnTick();
}

//+------------------------------------------------------------------+
//| OnTrade: detect closed positions and notify risk manager          |
//+------------------------------------------------------------------+
void OnTrade()
{
   static int prevDeals = 0;
   int currentDeals = HistoryDealsTotal();

   if(currentDeals > prevDeals)
   {
      // Check latest deal for closed position
      if(HistorySelect(0, TimeCurrent()))
      {
         int total = HistoryDealsTotal();
         for(int i = prevDeals; i < total; i++)
         {
            ulong dealTicket = HistoryDealGetTicket(i);
            if(dealTicket == 0) continue;

            ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
            if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
            {
               double profit = HistoryDealGetDouble(dealTicket, DEAL_PROFIT);
               double commission = HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
               double swap = HistoryDealGetDouble(dealTicket, DEAL_SWAP);
               double netProfit = profit + commission + swap;

               string sym = HistoryDealGetString(dealTicket, DEAL_SYMBOL);
               long dealType = HistoryDealGetInteger(dealTicket, DEAL_TYPE);
               string dir = (dealType == DEAL_TYPE_BUY) ? "BUY" : "SELL";
               double dealPrice = HistoryDealGetDouble(dealTicket, DEAL_PRICE);

               g_risk.OnTradeClose(netProfit);

               g_logger.LogTradeClose(sym, dir, 0, dealPrice, netProfit,
                  "Closed", (int)HistoryDealGetInteger(dealTicket, DEAL_MAGIC));
            }
         }
      }
      prevDeals = currentDeals;
   }
}

//+------------------------------------------------------------------+
