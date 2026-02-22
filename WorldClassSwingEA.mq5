
//+------------------------------------------------------------------+
//|                     WorldClassSwingEA.mq5                        |
//|                  Professional Swing Trading EA                   |
//+------------------------------------------------------------------+
#property strict
#include <Trade/Trade.mqh>

CTrade trade;

//---- INPUT PARAMETERS
input double RiskPercent = 1.0;          // Risk per trade (%)
input int EMA_Period = 200;              
input int RSI_Period = 14;
input double RR_Ratio = 2.0;             // Risk Reward Ratio
input int ATR_Period = 14;
input double MaxSpread = 20;             // Max spread (points)
input ENUM_TIMEFRAMES TrendTF = PERIOD_H4;

//---- GLOBAL VARIABLES
double ema_value, rsi_value, atr_value;

//+------------------------------------------------------------------+
int OnInit()
{
   Print("WorldClassSwingEA Initialized");
   return(INIT_SUCCEEDED);
}
//+------------------------------------------------------------------+
void OnTick()
{
   if(!IsNewBar()) return;

   if(SpreadTooHigh()) return;

   CheckForTrade();
}
//+------------------------------------------------------------------+
bool IsNewBar()
{
   static datetime lastbar;
   datetime currentbar = iTime(_Symbol,_Period,0);
   if(lastbar != currentbar)
   {
      lastbar = currentbar;
      return true;
   }
   return false;
}
//+------------------------------------------------------------------+
bool SpreadTooHigh()
{
   double spread = (SymbolInfoDouble(_Symbol,SYMBOL_ASK) - 
                    SymbolInfoDouble(_Symbol,SYMBOL_BID))/_Point;
   if(spread > MaxSpread)
      return true;

   return false;
}
//+------------------------------------------------------------------+
void CheckForTrade()
{
   if(PositionSelect(_Symbol)) return; // Only 1 trade at a time

   ema_value = iMA(_Symbol,TrendTF,EMA_Period,0,MODE_EMA,PRICE_CLOSE,0);
   rsi_value = iRSI(_Symbol,_Period,RSI_Period,PRICE_CLOSE,0);
   atr_value = iATR(_Symbol,_Period,ATR_Period,0);

   double price = SymbolInfoDouble(_Symbol,SYMBOL_BID);

   // BUY Condition
   if(price > ema_value && rsi_value < 30)
   {
      OpenTrade(ORDER_TYPE_BUY);
   }

   // SELL Condition
   if(price < ema_value && rsi_value > 70)
   {
      OpenTrade(ORDER_TYPE_SELL);
   }
}
//+------------------------------------------------------------------+
void OpenTrade(ENUM_ORDER_TYPE type)
{
   double lot = CalculateLotSize();
   double sl, tp;

   double atr = atr_value;

   if(type == ORDER_TYPE_BUY)
   {
      double price = SymbolInfoDouble(_Symbol,SYMBOL_ASK);
      sl = price - atr * 1.5;
      tp = price + (price - sl) * RR_Ratio;

      trade.Buy(lot,_Symbol,price,sl,tp);
   }
   else if(type == ORDER_TYPE_SELL)
   {
      double price = SymbolInfoDouble(_Symbol,SYMBOL_BID);
      sl = price + atr * 1.5;
      tp = price - (sl - price) * RR_Ratio;

      trade.Sell(lot,_Symbol,price,sl,tp);
   }
}
//+------------------------------------------------------------------+
double CalculateLotSize()
{
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double risk = balance * RiskPercent / 100.0;

   double tick_value = SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tick_size = SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);

   double atr_points = atr_value / _Point;

   double lot = risk / (atr_points * tick_value / tick_size);

   double minLot = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);

   lot = MathMax(minLot,NormalizeDouble(lot,2));
   return lot;
}
//+------------------------------------------------------------------+
