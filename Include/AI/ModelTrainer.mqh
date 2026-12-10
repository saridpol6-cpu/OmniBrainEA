//+------------------------------------------------------------------+
//|                                                 ModelTrainer.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      MT5 Bar Export, Async Python Training Bridge & Status Poll  |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_AI_MODEL_TRAINER_MQH__
#define __OB_MAAT_AI_MODEL_TRAINER_MQH__

#include "../Core/Contracts.mqh"

#define OB_TRAIN_DIR          "OB_MAAT"
#define OB_TRAIN_M5_CSV       "OB_MAAT\\train_m5.csv"
#define OB_TRAIN_H1_CSV       "OB_MAAT\\train_h1.csv"
#define OB_TRAIN_REQ_JSON     "OB_MAAT\\train_request.json"
#define OB_TRAIN_STATUS_JSON  "OB_MAAT\\train_status.json"

#import "shell32.dll"
   long ShellExecuteW(long hwnd, string lpOperation, string lpFile, string lpParameters, string lpDirectory, int nShowCmd);
#import

//+------------------------------------------------------------------+
//| CModelTrainer: Exports OHLCV CSVs & tracks async Python training |
//+------------------------------------------------------------------+
class CModelTrainer
{
private:
   ENUM_TRAIN_STATUS m_status;
   string            m_status_text;
   string            m_last_error;
   long              m_active_request_id;
   datetime          m_started_at;
   int               m_timeout_sec;
   int               m_bars_m5;
   int               m_bars_h1;
   int               m_horizon;
   ENUM_TIMEFRAMES   m_entry_tf;
   string            m_python_path;
   string            m_train_script;
   string            m_dir_file;
   string            m_reg_file;
   string            m_dir_sha256;
   string            m_reg_sha256;
   double            m_dir_acc;
   double            m_reg_acc;

   //--- Sanitize symbol name into a safe filename token
   string            SanitizeSymbolToken(const string symbol) const
   {
      int len = StringLen(symbol);
      if(len <= 0)
         return "UNKNOWN";
      string out = "";
      for(int i = 0; i < len; i++)
      {
         ushort ch = StringGetCharacter(symbol, i);
         if(ch < 32 || ch == '/' || ch == '\\' || ch == ':' || ch == '*' ||
            ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|' || ch == ' ')
            out += "_";
         else
            out += ShortToString(ch);
      }
      return (StringLen(out) > 0) ? out : "UNKNOWN";
   }

   //--- Escape backslashes and quotes for JSON string literals
   string            EscapeJsonString(const string s) const
   {
      int len = StringLen(s);
      string out = "";
      for(int i = 0; i < len; i++)
      {
         ushort ch = StringGetCharacter(s, i);
         if(ch == '\\')
            out += "\\\\";
         else if(ch == '"')
            out += "\\\"";
         else
            out += ShortToString(ch);
      }
      return out;
   }

   //--- Minimal JSON string value extractor (flat key-value JSON)
   string            ExtractJsonString(const string json, const string key) const
   {
      string pattern = "\"" + key + "\"";
      int pos = StringFind(json, pattern);
      if(pos < 0)
         return "";
      int colon = StringFind(json, ":", pos + StringLen(pattern));
      if(colon < 0)
         return "";
      int q1 = StringFind(json, "\"", colon + 1);
      if(q1 < 0)
         return "";
      int q2 = StringFind(json, "\"", q1 + 1);
      if(q2 < 0)
         return "";
      return StringSubstr(json, q1 + 1, q2 - q1 - 1);
   }

   //--- Minimal JSON numeric value extractor (flat key-value JSON)
   string            ExtractJsonToken(const string json, const string key) const
   {
      string pattern = "\"" + key + "\"";
      int pos = StringFind(json, pattern);
      if(pos < 0)
         return "";
      int colon = StringFind(json, ":", pos + StringLen(pattern));
      if(colon < 0)
         return "";
      int start = colon + 1;
      int len = StringLen(json);
      while(start < len)
      {
         ushort ch = StringGetCharacter(json, start);
         if(ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n')
            break;
         start++;
      }
      int end = start;
      while(end < len)
      {
         ushort ch = StringGetCharacter(json, end);
         if(ch == ',' || ch == '}' || ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n')
            break;
         end++;
      }
      return StringSubstr(json, start, end - start);
   }

   bool              ExportRatesCSV(const string rel_path, const ENUM_TIMEFRAMES tf, const int max_bars, int &exported_count)
   {
      exported_count = 0;
      MqlRates rates[];
      ArraySetAsSeries(rates, false); // Chronological oldest -> newest

      int avail = Bars(_Symbol, tf);
      int req_bars = (avail > 1) ? MathMin(max_bars, avail - 1) : max_bars;
      if(req_bars <= 0)
         req_bars = max_bars;

      int copied = CopyRates(_Symbol, tf, 1, req_bars, rates);
      if(copied <= 0 && avail > 1)
         copied = CopyRates(_Symbol, tf, 1, avail - 1, rates);

      int min_required = (tf == PERIOD_H1) ? 100 : 500;
      if(copied < min_required)
      {
         m_last_error = StringFormat("Insufficient %s history for %s (%d bars, need %d)",
                                     EnumToString(tf), _Symbol, copied, min_required);
         return false;
      }

      int fh = FileOpen(rel_path, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Cannot write %s (err=%d)", rel_path, GetLastError());
         return false;
      }

      FileWriteString(fh, "time,open,high,low,close,tick_volume,spread\n");
      int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      if(digits < 0 || digits > 8)
         digits = 5;

      for(int i = 0; i < copied; i++)
      {
         string line = StringFormat("%I64d,%s,%s,%s,%s,%I64d,%d\n",
                                    (long)rates[i].time,
                                    DoubleToString(rates[i].open, digits),
                                    DoubleToString(rates[i].high, digits),
                                    DoubleToString(rates[i].low, digits),
                                    DoubleToString(rates[i].close, digits),
                                    rates[i].tick_volume,
                                    rates[i].spread);
         FileWriteString(fh, line);
      }

      FileClose(fh);
      exported_count = copied;
      return true;
   }

   bool              WriteRequestJson(const long req_id, const int m5_count, const int h1_count)
   {
      if(FileIsExist(OB_TRAIN_STATUS_JSON, FILE_COMMON))
         FileDelete(OB_TRAIN_STATUS_JSON, FILE_COMMON);

      int fh = FileOpen(OB_TRAIN_REQ_JSON, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Cannot write %s (err=%d)", OB_TRAIN_REQ_JSON, GetLastError());
         return false;
      }

      double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      if(point <= 0.0)
         point = 0.00001;

      string sym_token = SanitizeSymbolToken(_Symbol);
      string term_data_path = TerminalInfoString(TERMINAL_DATA_PATH);
      string json = StringFormat(
         "{\n"
         "  \"request_id\": %I64d,\n"
         "  \"symbol\": \"%s\",\n"
         "  \"symbol_token\": \"%s\",\n"
         "  \"point\": %.10g,\n"
         "  \"bars_m5\": %d,\n"
         "  \"bars_h1\": %d,\n"
         "  \"horizon\": %d,\n"
         "  \"m5_csv\": \"%s\",\n"
         "  \"h1_csv\": \"%s\",\n"
         "  \"terminal_data_path\": \"%s\",\n"
         "  \"status\": \"PENDING\"\n"
         "}\n",
         req_id,
         EscapeJsonString(_Symbol),
         EscapeJsonString(sym_token),
         point,
         m5_count,
         h1_count,
         m_horizon,
         "train_m5.csv",
         "train_h1.csv",
         EscapeJsonString(term_data_path));

      FileWriteString(fh, json);
      FileClose(fh);
      return true;
   }

public:
                     CModelTrainer()
   {
      m_status            = TRAIN_IDLE;
      m_status_text       = "Idle";
      m_last_error        = "";
      m_active_request_id = 0;
      m_started_at        = 0;
      m_timeout_sec       = 120;
      m_bars_m5           = 20000;
      m_bars_h1           = 2500;
      m_horizon           = 6;
      m_entry_tf          = PERIOD_M5;
      m_python_path       = "python";
      m_train_script      = "Training\\train_watcher.py";
      m_dir_file          = "";
      m_reg_file          = "";
      m_dir_sha256        = "";
      m_reg_sha256        = "";
      m_dir_acc           = 0.0;
      m_reg_acc           = 0.0;
   }

   void              Configure(const int m5_bars = 20000, const int h1_bars = 2500,
                               const int horizon = 6, const int timeout_sec = 120,
                               const string python_path = "", const string script_path = "",
                               const ENUM_TIMEFRAMES entry_tf = PERIOD_M5)
   {
      m_bars_m5     = MathMax(500, m5_bars);
      m_bars_h1     = MathMax(100, h1_bars);
      m_horizon     = MathMax(1, horizon);
      m_timeout_sec = MathMax(15, timeout_sec);
      m_entry_tf    = (entry_tf == PERIOD_CURRENT) ? Period() : entry_tf;
      if(StringLen(python_path) > 0)
         m_python_path = python_path;
      if(StringLen(script_path) > 0)
         m_train_script = script_path;
   }

   bool              IsBusy() const
   {
      return (m_status == TRAIN_EXPORTING ||
              m_status == TRAIN_WAITING_PYTHON ||
              m_status == TRAIN_TRAINING);
   }

   //--- Trigger data export + async training request
   bool              StartTraining()
   {
      if(MQLInfoInteger(MQL_TESTER))
      {
         m_status      = TRAIN_BLOCKED_TESTER;
         m_status_text = "Blocked in Strategy Tester";
         m_last_error  = "Model training is disabled in Strategy Tester";
         return false;
      }

      if(IsBusy())
      {
         m_last_error = "Training already in progress";
         return false;
      }

      FolderCreate(OB_TRAIN_DIR, FILE_COMMON);

      m_status      = TRAIN_EXPORTING;
      m_status_text = "Exporting bars...";
      m_last_error  = "";

      int m5_count = 0, h1_count = 0;
      if(!ExportRatesCSV(OB_TRAIN_M5_CSV, m_entry_tf, m_bars_m5, m5_count))
      {
         m_status      = TRAIN_ERROR;
         m_status_text = "Export M5 failed";
         return false;
      }
      if(!ExportRatesCSV(OB_TRAIN_H1_CSV, PERIOD_H1, m_bars_h1, h1_count))
      {
         m_status      = TRAIN_ERROR;
         m_status_text = "Export H1 failed";
         return false;
      }

      long req_id = (long)TimeCurrent() * 1000L + (long)(GetTickCount64() % 1000ULL);
      if(!WriteRequestJson(req_id, m5_count, h1_count))
      {
         m_status      = TRAIN_ERROR;
         m_status_text = "Request write failed";
         return false;
      }

      m_active_request_id = req_id;
      m_started_at        = TimeCurrent();
      m_status            = TRAIN_WAITING_PYTHON;

      bool dlls_allowed = (MQLInfoInteger(MQL_DLLS_ALLOWED) != 0) &&
                          (TerminalInfoInteger(TERMINAL_DLLS_ALLOWED) != 0) &&
                          (MQLInfoInteger(MQL_TESTER) == 0);
      if(dlls_allowed)
      {
         string common_files = TerminalInfoString(TERMINAL_COMMONDATA_PATH) + "\\Files";
         string term_data    = TerminalInfoString(TERMINAL_DATA_PATH);
         string params       = "";

         if(StringFind(m_train_script, "train_onnx.py") >= 0)
         {
            double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
            if(point <= 0.0)
               point = 0.00001;
            params = StringFormat(
               "\"%s\" --from-csv --symbol \"%s\" --point %.10g --horizon %d --m5-csv \"%s\\%s\" --h1-csv \"%s\\%s\" --common-files \"%s\" --terminal-data-path \"%s\"",
               m_train_script, _Symbol, point, m_horizon,
               common_files, OB_TRAIN_M5_CSV,
               common_files, OB_TRAIN_H1_CSV,
               common_files, term_data);
         }
         else
         {
            params = StringFormat(
               "\"%s\" --once --common-files \"%s\" --terminal-data-path \"%s\"",
               m_train_script, common_files, term_data);
         }

         long rc = ShellExecuteW(0, "open", m_python_path, params, "", 0);
         if(rc > 32)
         {
            m_status_text = "Launched Python trainer...";
            PrintFormat("[ModelTrainer] Launched Python trainer: %s %s", m_python_path, params);
         }
         else
         {
            m_status_text = StringFormat("Auto-launch failed (rc=%I64d); waiting for watcher", rc);
            PrintFormat("[ModelTrainer] ShellExecuteW failed (rc=%I64d). Waiting for external train_watcher.py.", rc);
         }
      }
      else
      {
         m_status_text = "Waiting for train_watcher.py (DLLs disabled)";
         Print("[ModelTrainer] DLLs disabled; wrote train_request.json. Run Training/train_watcher.py to train.");
      }

      return true;
   }

   //--- Poll train_status.json (call at 1 Hz from OnTimer). Returns true once when DONE.
   bool              Poll(bool &out_just_finished, bool &out_just_failed)
   {
      out_just_finished = false;
      out_just_failed   = false;

      if(MQLInfoInteger(MQL_TESTER) || !IsBusy())
         return false;

      if(m_started_at > 0 && (TimeCurrent() - m_started_at) > m_timeout_sec)
      {
         m_status      = TRAIN_ERROR;
         m_status_text = "Training timeout";
         m_last_error  = "Python trainer timeout (start Training/train_watcher.py)";
         out_just_failed = true;
         return false;
      }

      if(!FileIsExist(OB_TRAIN_STATUS_JSON, FILE_COMMON))
         return false;

      int fh = FileOpen(OB_TRAIN_STATUS_JSON, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE)
         return false;

      string json = "";
      while(!FileIsEnding(fh))
         json += FileReadString(fh) + "\n";
      FileClose(fh);

      string req_tok = ExtractJsonToken(json, "request_id");
      if(StringLen(req_tok) == 0 || StringToInteger(req_tok) != m_active_request_id)
         return false;

      string st = ExtractJsonString(json, "status");
      if(st == "TRAINING")
      {
         m_status      = TRAIN_TRAINING;
         m_status_text = "Training ONNX...";
         return false;
      }
      if(st == "DONE")
      {
         m_dir_file    = ExtractJsonString(json, "dir_file");
         m_reg_file    = ExtractJsonString(json, "reg_file");
         m_dir_sha256  = ExtractJsonString(json, "dir_sha256");
         m_reg_sha256  = ExtractJsonString(json, "reg_sha256");
         string d_acc  = ExtractJsonToken(json, "dir_acc");
         string r_acc  = ExtractJsonToken(json, "reg_acc");
         m_dir_acc     = (StringLen(d_acc) > 0) ? StringToDouble(d_acc) : 0.0;
         m_reg_acc     = (StringLen(r_acc) > 0) ? StringToDouble(r_acc) : 0.0;
         m_status      = TRAIN_READY;
         m_status_text = StringFormat("Done: DirAcc %.1f%% | RegAcc %.1f%%", m_dir_acc * 100.0, m_reg_acc * 100.0);
         m_last_error  = "";
         out_just_finished = true;
         return true;
      }
      if(st == "ERROR")
      {
         string err = ExtractJsonString(json, "error");
         m_status      = TRAIN_ERROR;
         m_status_text = "Training failed";
         m_last_error  = (StringLen(err) > 0) ? err : "Python training failed";
         out_just_failed = true;
         return false;
      }

      return false;
   }

   ENUM_TRAIN_STATUS GetStatus() const      { return m_status; }
   string            GetStatusText() const  { return m_status_text; }
   string            GetLastError() const   { return m_last_error; }
   string            GetDirFile() const     { return m_dir_file; }
   string            GetRegFile() const     { return m_reg_file; }
   string            GetDirSHA256() const   { return m_dir_sha256; }
   string            GetRegSHA256() const   { return m_reg_sha256; }
   double            GetDirAccuracy() const { return m_dir_acc; }
   double            GetRegAccuracy() const { return m_reg_acc; }
};

#endif // __OB_MAAT_AI_MODEL_TRAINER_MQH__
