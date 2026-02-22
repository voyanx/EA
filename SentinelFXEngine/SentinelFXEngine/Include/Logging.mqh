//+------------------------------------------------------------------+
//|                        Logging.mqh                                |
//|                    Sentinel FX Engine                              |
//|         Institutional Logging: CSV trade log, equity snapshots,   |
//|         configurable verbosity, structured diagnostics.           |
//+------------------------------------------------------------------+
#ifndef __LOGGING_MQH__
#define __LOGGING_MQH__

//+------------------------------------------------------------------+
//| Verbosity levels                                                  |
//+------------------------------------------------------------------+
enum ENUM_LOG_LEVEL
{
   LOG_NONE   = 0,
   LOG_ERROR  = 1,
   LOG_WARN   = 2,
   LOG_INFO   = 3,
   LOG_DEBUG  = 4,
   LOG_TRACE  = 5
};

//+------------------------------------------------------------------+
//| CLogger — centralised logging for all modules                    |
//+------------------------------------------------------------------+
class CLogger
{
private:
   ENUM_LOG_LEVEL m_level;
   bool           m_csvEnabled;
   bool           m_equitySnapEnabled;
   string         m_csvPath;
   string         m_equityPath;
   string         m_eaTag;
   int            m_csvHandle;
   int            m_equityHandle;
   datetime       m_lastEquitySnap;
   int            m_equitySnapIntervalSec;

   void           WriteCSVLine(string line);
   void           WriteEquityLine(string line);

public:
                  CLogger();
                 ~CLogger();

   void           Init(string eaTag, ENUM_LOG_LEVEL level,
                       bool csvEnabled, bool equitySnapEnabled,
                       int equitySnapIntervalMin = 60);
   void           Deinit();

   void           Error(string module, string msg);
   void           Warn(string module, string msg);
   void           Info(string module, string msg);
   void           Debug(string module, string msg);
   void           Trace(string module, string msg);

   void           LogTrade(string symbol, string direction, double entry,
                           double sl, double tp, double lots, int magic,
                           string reason);
   void           LogTradeClose(string symbol, string direction,
                                double entryPrice, double closePrice,
                                double profit, string reason, int magic);
   void           LogEquitySnapshot();
   void           LogCustom(string header, string data);
};

//+------------------------------------------------------------------+
CLogger::CLogger()
   : m_level(LOG_INFO),
     m_csvEnabled(false),
     m_equitySnapEnabled(false),
     m_csvHandle(INVALID_HANDLE),
     m_equityHandle(INVALID_HANDLE),
     m_lastEquitySnap(0),
     m_equitySnapIntervalSec(900)
{
}

//+------------------------------------------------------------------+
CLogger::~CLogger()
{
   Deinit();
}

//+------------------------------------------------------------------+
void CLogger::Init(string eaTag, ENUM_LOG_LEVEL level,
                   bool csvEnabled, bool equitySnapEnabled,
                   int equitySnapIntervalMin)
{
   m_eaTag    = eaTag;
   m_level    = level;
   m_csvEnabled        = csvEnabled;
   m_equitySnapEnabled = equitySnapEnabled;
   m_equitySnapIntervalSec = equitySnapIntervalMin * 60;

   if(m_csvEnabled)
   {
      m_csvPath = "SentinelFXEngine\\" + eaTag + "_trades.csv";
      m_csvHandle = FileOpen(m_csvPath, FILE_WRITE | FILE_READ | FILE_CSV |
                             FILE_SHARE_READ | FILE_COMMON, ',');
      if(m_csvHandle != INVALID_HANDLE)
      {
         FileSeek(m_csvHandle, 0, SEEK_END);
         if(FileTell(m_csvHandle) == 0)
         {
            string hdr = "Time,Symbol,Direction,EntryPrice,SL,TP,Lots,"
                         "Magic,Reason";
            FileWriteString(m_csvHandle, hdr + "\n");
         }
      }
   }

   if(m_equitySnapEnabled)
   {
      m_equityPath = "SentinelFXEngine\\" + eaTag + "_equity.csv";
      m_equityHandle = FileOpen(m_equityPath, FILE_WRITE | FILE_READ |
                                FILE_CSV | FILE_SHARE_READ | FILE_COMMON, ',');
      if(m_equityHandle != INVALID_HANDLE)
      {
         FileSeek(m_equityHandle, 0, SEEK_END);
         if(FileTell(m_equityHandle) == 0)
         {
            string hdr = "Time,Balance,Equity,Margin,FreeMargin,"
                         "OpenPositions,Drawdown%";
            FileWriteString(m_equityHandle, hdr + "\n");
         }
      }
   }
}

//+------------------------------------------------------------------+
void CLogger::Deinit()
{
   if(m_csvHandle != INVALID_HANDLE)    { FileClose(m_csvHandle);    m_csvHandle    = INVALID_HANDLE; }
   if(m_equityHandle != INVALID_HANDLE) { FileClose(m_equityHandle); m_equityHandle = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
void CLogger::WriteCSVLine(string line)
{
   if(m_csvHandle == INVALID_HANDLE) return;
   FileSeek(m_csvHandle, 0, SEEK_END);
   FileWriteString(m_csvHandle, line + "\n");
   FileFlush(m_csvHandle);
}

//+------------------------------------------------------------------+
void CLogger::WriteEquityLine(string line)
{
   if(m_equityHandle == INVALID_HANDLE) return;
   FileSeek(m_equityHandle, 0, SEEK_END);
   FileWriteString(m_equityHandle, line + "\n");
   FileFlush(m_equityHandle);
}

//+------------------------------------------------------------------+
void CLogger::Error(string module, string msg)
{
   if(m_level >= LOG_ERROR)
      Print("[", m_eaTag, "][ERROR][", module, "] ", msg);
}

void CLogger::Warn(string module, string msg)
{
   if(m_level >= LOG_WARN)
      Print("[", m_eaTag, "][WARN][", module, "] ", msg);
}

void CLogger::Info(string module, string msg)
{
   if(m_level >= LOG_INFO)
      Print("[", m_eaTag, "][INFO][", module, "] ", msg);
}

void CLogger::Debug(string module, string msg)
{
   if(m_level >= LOG_DEBUG)
      Print("[", m_eaTag, "][DEBUG][", module, "] ", msg);
}

void CLogger::Trace(string module, string msg)
{
   if(m_level >= LOG_TRACE)
      Print("[", m_eaTag, "][TRACE][", module, "] ", msg);
}

//+------------------------------------------------------------------+
void CLogger::LogTrade(string symbol, string direction, double entry,
                       double sl, double tp, double lots, int magic,
                       string reason)
{
   string line = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS)
                 + "," + symbol + "," + direction
                 + "," + DoubleToString(entry, 5)
                 + "," + DoubleToString(sl, 5)
                 + "," + DoubleToString(tp, 5)
                 + "," + DoubleToString(lots, 2)
                 + "," + IntegerToString(magic)
                 + "," + reason;
   WriteCSVLine(line);
   Info("Trade", symbol + " " + direction + " @ " +
        DoubleToString(entry, 5) + " SL=" + DoubleToString(sl, 5) +
        " TP=" + DoubleToString(tp, 5) + " lots=" +
        DoubleToString(lots, 2) + " [" + reason + "]");
}

//+------------------------------------------------------------------+
void CLogger::LogTradeClose(string symbol, string direction,
                            double entryPrice, double closePrice,
                            double profit, string reason, int magic)
{
   string line = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS)
                 + "," + symbol + ",CLOSE_" + direction
                 + "," + DoubleToString(entryPrice, 5)
                 + "," + DoubleToString(closePrice, 5)
                 + "," + DoubleToString(profit, 2)
                 + ",," + IntegerToString(magic)
                 + "," + reason;
   WriteCSVLine(line);
   Info("Trade", "CLOSE " + symbol + " " + direction + " PnL=" +
        DoubleToString(profit, 2) + " [" + reason + "]");
}

//+------------------------------------------------------------------+
void CLogger::LogEquitySnapshot()
{
   if(!m_equitySnapEnabled) return;
   datetime now = TimeCurrent();
   if(now - m_lastEquitySnap < m_equitySnapIntervalSec) return;
   m_lastEquitySnap = now;

   double balance    = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity     = AccountInfoDouble(ACCOUNT_EQUITY);
   double margin     = AccountInfoDouble(ACCOUNT_MARGIN);
   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   int    positions  = PositionsTotal();

   double dd = 0;
   if(balance > 0) dd = (balance - equity) / balance * 100.0;

   string line = TimeToString(now, TIME_DATE | TIME_SECONDS)
                 + "," + DoubleToString(balance, 2)
                 + "," + DoubleToString(equity, 2)
                 + "," + DoubleToString(margin, 2)
                 + "," + DoubleToString(freeMargin, 2)
                 + "," + IntegerToString(positions)
                 + "," + DoubleToString(dd, 2);
   WriteEquityLine(line);
}

//+------------------------------------------------------------------+
void CLogger::LogCustom(string header, string data)
{
   Debug("Custom", header + ": " + data);
}

#endif // __LOGGING_MQH__
