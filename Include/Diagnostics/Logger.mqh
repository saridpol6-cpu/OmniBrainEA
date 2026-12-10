//+------------------------------------------------------------------+
//|                                                       Logger.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Structured Event Logger (Bounded Memory, No Credentials)  |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_LOGGER_MQH__
#define __OB_MAAT_LOGGER_MQH__

#include "..\Core\Contracts.mqh"

enum ENUM_LOG_LEVEL
{
   LOG_DEBUG = 0,
   LOG_INFO,
   LOG_WARN,
   LOG_ERROR,
   LOG_CRITICAL
};

struct LogEntry
{
   datetime       timestamp;
   ENUM_LOG_LEVEL level;
   string         module;
   string         event_name;
   string         message;
};

class CLogger
{
private:
   string         m_symbol;
   long           m_magic;
   ENUM_LOG_LEVEL m_min_level;
   bool           m_file_enabled;
   int            m_file_handle;
   string         m_log_filename;

   LogEntry       m_ring[OB_MAX_LOG_RING_BUFFER];
   int            m_head;
   int            m_count;

   string         m_last_error_text;
   datetime       m_last_event_time;

   string LevelToString(const ENUM_LOG_LEVEL lvl) const
   {
      switch(lvl)
      {
         case LOG_DEBUG:    return "DEBUG";
         case LOG_INFO:     return "INFO";
         case LOG_WARN:     return "WARN";
         case LOG_ERROR:    return "ERROR";
         case LOG_CRITICAL: return "CRIT";
         default:           return "INFO";
      }
   }

   void PushRing(const LogEntry &entry)
   {
      m_ring[m_head] = entry;
      m_head = (m_head + 1) % OB_MAX_LOG_RING_BUFFER;
      if(m_count < OB_MAX_LOG_RING_BUFFER)
         m_count++;
   }

   void OpenLogFile()
   {
      if(!m_file_enabled || m_file_handle != INVALID_HANDLE)
         return;

      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      m_log_filename = StringFormat("OB_MAAT_%s_%I64d_%04d%02d%02d.log",
                                    m_symbol, m_magic, dt.year, dt.mon, dt.day);
      m_file_handle = FileOpen(m_log_filename,
                               FILE_WRITE | FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(m_file_handle != INVALID_HANDLE)
         FileSeek(m_file_handle, 0, SEEK_END);
   }

public:
   CLogger()
   {
      m_symbol          = _Symbol;
      m_magic           = OB_DEFAULT_MAGIC_NUMBER;
      m_min_level       = LOG_INFO;
      m_file_enabled    = false;
      m_file_handle     = INVALID_HANDLE;
      m_log_filename    = "";
      m_head            = 0;
      m_count           = 0;
      m_last_error_text = "";
      m_last_event_time = 0;
   }

   ~CLogger()
   {
      Deinit();
   }

   void Init(const string symbol,
             const long magic,
             const ENUM_LOG_LEVEL min_level = LOG_INFO,
             const bool enable_file = false)
   {
      m_symbol       = symbol;
      m_magic        = magic;
      m_min_level    = min_level;
      m_file_enabled = enable_file;
      m_head         = 0;
      m_count        = 0;

      // In Strategy Tester optimization passes, suppress file I/O and info/debug chatter
      if(MQLInfoInteger(MQL_OPTIMIZATION))
      {
         m_file_enabled = false;
         if(m_min_level < LOG_WARN)
            m_min_level = LOG_WARN;
      }

      if(m_file_enabled)
         OpenLogFile();
   }

   void Deinit()
   {
      if(m_file_handle != INVALID_HANDLE)
      {
         FileFlush(m_file_handle);
         FileClose(m_file_handle);
         m_file_handle = INVALID_HANDLE;
      }
   }

   void SetMinLevel(const ENUM_LOG_LEVEL lvl) { m_min_level = lvl; }

   void Log(const ENUM_LOG_LEVEL level,
            const string module,
            const string event_name,
            const string details)
   {
      datetime now = TimeCurrent();
      m_last_event_time = now;

      if(level >= LOG_ERROR)
         m_last_error_text = StringFormat("[%s] %s: %s", module, event_name, details);

      if(level < m_min_level)
         return;

      LogEntry entry;
      entry.timestamp  = now;
      entry.level      = level;
      entry.module     = module;
      entry.event_name = event_name;
      entry.message    = details;
      PushRing(entry);

      string line = StringFormat("[OB-MAAT][%s][%I64d][%s][%s][%s] %s",
                                 m_symbol, m_magic, LevelToString(level), module, event_name, details);
      Print(line);

      if(m_file_enabled)
      {
         OpenLogFile();
         if(m_file_handle != INVALID_HANDLE)
         {
            FileWriteString(m_file_handle, TimeToString(now, TIME_DATE | TIME_SECONDS) + " " + line + "\r\n");
            // Avoid synchronous disk flush per line in Strategy Tester (flushed on errors & Deinit)
            if(!MQLInfoInteger(MQL_TESTER) || level >= LOG_ERROR)
               FileFlush(m_file_handle);
         }
      }
   }

   void Debug(const string mod, const string evt, const string msg)    { Log(LOG_DEBUG, mod, evt, msg); }
   void Info(const string mod, const string evt, const string msg)     { Log(LOG_INFO, mod, evt, msg); }
   void Warn(const string mod, const string evt, const string msg)     { Log(LOG_WARN, mod, evt, msg); }
   void Error(const string mod, const string evt, const string msg)    { Log(LOG_ERROR, mod, evt, msg); }
   void Critical(const string mod, const string evt, const string msg) { Log(LOG_CRITICAL, mod, evt, msg); }

   string   GetLastErrorText() const { return m_last_error_text; }
   datetime GetLastEventTime() const { return m_last_event_time; }
   int      GetRecentCount()   const { return m_count; }

   bool GetRecentEntry(const int reverse_idx, LogEntry &out_entry) const
   {
      if(reverse_idx < 0 || reverse_idx >= m_count)
         return false;
      int idx = (m_head - 1 - reverse_idx + OB_MAX_LOG_RING_BUFFER) % OB_MAX_LOG_RING_BUFFER;
      out_entry = m_ring[idx];
      return true;
   }
};

#endif // __OB_MAAT_LOGGER_MQH__
