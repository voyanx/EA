//+------------------------------------------------------------------+
//|                      RiskManager.mqh                              |
//|                     Sentinel FX Engine                            |
//|         Institutional risk management: dynamic position sizing,   |
//|         correlation-aware exposure, daily/overall drawdown stops,  |
//|         consecutive loss limiter, portfolio caps.                  |
//+------------------------------------------------------------------+
#ifndef __RISK_MANAGER_MQH__
#define __RISK_MANAGER_MQH__

#include "Logging.mqh"

//+------------------------------------------------------------------+
enum ENUM_SIZING_MODE
{
   SIZING_EQUAL_WEIGHT   = 0,
   SIZING_VOL_WEIGHTED   = 1
};

//+------------------------------------------------------------------+
//| CRiskManager                                                      |
//+------------------------------------------------------------------+
class CRiskManager
{
private:
   CLogger*          m_log;

   // Per-trade risk
   double            m_riskPercent;         // e.g. 0.5 – 1.0%
   ENUM_SIZING_MODE  m_sizingMode;

   // Portfolio caps
   int               m_maxTradesPerPair;
   int               m_maxTradesPortfolio;
   double            m_maxPortfolioRiskPct; // sum of open risk as % of balance

   // Drawdown stops
   double            m_dailyLossLimitPct;
   double            m_overallDDLimitPct;
   int               m_consecutiveLossLimit;
   int               m_pauseHoursAfterLosses;

   // Correlation
   double            m_corrThreshold;       // above this, scale down
   double            m_corrScaleDown;       // multiplier when correlated (e.g. 0.5)

   // State
   double            m_dayStartBalance;
   datetime          m_dayStartTime;
   double            m_peakBalance;
   int               m_consecutiveLosses;
   datetime          m_pauseUntil;
   bool              m_overallDDBreached;

   // Internal
   double            GetTickValue(string symbol);
   double            GetTickSize(string symbol);
   void              CheckDayRollover();

public:
                     CRiskManager();
                    ~CRiskManager();

   void              Init(double riskPercent, ENUM_SIZING_MODE mode,
                          int maxPerPair, int maxPortfolio,
                          double maxPortfolioRiskPct,
                          double dailyLossLimitPct, double overallDDLimitPct,
                          int consecutiveLossLimit, int pauseHours,
                          double corrThreshold, double corrScaleDown,
                          CLogger* logger);

   // Position sizing
   double            CalculateLotSize(string symbol, double entryPrice,
                                       double stopLoss);
   double            CalculateLotSizeVolWeighted(string symbol, double entryPrice,
                                                  double stopLoss, double symbolATR,
                                                  double portfolioATR);

   // Portfolio gating
   bool              CanOpenTrade(string symbol, int currentPairTrades,
                                   int currentPortfolioTrades);
   bool              IsDailyLimitHit();
   bool              IsOverallDDBreached()  const { return m_overallDDBreached; }
   bool              IsPaused()             const;

   // Correlation check
   double            ComputeCorrelation(string sym1, string sym2,
                                         ENUM_TIMEFRAMES tf, int window);
   double            GetCorrelationScaleFactor(string newSymbol,
                                                string &openSymbols[],
                                                ENUM_TIMEFRAMES tf, int window);

   // Event handlers
   void              OnTradeClose(double profit);
   void              OnNewDay();
   void              Update();

   // Getters
   double            RiskPercent()           const { return m_riskPercent; }
   double            DayStartBalance()       const { return m_dayStartBalance; }
   double            PeakBalance()           const { return m_peakBalance; }
   int               ConsecutiveLosses()     const { return m_consecutiveLosses; }
   int               MaxTradesPerPair()      const { return m_maxTradesPerPair; }
   int               MaxTradesPortfolio()    const { return m_maxTradesPortfolio; }

   // Manual reset for overall DD (requires operator intervention)
   void              ResetOverallDD();
};

//+------------------------------------------------------------------+
CRiskManager::CRiskManager()
   : m_riskPercent(0.75),
     m_sizingMode(SIZING_EQUAL_WEIGHT),
     m_maxTradesPerPair(2),
     m_maxTradesPortfolio(4),
     m_maxPortfolioRiskPct(3.0),
     m_dailyLossLimitPct(3.0),
     m_overallDDLimitPct(12.0),
     m_consecutiveLossLimit(5),
     m_pauseHoursAfterLosses(3),
     m_corrThreshold(0.75),
     m_corrScaleDown(0.5),
     m_dayStartBalance(0),
     m_dayStartTime(0),
     m_peakBalance(0),
     m_consecutiveLosses(0),
     m_pauseUntil(0),
     m_overallDDBreached(false),
     m_log(NULL)
{
}

CRiskManager::~CRiskManager() {}

//+------------------------------------------------------------------+
void CRiskManager::Init(double riskPercent, ENUM_SIZING_MODE mode,
                        int maxPerPair, int maxPortfolio,
                        double maxPortfolioRiskPct,
                        double dailyLossLimitPct, double overallDDLimitPct,
                        int consecutiveLossLimit, int pauseHours,
                        double corrThreshold, double corrScaleDown,
                        CLogger* logger)
{
   m_riskPercent           = riskPercent;
   m_sizingMode            = mode;
   m_maxTradesPerPair      = maxPerPair;
   m_maxTradesPortfolio    = maxPortfolio;
   m_maxPortfolioRiskPct   = maxPortfolioRiskPct;
   m_dailyLossLimitPct     = dailyLossLimitPct;
   m_overallDDLimitPct     = overallDDLimitPct;
   m_consecutiveLossLimit  = consecutiveLossLimit;
   m_pauseHoursAfterLosses = pauseHours;
   m_corrThreshold         = corrThreshold;
   m_corrScaleDown         = corrScaleDown;
   m_log                   = logger;

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   m_dayStartBalance = bal;
   m_peakBalance     = bal;
   m_dayStartTime    = TimeCurrent();
   m_consecutiveLosses = 0;
   m_pauseUntil      = 0;
   m_overallDDBreached = false;
}

//+------------------------------------------------------------------+
double CRiskManager::GetTickValue(string symbol)
{
   return SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
}

double CRiskManager::GetTickSize(string symbol)
{
   return SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
}

//+------------------------------------------------------------------+
//| Standard equal-weight position sizing                             |
//+------------------------------------------------------------------+
double CRiskManager::CalculateLotSize(string symbol, double entryPrice,
                                       double stopLoss)
{
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskAmt  = balance * (m_riskPercent / 100.0);

   double slDist   = MathAbs(entryPrice - stopLoss);
   double tickVal  = GetTickValue(symbol);
   double tickSize = GetTickSize(symbol);
   if(tickVal <= 0 || tickSize <= 0 || slDist <= 0) return 0;

   // slTicks = how many ticks fit in the SL distance
   // tickVal = $ profit/loss per tick per 1.0 lot
   // => riskPerLot = slTicks * tickVal
   double slTicks = slDist / tickSize;
   double lots    = riskAmt / (slTicks * tickVal);

   double minLot  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);

   if(lotStep > 0)
      lots = MathFloor(lots / lotStep) * lotStep;

   lots = MathMax(lots, minLot);
   lots = MathMin(lots, maxLot);

   if(m_log) m_log.Debug("RiskMgr", symbol +
      " LotCalc: risk$=" + DoubleToString(riskAmt, 2) +
      " slDist=" + DoubleToString(slDist, 6) +
      " slTicks=" + DoubleToString(slTicks, 1) +
      " tickVal=" + DoubleToString(tickVal, 6) +
      " lots=" + DoubleToString(lots, 2));

   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| Volatility-weighted sizing: allocate risk inversely to vol        |
//+------------------------------------------------------------------+
double CRiskManager::CalculateLotSizeVolWeighted(string symbol, double entryPrice,
                                                  double stopLoss, double symbolATR,
                                                  double portfolioATR)
{
   if(symbolATR <= 0 || portfolioATR <= 0)
      return CalculateLotSize(symbol, entryPrice, stopLoss);

   double volWeight = portfolioATR / symbolATR;
   volWeight = MathMin(volWeight, 2.0);
   volWeight = MathMax(volWeight, 0.25);

   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskAmt  = balance * (m_riskPercent / 100.0) * volWeight;

   double slDist   = MathAbs(entryPrice - stopLoss);
   double tickVal  = GetTickValue(symbol);
   double tickSize = GetTickSize(symbol);
   if(tickVal <= 0 || tickSize <= 0 || slDist <= 0) return 0;

   double slTicks = slDist / tickSize;
   double lots    = riskAmt / (slTicks * tickVal);

   double minLot  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);

   if(lotStep > 0)
      lots = MathFloor(lots / lotStep) * lotStep;

   lots = MathMax(lots, minLot);
   lots = MathMin(lots, maxLot);

   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
bool CRiskManager::CanOpenTrade(string symbol, int currentPairTrades,
                                 int currentPortfolioTrades)
{
   if(m_overallDDBreached)
   {
      if(m_log) m_log.Warn("RiskMgr", "Overall DD breached — trading disabled");
      return false;
   }

   if(IsPaused())
   {
      if(m_log) m_log.Info("RiskMgr", "Trading paused after consecutive losses");
      return false;
   }

   if(IsDailyLimitHit())
   {
      if(m_log) m_log.Warn("RiskMgr", "Daily loss limit reached");
      return false;
   }

   if(currentPairTrades >= m_maxTradesPerPair)
   {
      if(m_log) m_log.Debug("RiskMgr", symbol + " max trades per pair reached");
      return false;
   }

   if(currentPortfolioTrades >= m_maxTradesPortfolio)
   {
      if(m_log) m_log.Debug("RiskMgr", "Max portfolio trades reached");
      return false;
   }

   return true;
}

//+------------------------------------------------------------------+
bool CRiskManager::IsDailyLimitHit()
{
   CheckDayRollover();
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(m_dayStartBalance <= 0) return false;

   double dailyLoss = (m_dayStartBalance - balance) / m_dayStartBalance * 100.0;
   return (dailyLoss >= m_dailyLossLimitPct);
}

//+------------------------------------------------------------------+
bool CRiskManager::IsPaused() const
{
   if(m_pauseUntil == 0) return false;
   return (TimeCurrent() < m_pauseUntil);
}

//+------------------------------------------------------------------+
void CRiskManager::CheckDayRollover()
{
   MqlDateTime now, start;
   TimeCurrent(now);
   TimeToStruct(m_dayStartTime, start);

   if(now.day != start.day || now.mon != start.mon || now.year != start.year)
   {
      OnNewDay();
   }
}

//+------------------------------------------------------------------+
void CRiskManager::OnNewDay()
{
   m_dayStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   m_dayStartTime    = TimeCurrent();
   if(m_log) m_log.Info("RiskMgr", "New trading day — balance reset to " +
      DoubleToString(m_dayStartBalance, 2));
}

//+------------------------------------------------------------------+
void CRiskManager::OnTradeClose(double profit)
{
   if(profit < 0)
   {
      m_consecutiveLosses++;
      if(m_consecutiveLosses >= m_consecutiveLossLimit)
      {
         m_pauseUntil = TimeCurrent() + m_pauseHoursAfterLosses * 3600;
         if(m_log) m_log.Warn("RiskMgr", "Consecutive loss limit hit (" +
            IntegerToString(m_consecutiveLosses) + "). Paused until " +
            TimeToString(m_pauseUntil));
      }
   }
   else
   {
      m_consecutiveLosses = 0;
   }
}

//+------------------------------------------------------------------+
void CRiskManager::Update()
{
   CheckDayRollover();

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(balance > m_peakBalance) m_peakBalance = balance;

   // Overall drawdown check
   if(m_peakBalance > 0)
   {
      double dd = (m_peakBalance - balance) / m_peakBalance * 100.0;
      if(dd >= m_overallDDLimitPct && !m_overallDDBreached)
      {
         m_overallDDBreached = true;
         if(m_log) m_log.Error("RiskMgr",
            "OVERALL DRAWDOWN LIMIT BREACHED (" + DoubleToString(dd, 2) +
            "%). EA DISABLED. Manual reset required.");
      }
   }
}

//+------------------------------------------------------------------+
//| Pearson correlation between two symbols' returns                   |
//+------------------------------------------------------------------+
double CRiskManager::ComputeCorrelation(string sym1, string sym2,
                                         ENUM_TIMEFRAMES tf, int window)
{
   double close1[], close2[];
   ArraySetAsSeries(close1, true);
   ArraySetAsSeries(close2, true);

   int need = window + 1;
   if(CopyClose(sym1, tf, 1, need, close1) < need) return 0;
   if(CopyClose(sym2, tf, 1, need, close2) < need) return 0;

   // Compute returns
   double ret1[], ret2[];
   ArrayResize(ret1, window);
   ArrayResize(ret2, window);

   for(int i = 0; i < window; i++)
   {
      ret1[i] = (close1[i] > 0 && close1[i+1] > 0) ?
                (close1[i] - close1[i+1]) / close1[i+1] : 0;
      ret2[i] = (close2[i] > 0 && close2[i+1] > 0) ?
                (close2[i] - close2[i+1]) / close2[i+1] : 0;
   }

   // Mean
   double mean1 = 0, mean2 = 0;
   for(int i = 0; i < window; i++) { mean1 += ret1[i]; mean2 += ret2[i]; }
   mean1 /= window;
   mean2 /= window;

   // Pearson
   double cov = 0, var1 = 0, var2 = 0;
   for(int i = 0; i < window; i++)
   {
      double d1 = ret1[i] - mean1;
      double d2 = ret2[i] - mean2;
      cov  += d1 * d2;
      var1 += d1 * d1;
      var2 += d2 * d2;
   }

   double denom = MathSqrt(var1 * var2);
   if(denom <= 0) return 0;

   return cov / denom;
}

//+------------------------------------------------------------------+
//| Returns scale factor [corrScaleDown..1.0] based on max correlation|
//| between new symbol and all currently open positions.              |
//+------------------------------------------------------------------+
double CRiskManager::GetCorrelationScaleFactor(string newSymbol,
                                                string &openSymbols[],
                                                ENUM_TIMEFRAMES tf, int window)
{
   int count = ArraySize(openSymbols);
   if(count == 0) return 1.0;

   double maxCorr = 0;
   for(int i = 0; i < count; i++)
   {
      if(openSymbols[i] == newSymbol) continue;
      double corr = MathAbs(ComputeCorrelation(newSymbol, openSymbols[i], tf, window));
      if(corr > maxCorr) maxCorr = corr;
   }

   if(maxCorr > m_corrThreshold)
   {
      if(m_log) m_log.Info("RiskMgr", newSymbol + " high correlation (" +
         DoubleToString(maxCorr, 2) + ") — scaling position by " +
         DoubleToString(m_corrScaleDown, 2));
      return m_corrScaleDown;
   }

   return 1.0;
}

//+------------------------------------------------------------------+
void CRiskManager::ResetOverallDD()
{
   m_overallDDBreached = false;
   m_peakBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(m_log) m_log.Warn("RiskMgr", "Overall DD reset manually. Peak=" +
      DoubleToString(m_peakBalance, 2));
}

#endif // __RISK_MANAGER_MQH__
