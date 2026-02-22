//+------------------------------------------------------------------+
//|                     TradeManager.mqh                               |
//|                     Sentinel FX Engine                            |
//|         Handles trade execution, partial closes, trailing stops,  |
//|         time-based kill switch, SL/TP management.                 |
//+------------------------------------------------------------------+
#ifndef __TRADE_MANAGER_MQH__
#define __TRADE_MANAGER_MQH__

#include <Trade/Trade.mqh>
#include "Logging.mqh"
#include "RiskManager.mqh"

//+------------------------------------------------------------------+
struct ManagedTrade
{
   ulong    ticket;
   string   symbol;
   int      direction;     // +1 buy, -1 sell
   double   entryPrice;
   double   originalSL;
   double   originalTP;
   double   originalLots;
   double   currentSL;
   int      magic;
   double   slDistance;     // entry-SL distance (positive)
   bool     partialClosed; // 50% partial at 1.5R
   bool     movedToBE;     // SL moved to breakeven at 1R
   bool     trailingActive;
   int      barsSinceEntry;
   datetime entryTime;
};

//+------------------------------------------------------------------+
//| CTradeManager                                                     |
//+------------------------------------------------------------------+
class CTradeManager
{
private:
   CTrade            m_trade;
   CLogger*          m_log;
   CRiskManager*     m_risk;

   int               m_slippage;
   double            m_maxSpread;
   int               m_timeLimitBars;       // kill trade after N bars of no progress
   double            m_partialCloseRatio;   // fraction to close (e.g. 0.5)
   double            m_partialCloseR;       // R-multiple for partial (e.g. 1.5)
   double            m_moveToBeR;           // R-multiple for BE move (e.g. 1.0)
   double            m_tpMultiplier;        // TP = SL_dist * multiplier
   bool              m_useTrailing;
   double            m_trailingStartR;      // start trailing after this R
   double            m_trailingATRMult;     // trail distance = ATR * mult

   ManagedTrade      m_trades[];
   int               m_tradeCount;

   bool              FindManagedTrade(ulong ticket, int &idx);
   void              RemoveManagedTrade(int idx);

public:
                     CTradeManager();
                    ~CTradeManager();

   void              Init(int slippage, double maxSpread, int timeLimitBars,
                          double partialCloseRatio, double partialCloseR,
                          double moveToBeR, double tpMultiplier,
                          bool useTrailing, double trailingStartR,
                          double trailingATRMult,
                          CRiskManager* risk, CLogger* logger);
   void              Deinit();

   // Execution
   bool              OpenBuy(string symbol, double lots, double sl, double tp,
                             int magic, string comment);
   bool              OpenSell(string symbol, double lots, double sl, double tp,
                              int magic, string comment);

   // Management (call per bar)
   void              ManageOpenTrades(double currentATR);

   // Spread filter
   bool              IsSpreadAcceptable(string symbol);

   // Compute TP from SL distance
   double            ComputeTP(double entry, double sl, int direction);

   // Count open trades for a symbol (by magic range)
   int               CountOpenTrades(string symbol, int magicBase, int magicRange);
   int               CountAllOpenTrades(int magicBase, int magicRange);

   // Get list of symbols with open positions
   void              GetOpenSymbols(int magicBase, int magicRange, string &result[]);

   // Session-end flattening: close all trades for one symbol or entire portfolio
   int               CloseAllTrades(string symbol, int magicBase, int magicRange);
   int               CloseAllTradesAllSymbols(int magicBase, int magicRange);

   int               TradeCount() const { return m_tradeCount; }
   double            MaxSpread()  const { return m_maxSpread; }
};

//+------------------------------------------------------------------+
CTradeManager::CTradeManager()
   : m_slippage(30),
     m_maxSpread(25),
     m_timeLimitBars(50),
     m_partialCloseRatio(0.5),
     m_partialCloseR(1.5),
     m_moveToBeR(1.0),
     m_tpMultiplier(2.5),
     m_useTrailing(true),
     m_trailingStartR(1.5),
     m_trailingATRMult(1.5),
     m_tradeCount(0),
     m_log(NULL),
     m_risk(NULL)
{
}

CTradeManager::~CTradeManager() { Deinit(); }

//+------------------------------------------------------------------+
void CTradeManager::Init(int slippage, double maxSpread, int timeLimitBars,
                         double partialCloseRatio, double partialCloseR,
                         double moveToBeR, double tpMultiplier,
                         bool useTrailing, double trailingStartR,
                         double trailingATRMult,
                         CRiskManager* risk, CLogger* logger)
{
   m_slippage          = slippage;
   m_maxSpread         = maxSpread;
   m_timeLimitBars     = timeLimitBars;
   m_partialCloseRatio = partialCloseRatio;
   m_partialCloseR     = partialCloseR;
   m_moveToBeR         = moveToBeR;
   m_tpMultiplier      = tpMultiplier;
   m_useTrailing       = useTrailing;
   m_trailingStartR    = trailingStartR;
   m_trailingATRMult   = trailingATRMult;
   m_risk              = risk;
   m_log               = logger;

   m_trade.SetDeviationInPoints((ulong)m_slippage);
   m_trade.SetTypeFilling(ORDER_FILLING_FOK);

   ArrayResize(m_trades, 0, 16);
   m_tradeCount = 0;
}

//+------------------------------------------------------------------+
void CTradeManager::Deinit()
{
   ArrayFree(m_trades);
   m_tradeCount = 0;
}

//+------------------------------------------------------------------+
bool CTradeManager::IsSpreadAcceptable(string symbol)
{
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(point <= 0) return false;

   double spread = (ask - bid) / point;
   return (spread <= m_maxSpread);
}

//+------------------------------------------------------------------+
double CTradeManager::ComputeTP(double entry, double sl, int direction)
{
   double dist = MathAbs(entry - sl);
   if(direction > 0)
      return entry + dist * m_tpMultiplier;
   else
      return entry - dist * m_tpMultiplier;
}

//+------------------------------------------------------------------+
bool CTradeManager::OpenBuy(string symbol, double lots, double sl, double tp,
                            int magic, string comment)
{
   if(!IsSpreadAcceptable(symbol))
   {
      if(m_log) m_log.Warn("TradeMgr", symbol + " spread too high, skipping BUY");
      return false;
   }

   m_trade.SetExpertMagicNumber(magic);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);

   if(tp == 0) tp = ComputeTP(ask, sl, 1);

   bool result = m_trade.Buy(lots, symbol, ask, sl, tp, comment);
   if(result)
   {
      ulong ticket = m_trade.ResultOrder();
      ManagedTrade mt;
      ZeroMemory(mt);
      mt.ticket        = ticket;
      mt.symbol        = symbol;
      mt.direction     = 1;
      mt.entryPrice    = ask;
      mt.originalSL    = sl;
      mt.originalTP    = tp;
      mt.originalLots  = lots;
      mt.currentSL     = sl;
      mt.magic         = magic;
      mt.slDistance     = MathAbs(ask - sl);
      mt.partialClosed = false;
      mt.movedToBE     = false;
      mt.trailingActive = false;
      mt.barsSinceEntry = 0;
      mt.entryTime     = TimeCurrent();

      ArrayResize(m_trades, m_tradeCount + 1);
      m_trades[m_tradeCount] = mt;
      m_tradeCount++;

      if(m_log) m_log.LogTrade(symbol, "BUY", ask, sl, tp, lots, magic, comment);
      return true;
   }
   else
   {
      if(m_log) m_log.Error("TradeMgr", symbol + " BUY failed: " +
         IntegerToString(m_trade.ResultRetcode()) + " " + m_trade.ResultComment());
      return false;
   }
}

//+------------------------------------------------------------------+
bool CTradeManager::OpenSell(string symbol, double lots, double sl, double tp,
                             int magic, string comment)
{
   if(!IsSpreadAcceptable(symbol))
   {
      if(m_log) m_log.Warn("TradeMgr", symbol + " spread too high, skipping SELL");
      return false;
   }

   m_trade.SetExpertMagicNumber(magic);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);

   if(tp == 0) tp = ComputeTP(bid, sl, -1);

   bool result = m_trade.Sell(lots, symbol, bid, sl, tp, comment);
   if(result)
   {
      ulong ticket = m_trade.ResultOrder();
      ManagedTrade mt;
      ZeroMemory(mt);
      mt.ticket        = ticket;
      mt.symbol        = symbol;
      mt.direction     = -1;
      mt.entryPrice    = bid;
      mt.originalSL    = sl;
      mt.originalTP    = tp;
      mt.originalLots  = lots;
      mt.currentSL     = sl;
      mt.magic         = magic;
      mt.slDistance     = MathAbs(bid - sl);
      mt.partialClosed = false;
      mt.movedToBE     = false;
      mt.trailingActive = false;
      mt.barsSinceEntry = 0;
      mt.entryTime     = TimeCurrent();

      ArrayResize(m_trades, m_tradeCount + 1);
      m_trades[m_tradeCount] = mt;
      m_tradeCount++;

      if(m_log) m_log.LogTrade(symbol, "SELL", bid, sl, tp, lots, magic, comment);
      return true;
   }
   else
   {
      if(m_log) m_log.Error("TradeMgr", symbol + " SELL failed: " +
         IntegerToString(m_trade.ResultRetcode()) + " " + m_trade.ResultComment());
      return false;
   }
}

//+------------------------------------------------------------------+
bool CTradeManager::FindManagedTrade(ulong ticket, int &idx)
{
   for(int i = 0; i < m_tradeCount; i++)
   {
      if(m_trades[i].ticket == ticket) { idx = i; return true; }
   }
   return false;
}

//+------------------------------------------------------------------+
void CTradeManager::RemoveManagedTrade(int idx)
{
   if(idx < 0 || idx >= m_tradeCount) return;
   for(int i = idx; i < m_tradeCount - 1; i++)
      m_trades[i] = m_trades[i + 1];
   m_tradeCount--;
   ArrayResize(m_trades, m_tradeCount);
}

//+------------------------------------------------------------------+
//| Per-bar management of all tracked positions                       |
//+------------------------------------------------------------------+
void CTradeManager::ManageOpenTrades(double currentATR)
{
   // Clean up closed positions from managed list
   for(int i = m_tradeCount - 1; i >= 0; i--)
   {
      bool found = false;
      for(int p = 0; p < PositionsTotal(); p++)
      {
         ulong posTicket = PositionGetTicket(p);
         if(posTicket == m_trades[i].ticket) { found = true; break; }
      }
      if(!found)
      {
         // Position closed (by TP/SL or manually)
         if(m_log) m_log.Debug("TradeMgr", "Position " +
            IntegerToString((int)m_trades[i].ticket) + " no longer open");
         RemoveManagedTrade(i);
      }
   }

   for(int i = 0; i < m_tradeCount; i++)
   {
      if(!PositionSelectByTicket(m_trades[i].ticket)) continue;

      double currentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
      double openPrice    = PositionGetDouble(POSITION_PRICE_OPEN);
      double posLots      = PositionGetDouble(POSITION_VOLUME);
      string sym          = m_trades[i].symbol;
      double point        = SymbolInfoDouble(sym, SYMBOL_POINT);

      m_trades[i].barsSinceEntry++;

      double unrealR = 0;
      if(m_trades[i].slDistance > 0)
      {
         if(m_trades[i].direction > 0)
            unrealR = (currentPrice - openPrice) / m_trades[i].slDistance;
         else
            unrealR = (openPrice - currentPrice) / m_trades[i].slDistance;
      }

      // --- 1) Partial close at partialCloseR ---
      if(!m_trades[i].partialClosed && unrealR >= m_partialCloseR)
      {
         double closeLots = NormalizeDouble(posLots * m_partialCloseRatio, 2);
         double minLot = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
         if(closeLots >= minLot && (posLots - closeLots) >= minLot)
         {
            m_trade.SetExpertMagicNumber(m_trades[i].magic);
            bool ok = false;
            if(m_trades[i].direction > 0)
               ok = m_trade.Sell(closeLots, sym, 0, 0, 0, "Partial 50% at 1.5R");
            else
               ok = m_trade.Buy(closeLots, sym, 0, 0, 0, "Partial 50% at 1.5R");

            if(ok)
            {
               m_trades[i].partialClosed = true;
               if(m_log) m_log.Info("TradeMgr", sym + " partial close " +
                  DoubleToString(closeLots, 2) + " lots at " +
                  DoubleToString(unrealR, 2) + "R");
            }
         }
      }

      // --- 2) Move SL to breakeven at moveToBeR ---
      if(!m_trades[i].movedToBE && unrealR >= m_moveToBeR)
      {
         double beSL = openPrice;
         if(m_trades[i].direction > 0)
            beSL = openPrice + 2 * point;
         else
            beSL = openPrice - 2 * point;

         m_trade.SetExpertMagicNumber(m_trades[i].magic);
         if(m_trade.PositionModify(m_trades[i].ticket, beSL, PositionGetDouble(POSITION_TP)))
         {
            m_trades[i].currentSL = beSL;
            m_trades[i].movedToBE = true;
            if(m_log) m_log.Info("TradeMgr", sym + " SL moved to BE at " +
               DoubleToString(beSL, 5));
         }
      }

      // --- 3) ATR trailing stop after trailingStartR ---
      if(m_useTrailing && m_trades[i].movedToBE && unrealR >= m_trailingStartR && currentATR > 0)
      {
         double trailDist = currentATR * m_trailingATRMult;
         double newSL = 0;

         if(m_trades[i].direction > 0)
            newSL = currentPrice - trailDist;
         else
            newSL = currentPrice + trailDist;

         bool shouldMove = false;
         if(m_trades[i].direction > 0 && newSL > m_trades[i].currentSL)
            shouldMove = true;
         if(m_trades[i].direction < 0 && newSL < m_trades[i].currentSL)
            shouldMove = true;

         if(shouldMove)
         {
            m_trade.SetExpertMagicNumber(m_trades[i].magic);
            if(m_trade.PositionModify(m_trades[i].ticket, newSL, PositionGetDouble(POSITION_TP)))
            {
               m_trades[i].currentSL = newSL;
               m_trades[i].trailingActive = true;
               if(m_log) m_log.Trace("TradeMgr", sym + " trailing SL to " +
                  DoubleToString(newSL, 5));
            }
         }
      }

      // --- 4) Time-based kill (exit stuck/bad trades faster) ---
      int killBars = m_timeLimitBars;
      if(unrealR < 0) killBars = (int)(m_timeLimitBars * 0.6);  // Kill losers faster (12 bars)
      if(m_timeLimitBars > 0 && m_trades[i].barsSinceEntry >= killBars)
      {
         if(unrealR < 0.5)
         {
            m_trade.SetExpertMagicNumber(m_trades[i].magic);
            bool closed = m_trade.PositionClose(m_trades[i].ticket, (ulong)m_slippage);
            if(closed)
            {
               double profit = PositionGetDouble(POSITION_PROFIT);
               if(m_log) m_log.Info("TradeMgr", sym + " TIME KILL after " +
                  IntegerToString(m_trades[i].barsSinceEntry) + " bars, PnL=" +
                  DoubleToString(profit, 2));
               if(m_risk) m_risk.OnTradeClose(profit);
               RemoveManagedTrade(i);
               i--;
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
int CTradeManager::CountOpenTrades(string symbol, int magicBase, int magicRange)
{
   int count = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
      long mag = PositionGetInteger(POSITION_MAGIC);
      if(mag >= magicBase && mag < magicBase + magicRange) count++;
   }
   return count;
}

//+------------------------------------------------------------------+
int CTradeManager::CountAllOpenTrades(int magicBase, int magicRange)
{
   int count = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      long mag = PositionGetInteger(POSITION_MAGIC);
      if(mag >= magicBase && mag < magicBase + magicRange) count++;
   }
   return count;
}

//+------------------------------------------------------------------+
void CTradeManager::GetOpenSymbols(int magicBase, int magicRange, string &result[])
{
   ArrayResize(result, 0);
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      long mag = PositionGetInteger(POSITION_MAGIC);
      if(mag < magicBase || mag >= magicBase + magicRange) continue;

      string sym = PositionGetString(POSITION_SYMBOL);
      bool found = false;
      for(int j = 0; j < ArraySize(result); j++)
      {
         if(result[j] == sym) { found = true; break; }
      }
      if(!found)
      {
         int sz = ArraySize(result);
         ArrayResize(result, sz + 1);
         result[sz] = sym;
      }
   }
}

//+------------------------------------------------------------------+
//| Close all positions for a specific symbol (session-end flatten)   |
//+------------------------------------------------------------------+
int CTradeManager::CloseAllTrades(string symbol, int magicBase, int magicRange)
{
   int closed = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
      long mag = PositionGetInteger(POSITION_MAGIC);
      if(mag < magicBase || mag >= magicBase + magicRange) continue;

      m_trade.SetExpertMagicNumber((int)mag);
      if(m_trade.PositionClose(ticket, (ulong)m_slippage))
      {
         closed++;
         if(m_log) m_log.Info("TradeMgr", symbol + " SESSION CLOSE ticket=" +
            IntegerToString((int)ticket));

         int idx = -1;
         if(FindManagedTrade(ticket, idx))
            RemoveManagedTrade(idx);
      }
   }
   return closed;
}

//+------------------------------------------------------------------+
//| Close ALL positions across entire portfolio (session-end flatten) |
//+------------------------------------------------------------------+
int CTradeManager::CloseAllTradesAllSymbols(int magicBase, int magicRange)
{
   int closed = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      long mag = PositionGetInteger(POSITION_MAGIC);
      if(mag < magicBase || mag >= magicBase + magicRange) continue;

      string sym = PositionGetString(POSITION_SYMBOL);
      m_trade.SetExpertMagicNumber((int)mag);
      if(m_trade.PositionClose(ticket, (ulong)m_slippage))
      {
         closed++;
         if(m_log) m_log.Info("TradeMgr", sym + " SESSION CLOSE ticket=" +
            IntegerToString((int)ticket));

         int idx = -1;
         if(FindManagedTrade(ticket, idx))
            RemoveManagedTrade(idx);
      }
   }
   return closed;
}

#endif // __TRADE_MANAGER_MQH__
