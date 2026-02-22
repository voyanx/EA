//+------------------------------------------------------------------+
//|                    VolatilityEngine.mqh                           |
//|                     Sentinel FX Engine                            |
//|         Deterministic volatility regime classification.           |
//|         ATR(14) vs SMA(ATR,30) thresholds → Compression /        |
//|         Expansion / Exhaustion. Adaptive SL multipliers.          |
//|         Intraday: Primary=M15, Secondary=H1.                     |
//+------------------------------------------------------------------+
#ifndef __VOLATILITY_ENGINE_MQH__
#define __VOLATILITY_ENGINE_MQH__

#include "Logging.mqh"

//+------------------------------------------------------------------+
enum ENUM_VOL_REGIME
{
   VOL_COMPRESSION = 0,   // Low vol — no entries
   VOL_EXPANSION   = 1,   // Healthy vol — allow entries
   VOL_EXHAUSTION  = 2,   // Blow-off vol — caution / no new entries
   VOL_UNKNOWN     = 3
};

//+------------------------------------------------------------------+
//| CVolatilityEngine                                                 |
//|  Classifies current volatility regime on the requested timeframe. |
//|  alpha1 < alpha2 < alpha3 define compression / expansion /        |
//|  exhaustion bands around ATR_MA.                                  |
//+------------------------------------------------------------------+
class CVolatilityEngine
{
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tfPrimary;     // M15 — primary regime TF (intraday)
   ENUM_TIMEFRAMES   m_tfSecondary;   // H1 — confirmation TF (intraday)
   int               m_atrPeriod;
   int               m_atrMAPeriod;

   double            m_alpha1;        // compression threshold
   double            m_alpha2;        // expansion threshold
   double            m_alpha3;        // exhaustion threshold
   double            m_rangeSpikeMultiplier;

   int               m_hATR_H1;
   int               m_hATR_H4;

   ENUM_VOL_REGIME   m_regimeH1;
   ENUM_VOL_REGIME   m_regimeH4;
   double            m_atrH1;
   double            m_atrH4;
   double            m_atrMA_H1;
   double            m_atrMA_H4;

   CLogger*          m_log;

   double            ComputeATR_MA(int atrHandle, int maPeriod, int shift = 1);
   bool              DetectRangeSpike(ENUM_TIMEFRAMES tf);
   ENUM_VOL_REGIME   ClassifyRegime(double atr, double atrMA, bool rangeSpike);

public:
                     CVolatilityEngine();
                    ~CVolatilityEngine();

   bool              Init(string symbol, int atrPeriod, int atrMAPeriod,
                          double alpha1, double alpha2, double alpha3,
                          double rangeSpikeMultiplier,
                          ENUM_TIMEFRAMES tfPrimary, ENUM_TIMEFRAMES tfSecondary,
                          CLogger* logger);
   void              Deinit();
   void              Update();

   ENUM_VOL_REGIME   RegimeH1()    const { return m_regimeH1; }
   ENUM_VOL_REGIME   RegimeH4()    const { return m_regimeH4; }
   double            ATR_H1()      const { return m_atrH1; }
   double            ATR_H4()      const { return m_atrH4; }
   double            ATR_MA_H1()   const { return m_atrMA_H1; }
   double            ATR_MA_H4()   const { return m_atrMA_H4; }

   bool              IsExpansion()  const { return (m_regimeH1 == VOL_EXPANSION); }

   // Adaptive SL multiplier based on current regime
   double            GetSLMultiplier() const;

   string            RegimeToString(ENUM_VOL_REGIME r) const;
};

//+------------------------------------------------------------------+
CVolatilityEngine::CVolatilityEngine()
   : m_hATR_H1(INVALID_HANDLE),
     m_hATR_H4(INVALID_HANDLE),
     m_regimeH1(VOL_UNKNOWN),
     m_regimeH4(VOL_UNKNOWN),
     m_atrH1(0), m_atrH4(0),
     m_atrMA_H1(0), m_atrMA_H4(0),
     m_log(NULL)
{
}

CVolatilityEngine::~CVolatilityEngine() { Deinit(); }

//+------------------------------------------------------------------+
bool CVolatilityEngine::Init(string symbol, int atrPeriod, int atrMAPeriod,
                             double alpha1, double alpha2, double alpha3,
                             double rangeSpikeMultiplier,
                             ENUM_TIMEFRAMES tfPrimary, ENUM_TIMEFRAMES tfSecondary,
                             CLogger* logger)
{
   m_symbol      = symbol;
   m_atrPeriod   = atrPeriod;
   m_atrMAPeriod = atrMAPeriod;
   m_alpha1      = alpha1;
   m_alpha2      = alpha2;
   m_alpha3      = alpha3;
   m_rangeSpikeMultiplier = rangeSpikeMultiplier;
   m_tfPrimary   = tfPrimary;
   m_tfSecondary = tfSecondary;
   m_log         = logger;

   m_hATR_H1 = iATR(m_symbol, m_tfPrimary,   m_atrPeriod);
   m_hATR_H4 = iATR(m_symbol, m_tfSecondary, m_atrPeriod);

   if(m_hATR_H1 == INVALID_HANDLE || m_hATR_H4 == INVALID_HANDLE)
   {
      if(m_log) m_log.Error("VolEngine", "Failed to create ATR handles for " + m_symbol);
      return false;
   }
   return true;
}

//+------------------------------------------------------------------+
void CVolatilityEngine::Deinit()
{
   if(m_hATR_H1 != INVALID_HANDLE) { IndicatorRelease(m_hATR_H1); m_hATR_H1 = INVALID_HANDLE; }
   if(m_hATR_H4 != INVALID_HANDLE) { IndicatorRelease(m_hATR_H4); m_hATR_H4 = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
//| ComputeATR_MA: SMA of last N ATR values (manual — no extra handle)|
//+------------------------------------------------------------------+
double CVolatilityEngine::ComputeATR_MA(int atrHandle, int maPeriod, int shift)
{
   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(atrHandle, 0, shift, maPeriod, atrBuf) < maPeriod)
      return 0;

   double sum = 0;
   for(int i = 0; i < maPeriod; i++)
      sum += atrBuf[i];
   return sum / maPeriod;
}

//+------------------------------------------------------------------+
//| DetectRangeSpike: current bar range >> previous ATR                |
//+------------------------------------------------------------------+
bool CVolatilityEngine::DetectRangeSpike(ENUM_TIMEFRAMES tf)
{
   double high[], low[];
   ArraySetAsSeries(high, true);
   ArraySetAsSeries(low,  true);
   if(CopyHigh(m_symbol, tf, 0, 2, high) < 2) return false;
   if(CopyLow(m_symbol, tf, 0, 2, low)   < 2) return false;

   double currentRange = high[0] - low[0];
   double prevRange    = high[1] - low[1];
   if(prevRange <= 0) return false;

   // Also compare to recent ATR
   int hATR = (tf == m_tfPrimary) ? m_hATR_H1 : m_hATR_H4;
   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(hATR, 0, 1, 1, atrBuf) < 1) return false;

   return (currentRange > m_rangeSpikeMultiplier * atrBuf[0]);
}

//+------------------------------------------------------------------+
ENUM_VOL_REGIME CVolatilityEngine::ClassifyRegime(double atr, double atrMA,
                                                   bool rangeSpike)
{
   if(atrMA <= 0) return VOL_UNKNOWN;

   double ratio = atr / atrMA;

   if(ratio > m_alpha3 && rangeSpike)
      return VOL_EXHAUSTION;
   if(ratio >= m_alpha2)
      return VOL_EXPANSION;
   if(ratio < m_alpha1)
      return VOL_COMPRESSION;

   // Between alpha1 and alpha2 — normal volatility, allow trading
   return VOL_EXPANSION;
}

//+------------------------------------------------------------------+
void CVolatilityEngine::Update()
{
   // H1
   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(m_hATR_H1, 0, 1, 1, atrBuf) >= 1)
      m_atrH1 = atrBuf[0];
   m_atrMA_H1 = ComputeATR_MA(m_hATR_H1, m_atrMAPeriod, 1);

   bool spikeH1 = DetectRangeSpike(m_tfPrimary);
   m_regimeH1 = ClassifyRegime(m_atrH1, m_atrMA_H1, spikeH1);

   // H4
   if(CopyBuffer(m_hATR_H4, 0, 1, 1, atrBuf) >= 1)
      m_atrH4 = atrBuf[0];
   m_atrMA_H4 = ComputeATR_MA(m_hATR_H4, m_atrMAPeriod, 1);

   bool spikeH4 = DetectRangeSpike(m_tfSecondary);
   m_regimeH4 = ClassifyRegime(m_atrH4, m_atrMA_H4, spikeH4);

   if(m_log)
      m_log.Trace("VolEngine", m_symbol +
         " H1=" + RegimeToString(m_regimeH1) +
         " ATR=" + DoubleToString(m_atrH1, 6) +
         " MA=" + DoubleToString(m_atrMA_H1, 6) +
         " | H4=" + RegimeToString(m_regimeH4));
}

//+------------------------------------------------------------------+
double CVolatilityEngine::GetSLMultiplier() const
{
   switch(m_regimeH1)
   {
      case VOL_COMPRESSION: return 1.0;   // tight for intraday
      case VOL_EXPANSION:   return 1.0;   // 1.0 ATR — avoid premature noise stops
      case VOL_EXHAUSTION:  return 1.2;   // slightly wider in blow-offs
      default:              return 1.0;
   }
}

//+------------------------------------------------------------------+
string CVolatilityEngine::RegimeToString(ENUM_VOL_REGIME r) const
{
   switch(r)
   {
      case VOL_COMPRESSION: return "COMPRESSION";
      case VOL_EXPANSION:   return "EXPANSION";
      case VOL_EXHAUSTION:  return "EXHAUSTION";
      default:              return "UNKNOWN";
   }
}

#endif // __VOLATILITY_ENGINE_MQH__
