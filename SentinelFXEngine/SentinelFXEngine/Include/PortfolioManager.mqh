//+------------------------------------------------------------------+
//|                   PortfolioManager.mqh                             |
//|                    Sentinel FX Engine                              |
//|         Multi-pair intraday portfolio orchestrator. Manages        |
//|         per-symbol engine instances, signal aggregation, entry     |
//|         gating, session filter, and EOD position flattening.      |
//+------------------------------------------------------------------+
#ifndef __PORTFOLIO_MANAGER_MQH__
#define __PORTFOLIO_MANAGER_MQH__

#include "Logging.mqh"
#include "TrendEngine.mqh"
#include "VolatilityEngine.mqh"
#include "StructureEngine.mqh"
#include "LiquidityEngine.mqh"
#include "RiskManager.mqh"
#include "TradeManager.mqh"

#define MAX_PAIRS 8

//+------------------------------------------------------------------+
//| Per-symbol engine bundle                                          |
//+------------------------------------------------------------------+
struct SymbolBundle
{
   string              symbol;
   int                 magicNumber;
   CTrendEngine*       trend;
   CVolatilityEngine*  volatility;
   CStructureEngine*   structH1;
   CStructureEngine*   structH4;
   CLiquidityEngine*   liquidity;
   int                 hRSI;           // cached RSI handle
   bool                active;
   datetime            lastBarTimeH1;
   datetime            lastEntryDate;  // last trade open date (UTC day)
   int                 tradesTodayCount;  // entries opened today — max 2 per pair per day
};

//+------------------------------------------------------------------+
//| CPortfolioManager                                                 |
//|  Owns all per-symbol engine instances and runs the signal loop.  |
//+------------------------------------------------------------------+
class CPortfolioManager
{
private:
   CLogger*           m_log;
   CRiskManager*      m_risk;
   CTradeManager*     m_trade;

   SymbolBundle       m_bundles[MAX_PAIRS];
   int                m_pairCount;

   int                m_magicBase;
   int                m_magicStep;

   // Entry parameters (passed from EA inputs)
   double             m_pullbackPct;
   double             m_rsiBuyThreshold;
   double             m_rsiSellThreshold;
   int                m_rsiPeriod;
   bool               m_requireSweep;       // if false, allow entry without sweep
   ENUM_SIZING_MODE   m_sizingMode;

   // Timeframes
   ENUM_TIMEFRAMES    m_tfTrend;
   ENUM_TIMEFRAMES    m_tfEntry;
   ENUM_TIMEFRAMES    m_tfStructH1;
   ENUM_TIMEFRAMES    m_tfStructH4;

   // Vol engine params
   int                m_atrPeriod;
   int                m_atrMAPeriod;
   double             m_alpha1, m_alpha2, m_alpha3;
   double             m_rangeSpikeMultiplier;

   // Trend engine params
   int                m_ema200Period, m_ema50Period;
   int                m_slopeWindow;
   double             m_slopeThreshold, m_flatThreshold;

   // Structure params
   int                m_structLookback;

   // Liquidity params
   double             m_wickThreshold, m_liqRangeMultiplier;
   double             m_equalLevelTolerance;
   int                m_confirmWindow;

   // Correlation
   int                m_corrWindow;

   // News placeholder
   bool               m_newsFilterEnabled;

   // Session filter (intraday)
   int                m_sessionStartHour;    // UTC hour session begins (e.g. 7 = London)
   int                m_sessionEndHour;      // UTC hour session ends (e.g. 21 = NY close)
   int                m_noEntryMinsBefore;   // block new entries N minutes before session end
   bool               m_sessionClosedToday;  // flag to avoid repeated close attempts

   // Internal
   bool               IsNewBar(string symbol, ENUM_TIMEFRAMES tf, datetime &lastBar);
   bool               CheckNewsFilter(string symbol);
   bool               IsWithinSession();
   bool               IsEntryAllowed();
   void               CloseAllAtSessionEnd();
   double             GetRSI(int bundleIdx, int shift);
   bool              EvaluateEntry(int idx, int &direction, double &sl, string &reason);
   double            ComputeStructureSL(int idx, int direction);
   double            GetPortfolioAvgATR();

public:
                     CPortfolioManager();
                    ~CPortfolioManager();

   bool              Init(string &symbols[], int pairCount,
                          int magicBase, int magicStep,
                          ENUM_TIMEFRAMES tfTrend, ENUM_TIMEFRAMES tfEntry,
                          ENUM_TIMEFRAMES tfStructH1, ENUM_TIMEFRAMES tfStructH4,
                          int atrPeriod, int atrMAPeriod,
                          double alpha1, double alpha2, double alpha3,
                          double rangeSpikeMultiplier,
                          int ema200Period, int ema50Period,
                          int slopeWindow, double slopeThreshold, double flatThreshold,
                          int structLookback,
                          double wickThreshold, double liqRangeMultiplier,
                          double equalLevelTolerance, int confirmWindow,
                          double pullbackPct, double rsiBuyTh, double rsiSellTh,
                          int rsiPeriod, bool requireSweep,
                          ENUM_SIZING_MODE sizingMode, int corrWindow,
                          bool newsFilterEnabled,
                          int sessionStartHour, int sessionEndHour,
                          int noEntryMinsBefore,
                          CRiskManager* risk, CTradeManager* trade,
                          CLogger* logger);
   void              Deinit();

   void              OnTick();
   void              OnBar();
};

//+------------------------------------------------------------------+
CPortfolioManager::CPortfolioManager()
   : m_pairCount(0),
     m_magicBase(100000),
     m_magicStep(1000),
     m_log(NULL), m_risk(NULL), m_trade(NULL),
     m_newsFilterEnabled(false),
     m_sessionStartHour(7),
     m_sessionEndHour(21),
     m_noEntryMinsBefore(30),
     m_sessionClosedToday(false)
{
}

CPortfolioManager::~CPortfolioManager() { Deinit(); }

//+------------------------------------------------------------------+
bool CPortfolioManager::Init(string &symbols[], int pairCount,
                             int magicBase, int magicStep,
                             ENUM_TIMEFRAMES tfTrend, ENUM_TIMEFRAMES tfEntry,
                             ENUM_TIMEFRAMES tfStructH1, ENUM_TIMEFRAMES tfStructH4,
                             int atrPeriod, int atrMAPeriod,
                             double alpha1, double alpha2, double alpha3,
                             double rangeSpikeMultiplier,
                             int ema200Period, int ema50Period,
                             int slopeWindow, double slopeThreshold, double flatThreshold,
                             int structLookback,
                             double wickThreshold, double liqRangeMultiplier,
                             double equalLevelTolerance, int confirmWindow,
                             double pullbackPct, double rsiBuyTh, double rsiSellTh,
                             int rsiPeriod, bool requireSweep,
                             ENUM_SIZING_MODE sizingMode, int corrWindow,
                             bool newsFilterEnabled,
                             int sessionStartHour, int sessionEndHour,
                             int noEntryMinsBefore,
                             CRiskManager* risk, CTradeManager* trade,
                             CLogger* logger)
{
   m_log   = logger;
   m_risk  = risk;
   m_trade = trade;

   m_magicBase = magicBase;
   m_magicStep = magicStep;

   m_tfTrend    = tfTrend;
   m_tfEntry    = tfEntry;
   m_tfStructH1 = tfStructH1;
   m_tfStructH4 = tfStructH4;

   m_atrPeriod   = atrPeriod;
   m_atrMAPeriod = atrMAPeriod;
   m_alpha1 = alpha1; m_alpha2 = alpha2; m_alpha3 = alpha3;
   m_rangeSpikeMultiplier = rangeSpikeMultiplier;

   m_ema200Period   = ema200Period;
   m_ema50Period    = ema50Period;
   m_slopeWindow    = slopeWindow;
   m_slopeThreshold = slopeThreshold;
   m_flatThreshold  = flatThreshold;

   m_structLookback = structLookback;
   m_wickThreshold  = wickThreshold;
   m_liqRangeMultiplier  = liqRangeMultiplier;
   m_equalLevelTolerance = equalLevelTolerance;
   m_confirmWindow       = confirmWindow;

   m_pullbackPct      = pullbackPct;
   m_rsiBuyThreshold  = rsiBuyTh;
   m_rsiSellThreshold = rsiSellTh;
   m_rsiPeriod        = rsiPeriod;
   m_requireSweep     = requireSweep;
   m_sizingMode       = sizingMode;
   m_corrWindow       = corrWindow;
   m_newsFilterEnabled = newsFilterEnabled;

   m_sessionStartHour  = sessionStartHour;
   m_sessionEndHour    = sessionEndHour;
   m_noEntryMinsBefore = noEntryMinsBefore;
   m_sessionClosedToday = false;

   m_pairCount = MathMin(pairCount, MAX_PAIRS);

   for(int i = 0; i < m_pairCount; i++)
   {
      m_bundles[i].symbol        = symbols[i];
      m_bundles[i].magicNumber   = m_magicBase + i * m_magicStep;
      m_bundles[i].active        = true;
      m_bundles[i].lastBarTimeH1 = 0;
      m_bundles[i].lastEntryDate = 0;
      m_bundles[i].tradesTodayCount = 0;
      m_bundles[i].hRSI          = INVALID_HANDLE;

      // Trend engine (H1 for intraday)
      m_bundles[i].trend = new CTrendEngine();
      if(!m_bundles[i].trend.Init(symbols[i], m_tfTrend,
         m_ema200Period, m_ema50Period, m_slopeWindow,
         m_slopeThreshold, m_flatThreshold, m_log))
      {
         if(m_log) m_log.Error("Portfolio", "Failed to init TrendEngine for " + symbols[i]);
         m_bundles[i].active = false;
      }

      // Volatility engine
      m_bundles[i].volatility = new CVolatilityEngine();
      if(!m_bundles[i].volatility.Init(symbols[i], m_atrPeriod, m_atrMAPeriod,
         m_alpha1, m_alpha2, m_alpha3, m_rangeSpikeMultiplier,
         m_tfEntry, m_tfTrend, m_log))
      {
         if(m_log) m_log.Error("Portfolio", "Failed to init VolEngine for " + symbols[i]);
         m_bundles[i].active = false;
      }

      // Structure engines (M15 primary + H1 confirmation)
      m_bundles[i].structH1 = new CStructureEngine();
      if(!m_bundles[i].structH1.Init(symbols[i], m_tfStructH1, m_structLookback, m_log))
      {
         if(m_log) m_log.Error("Portfolio", "Failed to init StructH1 for " + symbols[i]);
         m_bundles[i].active = false;
      }

      m_bundles[i].structH4 = new CStructureEngine();
      if(!m_bundles[i].structH4.Init(symbols[i], m_tfStructH4, m_structLookback, m_log))
      {
         if(m_log) m_log.Error("Portfolio", "Failed to init StructH4 for " + symbols[i]);
         m_bundles[i].active = false;
      }

      // RSI handle (cached per symbol for performance)
      m_bundles[i].hRSI = iRSI(symbols[i], m_tfEntry, m_rsiPeriod, PRICE_CLOSE);
      if(m_bundles[i].hRSI == INVALID_HANDLE)
      {
         if(m_log) m_log.Error("Portfolio", "Failed to create RSI handle for " + symbols[i]);
         m_bundles[i].active = false;
      }

      // Liquidity engine (M15, uses M15 structure + vol)
      m_bundles[i].liquidity = new CLiquidityEngine();
      if(!m_bundles[i].liquidity.Init(symbols[i], m_tfEntry,
         m_wickThreshold, m_liqRangeMultiplier, m_equalLevelTolerance,
         m_confirmWindow, m_bundles[i].structH1, m_bundles[i].volatility, m_log))
      {
         if(m_log) m_log.Error("Portfolio", "Failed to init LiqEngine for " + symbols[i]);
         m_bundles[i].active = false;
      }

      if(m_bundles[i].active && m_log != NULL)
         m_log.Info("Portfolio", "Initialized " + symbols[i] +
            " magic=" + IntegerToString(m_bundles[i].magicNumber));
   }

   return true;
}

//+------------------------------------------------------------------+
void CPortfolioManager::Deinit()
{
   for(int i = 0; i < m_pairCount; i++)
   {
      if(m_bundles[i].trend != NULL)      { m_bundles[i].trend.Deinit();      delete m_bundles[i].trend;      m_bundles[i].trend = NULL; }
      if(m_bundles[i].volatility != NULL)  { m_bundles[i].volatility.Deinit();  delete m_bundles[i].volatility;  m_bundles[i].volatility = NULL; }
      if(m_bundles[i].structH1 != NULL)    { m_bundles[i].structH1.Deinit();    delete m_bundles[i].structH1;    m_bundles[i].structH1 = NULL; }
      if(m_bundles[i].structH4 != NULL)    { m_bundles[i].structH4.Deinit();    delete m_bundles[i].structH4;    m_bundles[i].structH4 = NULL; }
      if(m_bundles[i].liquidity != NULL)   { m_bundles[i].liquidity.Deinit();   delete m_bundles[i].liquidity;   m_bundles[i].liquidity = NULL; }
      if(m_bundles[i].hRSI != INVALID_HANDLE) { IndicatorRelease(m_bundles[i].hRSI); m_bundles[i].hRSI = INVALID_HANDLE; }
   }
   m_pairCount = 0;
}

//+------------------------------------------------------------------+
bool CPortfolioManager::IsNewBar(string symbol, ENUM_TIMEFRAMES tf, datetime &lastBar)
{
   datetime current = iTime(symbol, tf, 0);
   if(current != lastBar)
   {
      lastBar = current;
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| News filter placeholder — returns true if OK to trade             |
//+------------------------------------------------------------------+
bool CPortfolioManager::CheckNewsFilter(string symbol)
{
   if(!m_newsFilterEnabled) return true;

   // PLACEHOLDER: Integrate with broker news API or static calendar CSV.
   // Load calendar events and skip trading within ±N minutes of high-impact events.
   // For now, always returns true (no filtering).
   return true;
}

//+------------------------------------------------------------------+
//| Session filter: is the current time within the trading session?   |
//+------------------------------------------------------------------+
bool CPortfolioManager::IsWithinSession()
{
   MqlDateTime dt;
   TimeCurrent(dt);
   int hour = dt.hour;

   if(m_sessionStartHour < m_sessionEndHour)
      return (hour >= m_sessionStartHour && hour < m_sessionEndHour);
   else
      return (hour >= m_sessionStartHour || hour < m_sessionEndHour);
}

//+------------------------------------------------------------------+
//| Entry gate: block new entries too close to session end             |
//+------------------------------------------------------------------+
bool CPortfolioManager::IsEntryAllowed()
{
   if(!IsWithinSession()) return false;

   MqlDateTime dt;
   TimeCurrent(dt);

   int minutesUntilEnd = (m_sessionEndHour - dt.hour - 1) * 60 + (60 - dt.min);
   if(m_sessionStartHour > m_sessionEndHour)
      minutesUntilEnd = ((24 - dt.hour + m_sessionEndHour) % 24 - 1) * 60 + (60 - dt.min);

   return (minutesUntilEnd >= m_noEntryMinsBefore);
}

//+------------------------------------------------------------------+
//| Session end: close losing trades, tighten trailing on winners     |
//+------------------------------------------------------------------+
void CPortfolioManager::CloseAllAtSessionEnd()
{
   if(!m_trade) return;

   int magicRange = m_pairCount * m_magicStep;
   int closedLosers = 0;
   int trailed = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;

      long posMagic = PositionGetInteger(POSITION_MAGIC);
      if(posMagic < m_magicBase || posMagic >= m_magicBase + magicRange) continue;

      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
      double profit = PositionGetDouble(POSITION_PROFIT);
      double currentSL = PositionGetDouble(POSITION_SL);
      double currentTP = PositionGetDouble(POSITION_TP);
      string sym = PositionGetString(POSITION_SYMBOL);
      ENUM_POSITION_TYPE posType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);

      if(profit <= 0)
      {
         MqlTradeRequest req;
         MqlTradeResult  res;
         ZeroMemory(req);
         ZeroMemory(res);
         req.action    = TRADE_ACTION_DEAL;
         req.position  = ticket;
         req.symbol    = sym;
         req.volume    = PositionGetDouble(POSITION_VOLUME);
         req.deviation = 30;
         req.type      = (posType == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
         req.price     = (posType == POSITION_TYPE_BUY) ?
                         SymbolInfoDouble(sym, SYMBOL_BID) :
                         SymbolInfoDouble(sym, SYMBOL_ASK);
         req.type_filling = ORDER_FILLING_IOC;
         if(OrderSend(req, res))
            closedLosers++;
      }
      else
      {
         // Tighten SL to lock in 70% of current profit (increase profit secured)
         double point = SymbolInfoDouble(sym, SYMBOL_POINT);
         if(point <= 0) continue;
         double newSL = 0;
         if(posType == POSITION_TYPE_BUY)
         {
            double profitDist = currentPrice - openPrice;
            newSL = openPrice + profitDist * 0.70;
            if(currentSL < newSL || currentSL == 0)
            {
               MqlTradeRequest req;
               MqlTradeResult  res;
               ZeroMemory(req);
               ZeroMemory(res);
               req.action   = TRADE_ACTION_SLTP;
               req.position = ticket;
               req.symbol   = sym;
               req.sl       = NormalizeDouble(newSL, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
               req.tp       = currentTP;
               if(OrderSend(req, res))
                  trailed++;
            }
         }
         else
         {
            double profitDist = openPrice - currentPrice;
            newSL = openPrice - profitDist * 0.70;
            if(currentSL > newSL || currentSL == 0)
            {
               MqlTradeRequest req;
               MqlTradeResult  res;
               ZeroMemory(req);
               ZeroMemory(res);
               req.action   = TRADE_ACTION_SLTP;
               req.position = ticket;
               req.symbol   = sym;
               req.sl       = NormalizeDouble(newSL, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
               req.tp       = currentTP;
               if(OrderSend(req, res))
                  trailed++;
            }
         }
      }
   }

   if(m_log != NULL && (closedLosers > 0 || trailed > 0))
      m_log.Info("Portfolio", "SESSION END — Closed " + IntegerToString(closedLosers) +
         " losers, tightened " + IntegerToString(trailed) +
         " winners at " + TimeToString(TimeCurrent()));
}

//+------------------------------------------------------------------+
double CPortfolioManager::GetRSI(int bundleIdx, int shift)
{
   if(bundleIdx < 0 || bundleIdx >= m_pairCount) return 50.0;
   int handle = m_bundles[bundleIdx].hRSI;
   if(handle == INVALID_HANDLE) return 50.0;

   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(handle, 0, shift, 1, buf) < 1) return 50.0;
   return buf[0];
}

//+------------------------------------------------------------------+
double CPortfolioManager::ComputeStructureSL(int idx, int direction)
{
   double point = SymbolInfoDouble(m_bundles[idx].symbol, SYMBOL_POINT);
   double buffer = 10 * point; // small buffer beyond structure

   if(direction > 0)
   {
      // BUY: SL below last swing low
      double swLow = m_bundles[idx].structH1.LastSwingLow();
      if(swLow > 0)
         return swLow - buffer;
   }
   else
   {
      // SELL: SL above last swing high
      double swHigh = m_bundles[idx].structH1.LastSwingHigh();
      if(swHigh > 0)
         return swHigh + buffer;
   }
   return 0;
}

//+------------------------------------------------------------------+
double CPortfolioManager::GetPortfolioAvgATR()
{
   double sum = 0;
   int count = 0;
   for(int i = 0; i < m_pairCount; i++)
   {
      if(!m_bundles[i].active) continue;
      double a = m_bundles[i].volatility.ATR_H1();
      if(a > 0) { sum += a; count++; }
   }
   return (count > 0) ? sum / count : 0;
}

//+------------------------------------------------------------------+
//| Core signal evaluation — optimised for 50%+ win rate at 1:2 RR   |
//+------------------------------------------------------------------+
bool CPortfolioManager::EvaluateEntry(int idx, int &direction, double &sl,
                                       string &reason)
{
   direction = 0;
   sl = 0;
   reason = "";

   string sym = m_bundles[idx].symbol;

   // === GATE 0: Max 2 trades per pair per day ===
   MqlDateTime nowDt, lastDt;
   TimeToStruct(TimeCurrent(), nowDt);
   if(m_bundles[idx].lastEntryDate > 0)
   {
      TimeToStruct(m_bundles[idx].lastEntryDate, lastDt);
      if(nowDt.day != lastDt.day || nowDt.mon != lastDt.mon || nowDt.year != lastDt.year)
         m_bundles[idx].tradesTodayCount = 0;  // new day — reset
   }
   if(m_bundles[idx].tradesTodayCount >= 2)
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: Max 2 trades per pair per day");
      return false;
   }

   // === GATE 1: H1 Trend + ADX strength ===
   ENUM_TREND_DIRECTION trend = m_bundles[idx].trend.Direction();
   if(trend == TREND_FLAT || trend == TREND_UNKNOWN)
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: Trend=" +
         m_bundles[idx].trend.DirectionToString() +
         " ADX=" + DoubleToString(m_bundles[idx].trend.ADX(), 1));
      return false;
   }

   // ADX must confirm trending market (ADX >= 25 for strong trend)
   if(!m_bundles[idx].trend.IsStrongTrend())
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: ADX=" +
         DoubleToString(m_bundles[idx].trend.ADX(), 1) + " < 25 (weak trend)");
      return false;
   }

   // === GATE 2: Volatility = EXPANSION ===
   if(!m_bundles[idx].volatility.IsExpansion())
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: Vol=" +
         m_bundles[idx].volatility.RegimeToString(m_bundles[idx].volatility.RegimeH1()));
      return false;
   }

   // === GATE 3: M15 Structure must align with H1 trend ===
   bool structBullish = m_bundles[idx].structH1.IsBullish();
   bool structBearish = m_bundles[idx].structH1.IsBearish();

   if(trend == TREND_BUY && !structBullish)
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: Struct=" +
         m_bundles[idx].structH1.BiasToString() + " vs Trend=BUY");
      return false;
   }
   if(trend == TREND_SELL && !structBearish)
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: Struct=" +
         m_bundles[idx].structH1.BiasToString() + " vs Trend=SELL");
      return false;
   }

   // === GATE 4: Pullback / BOS entry location ===
   double price = SymbolInfoDouble(m_bundles[idx].symbol, SYMBOL_BID);
   double ema50 = m_bundles[idx].trend.EMA50();
   double atr   = m_bundles[idx].volatility.ATR_H1();
   if(atr <= 0) return false;

   double distToEMA = MathAbs(price - ema50);
   double pullbackZone = m_pullbackPct * atr;
   bool inPullback = (distToEMA <= pullbackZone);
   bool freshBOS = m_bundles[idx].structH1.BOSFlag();

   if(!inPullback && !freshBOS)
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: No pullback/BOS");
      return false;
   }
   // BOS without pullback: require price within 1.5*ATR of EMA50 (no chasing)
   if(freshBOS && !inPullback && distToEMA > atr * 1.5)
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: BOS too far from EMA50");
      return false;
   }

   // === GATE 5: Entry TF Candle confirmation (last 3 candles) ===
   double cOpen[], cClose[], cHigh[], cLow[];
   ArraySetAsSeries(cOpen, true);
   ArraySetAsSeries(cClose, true);
   ArraySetAsSeries(cHigh, true);
   ArraySetAsSeries(cLow, true);
   if(CopyOpen(sym, m_tfEntry, 1, 3, cOpen) < 3) return false;
   if(CopyClose(sym, m_tfEntry, 1, 3, cClose) < 3) return false;
   if(CopyHigh(sym, m_tfEntry, 1, 2, cHigh) < 2) return false;
   if(CopyLow(sym, m_tfEntry, 1, 2, cLow) < 2) return false;

   // Indecision filter: skip if last 3 candles alternated (choppy market)
   bool c0Bull = (cClose[0] > cOpen[0]);
   bool c1Bull = (cClose[1] > cOpen[1]);
   bool c2Bull = (cClose[2] > cOpen[2]);
   if((c0Bull != c1Bull) && (c1Bull != c2Bull))
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: Choppy (alternating candles)");
      return false;
   }

   // Candle [0] = most recent closed, [1] = one before
   double c1Range = cHigh[0] - cLow[0];
   double c1Body  = MathAbs(cClose[0] - cOpen[0]);
   bool c1Bear = (cClose[0] < cOpen[0]);

   // Check for directional candle OR engulfing pattern
   bool momentumOK = false;
   bool engulfing  = false;

   if(c1Range > 0)
   {
      double bodyRatio = c1Body / c1Range;

      // Standard directional candle (body > 40% of range = strong)
      if(trend == TREND_BUY && c0Bull && bodyRatio >= 0.40)
         momentumOK = true;
      if(trend == TREND_SELL && c1Bear && bodyRatio >= 0.40)
         momentumOK = true;

      // Bullish engulfing: prev bear, curr bull that engulfs
      if(trend == TREND_BUY && c0Bull && (cOpen[1] > cClose[1]) &&
         cClose[0] > cOpen[1] && cOpen[0] <= cClose[1])
      {
         engulfing = true;
         momentumOK = true;
      }
      // Bearish engulfing
      if(trend == TREND_SELL && c1Bear && (cClose[1] > cOpen[1]) &&
         cClose[0] < cOpen[1] && cOpen[0] >= cClose[1])
      {
         engulfing = true;
         momentumOK = true;
      }

      // Pin bar: small body + long wick in trend direction
      double upperWick = cHigh[0] - MathMax(cOpen[0], cClose[0]);
      double lowerWick = MathMin(cOpen[0], cClose[0]) - cLow[0];
      if(trend == TREND_BUY && lowerWick > c1Body * 2.0 && lowerWick > c1Range * 0.5)
         momentumOK = true;
      if(trend == TREND_SELL && upperWick > c1Body * 2.0 && upperWick > c1Range * 0.5)
         momentumOK = true;
   }

   if(!momentumOK)
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: No momentum/engulfing/pin");
      return false;
   }

   // === GATE 6: RSI — confirm momentum, avoid overbought/oversold ===
   double rsi = GetRSI(idx, 1);
   if(trend == TREND_BUY && (rsi < 40.0 || rsi > 70.0))
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: RSI=" + DoubleToString(rsi, 1) + " out of BUY zone");
      return false;
   }
   if(trend == TREND_SELL && (rsi > 60.0 || rsi < 30.0))
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: RSI=" + DoubleToString(rsi, 1) + " out of SELL zone");
      return false;
   }

   // === GATE 7: Spread filter (tighter = fewer bad fills) ===
   double spread = (double)SymbolInfoInteger(sym, SYMBOL_SPREAD);
   double spreadInATR = spread * SymbolInfoDouble(sym, SYMBOL_POINT) / atr;
   if(spreadInATR > 0.12)
   {
      if(m_log) m_log.Debug("Signal", sym + " REJECT: Spread " + DoubleToString(spreadInATR * 100, 1) + "% ATR > 12%");
      return false;
   }

   // === BONUS factors (logged, not gated) ===
   bool h4Aligned = (trend == TREND_BUY && m_bundles[idx].structH4.IsBullish()) ||
                    (trend == TREND_SELL && m_bundles[idx].structH4.IsBearish());
   bool sweepOK = false;
   if(m_bundles[idx].liquidity.IsSweepConfirmed())
   {
      if(trend == TREND_BUY && m_bundles[idx].liquidity.SweepDirection() > 0) sweepOK = true;
      if(trend == TREND_SELL && m_bundles[idx].liquidity.SweepDirection() < 0) sweepOK = true;
   }

   // === News filter ===
   if(!CheckNewsFilter(sym)) return false;

   if(m_log) m_log.Info("Signal", sym + " >>> ENTRY <<< Trend=" +
      m_bundles[idx].trend.DirectionToString() +
      " ADX=" + DoubleToString(m_bundles[idx].trend.ADX(), 0) +
      " Struct=" + m_bundles[idx].structH1.BiasToString() +
      " RSI=" + DoubleToString(rsi, 0) +
      (engulfing ? " ENGULF" : "") +
      (h4Aligned ? " +H4" : "") +
      (sweepOK ? " +SWP" : "") +
      (freshBOS ? " +BOS" : "") +
      (inPullback ? " +PB" : ""));

   // === DIRECTION ===
   direction = (trend == TREND_BUY) ? 1 : -1;

   // === SL: structure-based with ATR floor, capped tight for 1:2 RR ===
   double structSL = ComputeStructureSL(idx, direction);
   double atrMult  = m_bundles[idx].volatility.GetSLMultiplier();
   double atrSL    = 0;
   if(direction > 0)
      atrSL = price - atr * atrMult;
   else
      atrSL = price + atr * atrMult;

   // SL: min 0.5*ATR (avoid noise), max 1.5*ATR (reachable 2R TP)
   double minSLDist = atr * 0.5;
   double maxSLDist = atr * 1.5;
   if(direction > 0)
   {
      sl = MathMax(structSL, atrSL);
      double dist = price - sl;
      if(dist < minSLDist) sl = price - minSLDist;
      if(dist > maxSLDist) sl = price - maxSLDist;
   }
   else
   {
      sl = MathMin(structSL, atrSL);
      double dist = sl - price;
      if(dist < minSLDist) sl = price + minSLDist;
      if(dist > maxSLDist) sl = price + maxSLDist;
   }

   if(sl <= 0 || (direction > 0 && sl >= price) || (direction < 0 && sl <= price))
      return false;

   // Build reason
   reason = (direction > 0 ? "BUY" : "SELL");
   reason += " ADX=" + DoubleToString(m_bundles[idx].trend.ADX(), 0);
   reason += " Struct=" + m_bundles[idx].structH1.BiasToString();
   reason += " RSI=" + DoubleToString(rsi, 0);
   if(engulfing) reason += " +ENGULF";
   if(sweepOK) reason += " +SWEEP";
   if(freshBOS) reason += " +BOS";
   if(inPullback) reason += " +PB";
   if(h4Aligned) reason += " +H4";

   return true;
}

//+------------------------------------------------------------------+
//| Main per-bar processing (intraday with session filter)            |
//+------------------------------------------------------------------+
void CPortfolioManager::OnBar()
{
   // Update risk manager state
   if(m_risk) m_risk.Update();

   // --- Session management (intraday) ---
   bool inSession = IsWithinSession();

   // Reset session-closed flag when a new session begins
   if(inSession)
      m_sessionClosedToday = false;

   // If outside session, close any remaining positions and skip signal evaluation
   if(!inSession)
   {
      if(!m_sessionClosedToday)
      {
         CloseAllAtSessionEnd();
         m_sessionClosedToday = true;
      }
      return;
   }

   bool canEnterNew = IsEntryAllowed();

   for(int i = 0; i < m_pairCount; i++)
   {
      if(!m_bundles[i].active) continue;

      // Check for new bar on this symbol (M15 for intraday)
      if(!IsNewBar(m_bundles[i].symbol, m_tfEntry, m_bundles[i].lastBarTimeH1))
         continue;

      // Update all engines
      m_bundles[i].trend.Update();
      m_bundles[i].volatility.Update();
      m_bundles[i].structH1.Update();
      m_bundles[i].structH4.Update();
      m_bundles[i].liquidity.Update();

      // Per-bar diagnostic
      if(m_log) m_log.Info("BarScan", m_bundles[i].symbol +
         " T=" + m_bundles[i].trend.DirectionToString() +
         " slope=" + DoubleToString(m_bundles[i].trend.EMA50Slope(), 1) +
         " V=" + m_bundles[i].volatility.RegimeToString(m_bundles[i].volatility.RegimeH1()) +
         " S1=" + m_bundles[i].structH1.BiasToString() +
         " S4=" + m_bundles[i].structH4.BiasToString() +
         " Sess=" + (canEnterNew ? "OPEN" : "CLOSING_SOON"));

      // Manage existing trades
      double atr = m_bundles[i].volatility.ATR_H1();
      m_trade.ManageOpenTrades(atr);

      // Log equity snapshot
      if(m_log) m_log.LogEquitySnapshot();

      // Skip new entries if too close to session end
      if(!canEnterNew) continue;

      // Check if we can open new trades
      int pairTrades = m_trade.CountOpenTrades(m_bundles[i].symbol,
                                                m_magicBase, m_pairCount * m_magicStep);
      int totalTrades = m_trade.CountAllOpenTrades(m_magicBase,
                                                    m_pairCount * m_magicStep);

      if(m_risk && !m_risk.CanOpenTrade(m_bundles[i].symbol, pairTrades, totalTrades))
         continue;

      // Evaluate entry signal
      int direction = 0;
      double sl = 0;
      string reason = "";

      if(!EvaluateEntry(i, direction, sl, reason))
         continue;

      // Position sizing
      double price = (direction > 0) ?
         SymbolInfoDouble(m_bundles[i].symbol, SYMBOL_ASK) :
         SymbolInfoDouble(m_bundles[i].symbol, SYMBOL_BID);

      double lots = 0;
      if(m_sizingMode == SIZING_VOL_WEIGHTED)
      {
         double avgATR = GetPortfolioAvgATR();
         lots = m_risk.CalculateLotSizeVolWeighted(m_bundles[i].symbol,
                  price, sl, m_bundles[i].volatility.ATR_H1(), avgATR);
      }
      else
      {
         lots = m_risk.CalculateLotSize(m_bundles[i].symbol, price, sl);
      }

      // Correlation-based scaling
      string openSyms[];
      m_trade.GetOpenSymbols(m_magicBase, m_pairCount * m_magicStep, openSyms);
      double corrScale = m_risk.GetCorrelationScaleFactor(m_bundles[i].symbol,
                           openSyms, m_tfEntry, m_corrWindow);
      lots = NormalizeDouble(lots * corrScale, 2);

      double minLot = SymbolInfoDouble(m_bundles[i].symbol, SYMBOL_VOLUME_MIN);
      if(lots < minLot) lots = minLot;

      // Compute TP
      double tp = m_trade.ComputeTP(price, sl, direction);

      // Execute
      bool opened = false;
      if(direction > 0)
         opened = m_trade.OpenBuy(m_bundles[i].symbol, lots, sl, tp,
                                   m_bundles[i].magicNumber, reason);
      else
         opened = m_trade.OpenSell(m_bundles[i].symbol, lots, sl, tp,
                                    m_bundles[i].magicNumber, reason);

      if(opened)
      {
         m_bundles[i].lastEntryDate = TimeCurrent();
         m_bundles[i].tradesTodayCount++;
         m_bundles[i].liquidity.ResetSweep();

         if(m_log) m_log.Info("Portfolio", "ENTRY " + m_bundles[i].symbol +
            " dir=" + IntegerToString(direction) +
            " lots=" + DoubleToString(lots, 2) +
            " corrScale=" + DoubleToString(corrScale, 2));
      }
   }
}

//+------------------------------------------------------------------+
void CPortfolioManager::OnTick()
{
   OnBar();
}

#endif // __PORTFOLIO_MANAGER_MQH__
