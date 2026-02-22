//+------------------------------------------------------------------+
//|                    StructureEngine.mqh                             |
//|                     Sentinel FX Engine                            |
//|         Market structure analysis via pivot/fractal detection.     |
//|         Maintains HH/HL/LH/LL state machine, BOS detection,      |
//|         and swing-level tracking for SL placement.                 |
//+------------------------------------------------------------------+
#ifndef __STRUCTURE_ENGINE_MQH__
#define __STRUCTURE_ENGINE_MQH__

#include "Logging.mqh"

//+------------------------------------------------------------------+
enum ENUM_STRUCTURE_STATE
{
   STRUCT_HH = 0,    // Higher High
   STRUCT_HL = 1,    // Higher Low
   STRUCT_LH = 2,    // Lower High
   STRUCT_LL = 3,    // Lower Low
   STRUCT_UNKNOWN = 4
};

enum ENUM_STRUCTURE_BIAS
{
   STRUCT_BULLISH = 1,
   STRUCT_BEARISH = -1,
   STRUCT_NEUTRAL = 0
};

//+------------------------------------------------------------------+
struct SwingPoint
{
   double price;
   datetime time;
   int    barIndex;
   bool   isHigh;       // true = swing high, false = swing low
};

//+------------------------------------------------------------------+
//| CStructureEngine                                                  |
//|  Detects swing highs/lows using fractal/pivot logic, builds a    |
//|  state machine of HH/HL/LH/LL, and identifies BOS events.       |
//+------------------------------------------------------------------+
class CStructureEngine
{
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   int               m_lookback;       // fractal lookback (bars each side)
   int               m_maxSwings;      // max stored swings
   CLogger*          m_log;

   SwingPoint        m_swingHighs[];
   SwingPoint        m_swingLows[];
   int               m_swingHighCount;
   int               m_swingLowCount;

   double            m_lastSwingHigh;
   double            m_lastSwingLow;
   double            m_prevSwingHigh;
   double            m_prevSwingLow;
   datetime          m_lastSwingHighTime;
   datetime          m_lastSwingLowTime;

   ENUM_STRUCTURE_STATE m_lastState;
   ENUM_STRUCTURE_BIAS  m_bias;
   bool              m_bosFlag;        // Break of Structure detected this update
   int               m_bosDirection;   // +1 bullish BOS, -1 bearish BOS

   bool              IsFractalHigh(const double &high[], const double &low[],
                                    int idx, int lookback, int total);
   bool              IsFractalLow(const double &high[], const double &low[],
                                   int idx, int lookback, int total);
   void              AddSwingHigh(double price, datetime time, int bar);
   void              AddSwingLow(double price, datetime time, int bar);
   void              UpdateStateMachine();

public:
                     CStructureEngine();
                    ~CStructureEngine();

   bool              Init(string symbol, ENUM_TIMEFRAMES tf, int lookback,
                          CLogger* logger);
   void              Deinit();
   void              Update();

   ENUM_STRUCTURE_STATE LastState()    const { return m_lastState; }
   ENUM_STRUCTURE_BIAS  Bias()         const { return m_bias; }
   bool              BOSFlag()         const { return m_bosFlag; }
   int               BOSDirection()    const { return m_bosDirection; }

   double            LastSwingHigh()   const { return m_lastSwingHigh; }
   double            LastSwingLow()    const { return m_lastSwingLow; }
   double            PrevSwingHigh()   const { return m_prevSwingHigh; }
   double            PrevSwingLow()    const { return m_prevSwingLow; }
   datetime          LastSwingHighTime() const { return m_lastSwingHighTime; }
   datetime          LastSwingLowTime()  const { return m_lastSwingLowTime; }

   bool              IsBullish()       const { return m_bias == STRUCT_BULLISH; }
   bool              IsBearish()       const { return m_bias == STRUCT_BEARISH; }

   int               SwingHighCount()  const { return m_swingHighCount; }
   int               SwingLowCount()   const { return m_swingLowCount; }

   bool              GetSwingHigh(int idx, SwingPoint &sp) const;
   bool              GetSwingLow(int idx, SwingPoint &sp) const;

   string            StateToString()   const;
   string            BiasToString()    const;
};

//+------------------------------------------------------------------+
CStructureEngine::CStructureEngine()
   : m_lookback(5),
     m_maxSwings(50),
     m_swingHighCount(0),
     m_swingLowCount(0),
     m_lastSwingHigh(0), m_lastSwingLow(0),
     m_prevSwingHigh(0), m_prevSwingLow(0),
     m_lastSwingHighTime(0), m_lastSwingLowTime(0),
     m_lastState(STRUCT_UNKNOWN),
     m_bias(STRUCT_NEUTRAL),
     m_bosFlag(false),
     m_bosDirection(0),
     m_log(NULL)
{
}

CStructureEngine::~CStructureEngine() { Deinit(); }

//+------------------------------------------------------------------+
bool CStructureEngine::Init(string symbol, ENUM_TIMEFRAMES tf, int lookback,
                            CLogger* logger)
{
   m_symbol   = symbol;
   m_tf       = tf;
   m_lookback = lookback;
   m_log      = logger;

   ArrayResize(m_swingHighs, 0, m_maxSwings);
   ArrayResize(m_swingLows,  0, m_maxSwings);
   m_swingHighCount = 0;
   m_swingLowCount  = 0;

   return true;
}

//+------------------------------------------------------------------+
void CStructureEngine::Deinit()
{
   ArrayFree(m_swingHighs);
   ArrayFree(m_swingLows);
}

//+------------------------------------------------------------------+
bool CStructureEngine::IsFractalHigh(const double &high[], const double &low[],
                                      int idx, int lookback, int total)
{
   if(idx < lookback || idx >= total - lookback) return false;
   double pivot = high[idx];
   for(int i = 1; i <= lookback; i++)
   {
      if(high[idx - i] >= pivot) return false;
      if(high[idx + i] >= pivot) return false;
   }
   return true;
}

//+------------------------------------------------------------------+
bool CStructureEngine::IsFractalLow(const double &high[], const double &low[],
                                     int idx, int lookback, int total)
{
   if(idx < lookback || idx >= total - lookback) return false;
   double pivot = low[idx];
   for(int i = 1; i <= lookback; i++)
   {
      if(low[idx - i] <= pivot) return false;
      if(low[idx + i] <= pivot) return false;
   }
   return true;
}

//+------------------------------------------------------------------+
void CStructureEngine::AddSwingHigh(double price, datetime time, int bar)
{
   SwingPoint sp;
   sp.price    = price;
   sp.time     = time;
   sp.barIndex = bar;
   sp.isHigh   = true;

   int size = ArraySize(m_swingHighs);
   if(size > 0 && m_swingHighs[size-1].time == time) return; // no duplicate

   ArrayResize(m_swingHighs, size + 1);
   m_swingHighs[size] = sp;
   m_swingHighCount = size + 1;

   // Trim oldest if exceeding capacity
   if(m_swingHighCount > m_maxSwings)
   {
      for(int i = 0; i < m_swingHighCount - 1; i++)
         m_swingHighs[i] = m_swingHighs[i + 1];
      ArrayResize(m_swingHighs, m_swingHighCount - 1);
      m_swingHighCount--;
   }
}

//+------------------------------------------------------------------+
void CStructureEngine::AddSwingLow(double price, datetime time, int bar)
{
   SwingPoint sp;
   sp.price    = price;
   sp.time     = time;
   sp.barIndex = bar;
   sp.isHigh   = false;

   int size = ArraySize(m_swingLows);
   if(size > 0 && m_swingLows[size-1].time == time) return;

   ArrayResize(m_swingLows, size + 1);
   m_swingLows[size] = sp;
   m_swingLowCount = size + 1;

   if(m_swingLowCount > m_maxSwings)
   {
      for(int i = 0; i < m_swingLowCount - 1; i++)
         m_swingLows[i] = m_swingLows[i + 1];
      ArrayResize(m_swingLows, m_swingLowCount - 1);
      m_swingLowCount--;
   }
}

//+------------------------------------------------------------------+
void CStructureEngine::UpdateStateMachine()
{
   m_bosFlag      = false;
   m_bosDirection = 0;

   if(m_swingHighCount < 2 || m_swingLowCount < 2) return;

   double curHigh  = m_swingHighs[m_swingHighCount - 1].price;
   double prevHigh = m_swingHighs[m_swingHighCount - 2].price;
   double curLow   = m_swingLows[m_swingLowCount - 1].price;
   double prevLow  = m_swingLows[m_swingLowCount - 2].price;

   m_prevSwingHigh = prevHigh;
   m_prevSwingLow  = prevLow;
   m_lastSwingHigh = curHigh;
   m_lastSwingLow  = curLow;
   m_lastSwingHighTime = m_swingHighs[m_swingHighCount - 1].time;
   m_lastSwingLowTime  = m_swingLows[m_swingLowCount - 1].time;

   ENUM_STRUCTURE_STATE prevState = m_lastState;

   // Determine the latest structural event
   bool isHH = (curHigh > prevHigh);
   bool isHL = (curLow  > prevLow);
   bool isLH = (curHigh < prevHigh);
   bool isLL = (curLow  < prevLow);

   // Prioritise most recent swing point
   if(m_lastSwingHighTime >= m_lastSwingLowTime)
   {
      if(isHH) m_lastState = STRUCT_HH;
      else if(isLH) m_lastState = STRUCT_LH;
   }
   else
   {
      if(isHL) m_lastState = STRUCT_HL;
      else if(isLL) m_lastState = STRUCT_LL;
   }

   // Bias follows the most recent structural event
   if(m_lastState == STRUCT_HH || m_lastState == STRUCT_HL)
      m_bias = STRUCT_BULLISH;
   else if(m_lastState == STRUCT_LH || m_lastState == STRUCT_LL)
      m_bias = STRUCT_BEARISH;
   else
      m_bias = STRUCT_NEUTRAL;

   // Break of Structure detection
   // Bullish BOS: price broke above last swing high (LH→HH transition)
   if(prevState == STRUCT_LH && m_lastState == STRUCT_HH)
   {
      m_bosFlag      = true;
      m_bosDirection = 1;
   }
   // Bearish BOS: price broke below last swing low (HL→LL transition)
   if(prevState == STRUCT_HL && m_lastState == STRUCT_LL)
   {
      m_bosFlag      = true;
      m_bosDirection = -1;
   }
   // Also detect BOS from neutral to directional
   if(m_lastState == STRUCT_HH && prevState != STRUCT_HH && prevState != STRUCT_HL)
   {
      m_bosFlag      = true;
      m_bosDirection = 1;
   }
   if(m_lastState == STRUCT_LL && prevState != STRUCT_LL && prevState != STRUCT_LH)
   {
      m_bosFlag      = true;
      m_bosDirection = -1;
   }
}

//+------------------------------------------------------------------+
void CStructureEngine::Update()
{
   int barsNeeded = 200;
   double high[], low[];
   datetime time[];
   ArraySetAsSeries(high, true);
   ArraySetAsSeries(low,  true);
   ArraySetAsSeries(time, true);

   if(CopyHigh(m_symbol, m_tf, 0, barsNeeded, high)  < barsNeeded) return;
   if(CopyLow(m_symbol, m_tf, 0, barsNeeded, low)    < barsNeeded) return;
   if(CopyTime(m_symbol, m_tf, 0, barsNeeded, time)   < barsNeeded) return;

   // Scan completed bars only (start from lookback+1 to exclude bar 0)
   // We look for new fractals not yet recorded
   datetime lastRecordedHigh = (m_swingHighCount > 0) ?
      m_swingHighs[m_swingHighCount - 1].time : 0;
   datetime lastRecordedLow  = (m_swingLowCount > 0) ?
      m_swingLows[m_swingLowCount - 1].time : 0;

   // Scan from oldest to newest completed bars
   for(int i = barsNeeded - m_lookback - 1; i >= m_lookback; i--)
   {
      // Skip bar 0 (still forming)
      if(i == 0) continue;

      if(IsFractalHigh(high, low, i, m_lookback, barsNeeded))
      {
         if(time[i] > lastRecordedHigh)
         {
            AddSwingHigh(high[i], time[i], i);
            lastRecordedHigh = time[i];
         }
      }

      if(IsFractalLow(high, low, i, m_lookback, barsNeeded))
      {
         if(time[i] > lastRecordedLow)
         {
            AddSwingLow(low[i], time[i], i);
            lastRecordedLow = time[i];
         }
      }
   }

   UpdateStateMachine();

   if(m_log)
      m_log.Trace("StructEngine", m_symbol + " " + BiasToString() +
         " state=" + StateToString() +
         " SH=" + DoubleToString(m_lastSwingHigh, 5) +
         " SL=" + DoubleToString(m_lastSwingLow, 5) +
         (m_bosFlag ? " ***BOS***" : ""));
}

//+------------------------------------------------------------------+
bool CStructureEngine::GetSwingHigh(int idx, SwingPoint &sp) const
{
   if(idx < 0 || idx >= m_swingHighCount) return false;
   sp = m_swingHighs[idx];
   return true;
}

bool CStructureEngine::GetSwingLow(int idx, SwingPoint &sp) const
{
   if(idx < 0 || idx >= m_swingLowCount) return false;
   sp = m_swingLows[idx];
   return true;
}

//+------------------------------------------------------------------+
string CStructureEngine::StateToString() const
{
   switch(m_lastState)
   {
      case STRUCT_HH: return "HH";
      case STRUCT_HL: return "HL";
      case STRUCT_LH: return "LH";
      case STRUCT_LL: return "LL";
      default:        return "UNKNOWN";
   }
}

string CStructureEngine::BiasToString() const
{
   switch(m_bias)
   {
      case STRUCT_BULLISH: return "BULLISH";
      case STRUCT_BEARISH: return "BEARISH";
      default:             return "NEUTRAL";
   }
}

#endif // __STRUCTURE_ENGINE_MQH__
