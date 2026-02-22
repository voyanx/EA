//+------------------------------------------------------------------+
//|                   LiquidityEngine.mqh                             |
//|                     Sentinel FX Engine                            |
//|         Liquidity sweep detection: identifies wicks beyond        |
//|         structure (equal highs/lows), range spikes, and           |
//|         confirmation via rejection or BOS within N bars.          |
//+------------------------------------------------------------------+
#ifndef __LIQUIDITY_ENGINE_MQH__
#define __LIQUIDITY_ENGINE_MQH__

#include "Logging.mqh"
#include "StructureEngine.mqh"
#include "VolatilityEngine.mqh"

//+------------------------------------------------------------------+
enum ENUM_SWEEP_STATE
{
   SWEEP_NONE        = 0,
   SWEEP_CANDIDATE   = 1,   // wick detected, awaiting confirmation
   SWEEP_CONFIRMED   = 2,   // rejection or BOS confirmed
   SWEEP_EXPIRED     = 3    // confirmation window elapsed
};

//+------------------------------------------------------------------+
struct SweepEvent
{
   ENUM_SWEEP_STATE  state;
   int               direction;       // +1 = bullish sweep (below lows), -1 = bearish sweep (above highs)
   double            sweepLevel;      // the structural level that was swept
   double            wickExtreme;     // wick extreme price
   datetime          sweepTime;
   int               sweepBar;
   int               confirmBarsLeft; // countdown
};

//+------------------------------------------------------------------+
//| CLiquidityEngine                                                  |
//|  Identifies liquidity sweeps and validates them with structure    |
//|  confirmation.                                                    |
//+------------------------------------------------------------------+
class CLiquidityEngine
{
private:
   string              m_symbol;
   ENUM_TIMEFRAMES     m_tf;
   double              m_wickThreshold;       // min wick as fraction of ATR
   double              m_rangeMultiplier;     // bar range vs ATR spike threshold
   double              m_equalLevelTolerance; // % of ATR for "equal" highs/lows
   int                 m_confirmWindow;       // max bars for confirmation
   CLogger*            m_log;

   SweepEvent          m_currentSweep;
   bool                m_sweepReady;          // confirmed sweep available for entry

   CStructureEngine*   m_structure;
   CVolatilityEngine*  m_volatility;

   bool              DetectBullishSweep(const double &high[], const double &low[],
                                         const double &close[], const double &open[],
                                         double atr);
   bool              DetectBearishSweep(const double &high[], const double &low[],
                                         const double &close[], const double &open[],
                                         double atr);
   bool              DetectEqualHighs(const double &high[], double atr);
   bool              DetectEqualLows(const double &low[], double atr);
   bool              ConfirmBullishSweep(const double &high[], const double &low[],
                                          const double &close[], const double &open[]);
   bool              ConfirmBearishSweep(const double &high[], const double &low[],
                                          const double &close[], const double &open[]);

public:
                     CLiquidityEngine();
                    ~CLiquidityEngine();

   bool              Init(string symbol, ENUM_TIMEFRAMES tf,
                          double wickThreshold, double rangeMultiplier,
                          double equalLevelTolerance, int confirmWindow,
                          CStructureEngine* structure,
                          CVolatilityEngine* volatility,
                          CLogger* logger);
   void              Deinit();
   void              Update();

   bool              IsSweepConfirmed()  const { return m_sweepReady; }
   int               SweepDirection()    const { return m_currentSweep.direction; }
   double            SweepLevel()        const { return m_currentSweep.sweepLevel; }
   ENUM_SWEEP_STATE  SweepState()        const { return m_currentSweep.state; }

   void              ResetSweep();
   string            SweepStateToString() const;
};

//+------------------------------------------------------------------+
CLiquidityEngine::CLiquidityEngine()
   : m_wickThreshold(0.5),
     m_rangeMultiplier(1.5),
     m_equalLevelTolerance(0.1),
     m_confirmWindow(5),
     m_sweepReady(false),
     m_structure(NULL),
     m_volatility(NULL),
     m_log(NULL)
{
   ZeroMemory(m_currentSweep);
}

CLiquidityEngine::~CLiquidityEngine() { Deinit(); }

//+------------------------------------------------------------------+
bool CLiquidityEngine::Init(string symbol, ENUM_TIMEFRAMES tf,
                            double wickThreshold, double rangeMultiplier,
                            double equalLevelTolerance, int confirmWindow,
                            CStructureEngine* structure,
                            CVolatilityEngine* volatility,
                            CLogger* logger)
{
   m_symbol              = symbol;
   m_tf                  = tf;
   m_wickThreshold       = wickThreshold;
   m_rangeMultiplier     = rangeMultiplier;
   m_equalLevelTolerance = equalLevelTolerance;
   m_confirmWindow       = confirmWindow;
   m_structure           = structure;
   m_volatility          = volatility;
   m_log                 = logger;

   ZeroMemory(m_currentSweep);
   m_sweepReady = false;
   return true;
}

//+------------------------------------------------------------------+
void CLiquidityEngine::Deinit()
{
   ZeroMemory(m_currentSweep);
   m_sweepReady = false;
}

//+------------------------------------------------------------------+
void CLiquidityEngine::ResetSweep()
{
   ZeroMemory(m_currentSweep);
   m_sweepReady = false;
}

//+------------------------------------------------------------------+
//| Bullish sweep: wick below last swing low then close back above   |
//+------------------------------------------------------------------+
bool CLiquidityEngine::DetectBullishSweep(const double &high[], const double &low[],
                                           const double &close[], const double &open[],
                                           double atr)
{
   if(m_structure == NULL) return false;
   double swingLow = m_structure.LastSwingLow();
   if(swingLow <= 0) return false;

   // Bar 1 (last completed): wick below swing low
   double lowerWick = MathMin(open[1], close[1]) - low[1];
   bool wickBeyond  = (low[1] < swingLow) &&
                      (lowerWick >= m_wickThreshold * atr);

   // Range spike check
   double barRange = high[1] - low[1];
   bool rangeSpike = (atr > 0) && (barRange / atr > m_rangeMultiplier);

   // Equal lows pattern (optional additional trigger)
   bool eqLows = DetectEqualLows(low, atr);

   return (wickBeyond || (eqLows && low[1] <= swingLow)) && (wickBeyond || rangeSpike);
}

//+------------------------------------------------------------------+
bool CLiquidityEngine::DetectBearishSweep(const double &high[], const double &low[],
                                           const double &close[], const double &open[],
                                           double atr)
{
   if(m_structure == NULL) return false;
   double swingHigh = m_structure.LastSwingHigh();
   if(swingHigh <= 0) return false;

   double upperWick = high[1] - MathMax(open[1], close[1]);
   bool wickBeyond  = (high[1] > swingHigh) &&
                      (upperWick >= m_wickThreshold * atr);

   double barRange = high[1] - low[1];
   bool rangeSpike = (atr > 0) && (barRange / atr > m_rangeMultiplier);

   bool eqHighs = DetectEqualHighs(high, atr);

   return (wickBeyond || (eqHighs && high[1] >= swingHigh)) && (wickBeyond || rangeSpike);
}

//+------------------------------------------------------------------+
//| Equal highs: last 2 swing highs within tolerance                  |
//+------------------------------------------------------------------+
bool CLiquidityEngine::DetectEqualHighs(const double &high[], double atr)
{
   if(m_structure == NULL || m_structure.SwingHighCount() < 2) return false;

   double lastSH = m_structure.LastSwingHigh();
   double prevSH = m_structure.PrevSwingHigh();
   double tol    = m_equalLevelTolerance * atr;

   return (MathAbs(lastSH - prevSH) <= tol);
}

bool CLiquidityEngine::DetectEqualLows(const double &low[], double atr)
{
   if(m_structure == NULL || m_structure.SwingLowCount() < 2) return false;

   double lastSL = m_structure.LastSwingLow();
   double prevSL = m_structure.PrevSwingLow();
   double tol    = m_equalLevelTolerance * atr;

   return (MathAbs(lastSL - prevSL) <= tol);
}

//+------------------------------------------------------------------+
//| Bullish confirmation: rejection candle or bullish BOS              |
//+------------------------------------------------------------------+
bool CLiquidityEngine::ConfirmBullishSweep(const double &high[], const double &low[],
                                            const double &close[], const double &open[])
{
   // Rejection: close above open (bullish) and body > 50% of range
   double body  = close[1] - open[1];
   double range = high[1] - low[1];
   if(range > 0 && body > 0 && body / range > 0.5)
      return true;

   // BOS via structure engine
   if(m_structure != NULL && m_structure.BOSFlag() && m_structure.BOSDirection() > 0)
      return true;

   return false;
}

bool CLiquidityEngine::ConfirmBearishSweep(const double &high[], const double &low[],
                                            const double &close[], const double &open[])
{
   double body  = open[1] - close[1];
   double range = high[1] - low[1];
   if(range > 0 && body > 0 && body / range > 0.5)
      return true;

   if(m_structure != NULL && m_structure.BOSFlag() && m_structure.BOSDirection() < 0)
      return true;

   return false;
}

//+------------------------------------------------------------------+
void CLiquidityEngine::Update()
{
   double high[], low[], close[], open[];
   ArraySetAsSeries(high,  true);
   ArraySetAsSeries(low,   true);
   ArraySetAsSeries(close, true);
   ArraySetAsSeries(open,  true);

   int need = m_confirmWindow + 5;
   if(CopyHigh(m_symbol, m_tf, 0, need, high)    < need) return;
   if(CopyLow(m_symbol, m_tf, 0, need, low)      < need) return;
   if(CopyClose(m_symbol, m_tf, 0, need, close)  < need) return;
   if(CopyOpen(m_symbol, m_tf, 0, need, open)    < need) return;

   double atr = (m_volatility != NULL) ? m_volatility.ATR_H1() : 0;
   if(atr <= 0) return;

   // If we have a pending candidate, check confirmation countdown
   if(m_currentSweep.state == SWEEP_CANDIDATE)
   {
      m_currentSweep.confirmBarsLeft--;

      bool confirmed = false;
      if(m_currentSweep.direction > 0)
         confirmed = ConfirmBullishSweep(high, low, close, open);
      else
         confirmed = ConfirmBearishSweep(high, low, close, open);

      if(confirmed)
      {
         m_currentSweep.state = SWEEP_CONFIRMED;
         m_sweepReady = true;
         if(m_log) m_log.Info("LiqEngine", m_symbol + " SWEEP CONFIRMED dir=" +
            IntegerToString(m_currentSweep.direction) +
            " level=" + DoubleToString(m_currentSweep.sweepLevel, 5));
         return;
      }

      if(m_currentSweep.confirmBarsLeft <= 0)
      {
         m_currentSweep.state = SWEEP_EXPIRED;
         m_sweepReady = false;
         if(m_log) m_log.Debug("LiqEngine", m_symbol + " sweep candidate expired");
         return;
      }
      return;
   }

   // No active candidate — scan for new sweep
   m_sweepReady = false;

   if(DetectBullishSweep(high, low, close, open, atr))
   {
      m_currentSweep.state           = SWEEP_CANDIDATE;
      m_currentSweep.direction       = 1;
      m_currentSweep.sweepLevel      = m_structure.LastSwingLow();
      m_currentSweep.wickExtreme     = low[1];
      m_currentSweep.sweepTime       = TimeCurrent();
      m_currentSweep.confirmBarsLeft = m_confirmWindow;

      if(m_log) m_log.Debug("LiqEngine", m_symbol + " bullish sweep candidate at " +
         DoubleToString(m_currentSweep.sweepLevel, 5));

      // Immediate confirmation check
      if(ConfirmBullishSweep(high, low, close, open))
      {
         m_currentSweep.state = SWEEP_CONFIRMED;
         m_sweepReady = true;
         if(m_log) m_log.Info("LiqEngine", m_symbol + " SWEEP CONFIRMED (immediate) dir=BUY");
      }
   }
   else if(DetectBearishSweep(high, low, close, open, atr))
   {
      m_currentSweep.state           = SWEEP_CANDIDATE;
      m_currentSweep.direction       = -1;
      m_currentSweep.sweepLevel      = m_structure.LastSwingHigh();
      m_currentSweep.wickExtreme     = high[1];
      m_currentSweep.sweepTime       = TimeCurrent();
      m_currentSweep.confirmBarsLeft = m_confirmWindow;

      if(m_log) m_log.Debug("LiqEngine", m_symbol + " bearish sweep candidate at " +
         DoubleToString(m_currentSweep.sweepLevel, 5));

      if(ConfirmBearishSweep(high, low, close, open))
      {
         m_currentSweep.state = SWEEP_CONFIRMED;
         m_sweepReady = true;
         if(m_log) m_log.Info("LiqEngine", m_symbol + " SWEEP CONFIRMED (immediate) dir=SELL");
      }
   }
}

//+------------------------------------------------------------------+
string CLiquidityEngine::SweepStateToString() const
{
   switch(m_currentSweep.state)
   {
      case SWEEP_NONE:      return "NONE";
      case SWEEP_CANDIDATE: return "CANDIDATE";
      case SWEEP_CONFIRMED: return "CONFIRMED";
      case SWEEP_EXPIRED:   return "EXPIRED";
      default:              return "UNKNOWN";
   }
}

#endif // __LIQUIDITY_ENGINE_MQH__
