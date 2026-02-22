//+------------------------------------------------------------------+
//|                      TrendEngine.mqh                              |
//|                     Sentinel FX Engine                            |
//|         HTF macro trend via EMA200 + EMA50 momentum filter.       |
//|         Slope-based directional confidence with flat filter.       |
//+------------------------------------------------------------------+
#ifndef __TREND_ENGINE_MQH__
#define __TREND_ENGINE_MQH__

#include "Logging.mqh"

//+------------------------------------------------------------------+
enum ENUM_TREND_DIRECTION
{
   TREND_BUY      = 1,
   TREND_SELL     = -1,
   TREND_FLAT     = 0,
   TREND_UNKNOWN  = -99
};

//+------------------------------------------------------------------+
//| CTrendEngine                                                      |
//|  H1 macro trend via EMA200 + EMA50 + ADX trend strength.         |
//|  Slope-based directional confidence with flat filter.              |
//+------------------------------------------------------------------+
class CTrendEngine
{
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   int               m_ema200Period;
   int               m_ema50Period;
   int               m_slopeWindow;
   double            m_slopeThreshold;
   double            m_flatThreshold;

   int               m_hEMA200;
   int               m_hEMA50;
   int               m_hADX;

   ENUM_TREND_DIRECTION m_direction;
   double            m_ema200Val;
   double            m_ema50Val;
   double            m_ema50Slope;
   double            m_price;
   double            m_adxVal;
   double            m_diPlus;
   double            m_diMinus;

   CLogger*          m_log;

public:
                     CTrendEngine();
                    ~CTrendEngine();

   bool              Init(string symbol, ENUM_TIMEFRAMES tf,
                          int ema200Period, int ema50Period,
                          int slopeWindow, double slopeThreshold,
                          double flatThreshold, CLogger* logger);
   void              Deinit();
   void              Update();

   ENUM_TREND_DIRECTION Direction() const { return m_direction; }
   double            EMA200()       const { return m_ema200Val; }
   double            EMA50()        const { return m_ema50Val; }
   double            EMA50Slope()   const { return m_ema50Slope; }
   double            Price()        const { return m_price; }
   double            ADX()          const { return m_adxVal; }
   double            DIPlus()       const { return m_diPlus; }
   double            DIMinus()      const { return m_diMinus; }
   bool              IsStrongTrend() const { return m_adxVal >= 25.0; }

   bool              IsBullish()    const { return m_direction == TREND_BUY; }
   bool              IsBearish()    const { return m_direction == TREND_SELL; }
   bool              IsFlat()       const { return m_direction == TREND_FLAT; }

   string            DirectionToString() const;
};

//+------------------------------------------------------------------+
CTrendEngine::CTrendEngine()
   : m_hEMA200(INVALID_HANDLE),
     m_hEMA50(INVALID_HANDLE),
     m_hADX(INVALID_HANDLE),
     m_direction(TREND_UNKNOWN),
     m_ema200Val(0), m_ema50Val(0), m_ema50Slope(0), m_price(0),
     m_adxVal(0), m_diPlus(0), m_diMinus(0),
     m_log(NULL)
{
}

CTrendEngine::~CTrendEngine() { Deinit(); }

//+------------------------------------------------------------------+
bool CTrendEngine::Init(string symbol, ENUM_TIMEFRAMES tf,
                        int ema200Period, int ema50Period,
                        int slopeWindow, double slopeThreshold,
                        double flatThreshold, CLogger* logger)
{
   m_symbol         = symbol;
   m_tf             = tf;
   m_ema200Period   = ema200Period;
   m_ema50Period    = ema50Period;
   m_slopeWindow    = slopeWindow;
   m_slopeThreshold = slopeThreshold;
   m_flatThreshold  = flatThreshold;
   m_log            = logger;

   m_hEMA200 = iMA(m_symbol, m_tf, m_ema200Period, 0, MODE_EMA, PRICE_CLOSE);
   m_hEMA50  = iMA(m_symbol, m_tf, m_ema50Period,  0, MODE_EMA, PRICE_CLOSE);
   m_hADX    = iADX(m_symbol, m_tf, 14);

   if(m_hEMA200 == INVALID_HANDLE || m_hEMA50 == INVALID_HANDLE || m_hADX == INVALID_HANDLE)
   {
      if(m_log) m_log.Error("TrendEngine", "Failed indicator handles for " + m_symbol);
      return false;
   }
   return true;
}

//+------------------------------------------------------------------+
void CTrendEngine::Deinit()
{
   if(m_hEMA200 != INVALID_HANDLE) { IndicatorRelease(m_hEMA200); m_hEMA200 = INVALID_HANDLE; }
   if(m_hEMA50  != INVALID_HANDLE) { IndicatorRelease(m_hEMA50);  m_hEMA50  = INVALID_HANDLE; }
   if(m_hADX    != INVALID_HANDLE) { IndicatorRelease(m_hADX);    m_hADX    = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
void CTrendEngine::Update()
{
   double ema200Buf[], ema50Buf[];
   ArraySetAsSeries(ema200Buf, true);
   ArraySetAsSeries(ema50Buf,  true);

   int need = m_slopeWindow + 2;
   if(CopyBuffer(m_hEMA200, 0, 1, 1, ema200Buf) < 1) return;
   if(CopyBuffer(m_hEMA50,  0, 1, need, ema50Buf) < need) return;

   m_ema200Val = ema200Buf[0];
   m_ema50Val  = ema50Buf[0];

   // ADX + DI (buffer 0=ADX, 1=DI+, 2=DI-)
   double adxBuf[], dipBuf[], dimBuf[];
   ArraySetAsSeries(adxBuf, true);
   ArraySetAsSeries(dipBuf, true);
   ArraySetAsSeries(dimBuf, true);
   if(CopyBuffer(m_hADX, 0, 1, 1, adxBuf) >= 1) m_adxVal = adxBuf[0];
   if(CopyBuffer(m_hADX, 1, 1, 1, dipBuf) >= 1) m_diPlus = dipBuf[0];
   if(CopyBuffer(m_hADX, 2, 1, 1, dimBuf) >= 1) m_diMinus = dimBuf[0];

   // Slope = normalised change over slopeWindow bars (in points / bar)
   double ema50Old = ema50Buf[m_slopeWindow];
   double point    = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
   if(point > 0)
      m_ema50Slope = (m_ema50Val - ema50Old) / (m_slopeWindow * point);
   else
      m_ema50Slope = 0;

   // Current close (shift 1 — last completed bar)
   double close[];
   ArraySetAsSeries(close, true);
   if(CopyClose(m_symbol, m_tf, 1, 1, close) < 1) return;
   m_price = close[0];

   // Classification: EMA alignment + slope + ADX confirmation
   if(MathAbs(m_ema50Slope) < m_flatThreshold || m_adxVal < 15.0)
   {
      m_direction = TREND_FLAT;
   }
   else if(m_price > m_ema200Val && m_ema50Val > m_ema200Val &&
           m_ema50Slope > m_slopeThreshold && m_diPlus > m_diMinus)
   {
      m_direction = TREND_BUY;
   }
   else if(m_price < m_ema200Val && m_ema50Val < m_ema200Val &&
           m_ema50Slope < -m_slopeThreshold && m_diMinus > m_diPlus)
   {
      m_direction = TREND_SELL;
   }
   else
   {
      m_direction = TREND_FLAT;
   }

   if(m_log)
      m_log.Trace("TrendEngine", m_symbol + " " + DirectionToString() +
         " P=" + DoubleToString(m_price, 5) +
         " EMA200=" + DoubleToString(m_ema200Val, 5) +
         " EMA50=" + DoubleToString(m_ema50Val, 5) +
         " slope=" + DoubleToString(m_ema50Slope, 2) +
         " ADX=" + DoubleToString(m_adxVal, 1) +
         " DI+=" + DoubleToString(m_diPlus, 1) +
         " DI-=" + DoubleToString(m_diMinus, 1));
}

//+------------------------------------------------------------------+
string CTrendEngine::DirectionToString() const
{
   switch(m_direction)
   {
      case TREND_BUY:     return "BUY";
      case TREND_SELL:    return "SELL";
      case TREND_FLAT:    return "FLAT";
      default:            return "UNKNOWN";
   }
}

#endif // __TREND_ENGINE_MQH__
