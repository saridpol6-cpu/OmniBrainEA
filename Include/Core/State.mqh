//+------------------------------------------------------------------+
//|                                                        State.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|    Server-Truth Reconciliation & Persistent Daily/HWM State      |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_STATE_MQH__
#define __OB_MAAT_STATE_MQH__

#include "Contracts.mqh"

class CStateManager
{
private:
   long     m_account_login;
   string   m_symbol;
   long     m_magic;

   string   m_gv_hwm_key;
   string   m_gv_daily_eq_key;
   string   m_gv_daily_peak_key;
   string   m_gv_daily_day_key;
   string   m_gv_dd_emg_key;
   string   m_gv_safe_mode_key;
   string   m_gv_safe_reason_key;
   string   m_gv_consec_err_key;
   string   m_state_file_rel;

   double   m_equity_hwm;
   double   m_daily_start_equity;
   double   m_daily_peak_equity;
   int      m_server_day_yyyymmdd;
   bool     m_dd_emergency_latched;
   bool     m_safe_mode_latched;
   int      m_safe_reason_latched;
   int      m_consecutive_errors;
   double   m_max_basket_dd_pct;
   bool     m_initialized;

   int GetServerDayYYYYMMDD(const datetime server_time = 0) const
   {
      datetime t = (server_time > 0) ? server_time : TimeTradeServer();
      if(t <= 0)
         t = TimeCurrent();
      MqlDateTime dt;
      TimeToStruct(t, dt);
      return (dt.year * 10000 + dt.mon * 100 + dt.day);
   }

   bool WriteStateFileAtomic() const
   {
      if(!m_initialized || m_state_file_rel == "")
         return false;

      FolderCreate("OmniBrain", 0);
      const string tmp_rel = m_state_file_rel + ".tmp";
      const int fh = FileOpen(tmp_rel, FILE_WRITE | FILE_TXT | FILE_ANSI);
      if(fh == INVALID_HANDLE)
         return false;

      FileWriteString(fh, "version=2\n");
      FileWriteString(fh, StringFormat("account=%I64d\n", m_account_login));
      FileWriteString(fh, StringFormat("hwm=%.8f\n", m_equity_hwm));
      FileWriteString(fh, StringFormat("daily_start=%.8f\n", m_daily_start_equity));
      FileWriteString(fh, StringFormat("daily_peak=%.8f\n", m_daily_peak_equity));
      FileWriteString(fh, StringFormat("server_day=%d\n", m_server_day_yyyymmdd));
      FileWriteString(fh, StringFormat("dd_emergency=%d\n", m_dd_emergency_latched ? 1 : 0));
      FileWriteString(fh, StringFormat("safe_mode=%d\n", m_safe_mode_latched ? 1 : 0));
      FileWriteString(fh, StringFormat("safe_reason=%d\n", m_safe_reason_latched));
      FileWriteString(fh, StringFormat("consec_errors=%d\n", m_consecutive_errors));
      FileFlush(fh);
      FileClose(fh);

      if(!FileMove(tmp_rel, 0, m_state_file_rel, FILE_REWRITE))
      {
         FileDelete(tmp_rel);
         return false;
      }
      return true;
   }

   bool ReadStateFile(double &out_hwm,
                      double &out_daily_start,
                      double &out_daily_peak,
                      int &out_day,
                      bool &out_dd_emg,
                      bool &out_safe_mode,
                      int &out_safe_reason,
                      int &out_consec_err) const
   {
      out_hwm         = 0.0;
      out_daily_start = 0.0;
      out_daily_peak  = 0.0;
      out_day         = 0;
      out_dd_emg      = false;
      out_safe_mode   = false;
      out_safe_reason = 0;
      out_consec_err  = 0;

      if(m_state_file_rel == "" || !FileIsExist(m_state_file_rel))
         return false;

      const int fh = FileOpen(m_state_file_rel, FILE_READ | FILE_TXT | FILE_ANSI);
      if(fh == INVALID_HANDLE)
         return false;

      while(!FileIsEnding(fh))
      {
         string line = FileReadString(fh);
         int eq_pos = StringFind(line, "=");
         if(eq_pos <= 0)
            continue;
         string k = StringSubstr(line, 0, eq_pos);
         string v = StringSubstr(line, eq_pos + 1);
         if(k == "hwm")                out_hwm         = StringToDouble(v);
         else if(k == "daily_start")   out_daily_start = StringToDouble(v);
         else if(k == "daily_peak")    out_daily_peak  = StringToDouble(v);
         else if(k == "server_day")    out_day         = (int)StringToInteger(v);
         else if(k == "dd_emergency")  out_dd_emg      = (StringToInteger(v) != 0);
         else if(k == "safe_mode")     out_safe_mode   = (StringToInteger(v) != 0);
         else if(k == "safe_reason")   out_safe_reason = (int)StringToInteger(v);
         else if(k == "consec_errors") out_consec_err  = (int)StringToInteger(v);
      }
      FileClose(fh);
      return true;
   }

   void PersistState() const
   {
      if(!m_initialized)
         return;
      GlobalVariableSet(m_gv_hwm_key, m_equity_hwm);
      GlobalVariableSet(m_gv_daily_eq_key, m_daily_start_equity);
      GlobalVariableSet(m_gv_daily_peak_key, m_daily_peak_equity);
      GlobalVariableSet(m_gv_daily_day_key, (double)m_server_day_yyyymmdd);
      GlobalVariableSet(m_gv_dd_emg_key, m_dd_emergency_latched ? 1.0 : 0.0);
      GlobalVariableSet(m_gv_safe_mode_key, m_safe_mode_latched ? 1.0 : 0.0);
      GlobalVariableSet(m_gv_safe_reason_key, (double)m_safe_reason_latched);
      GlobalVariableSet(m_gv_consec_err_key, (double)m_consecutive_errors);
      GlobalVariablesFlush();
      WriteStateFileAtomic();
   }

public:
   CStateManager()
   {
      m_account_login        = 0;
      m_symbol               = _Symbol;
      m_magic                = OB_DEFAULT_MAGIC_NUMBER;
      m_gv_hwm_key           = "";
      m_gv_daily_eq_key      = "";
      m_gv_daily_peak_key    = "";
      m_gv_daily_day_key     = "";
      m_gv_dd_emg_key        = "";
      m_gv_safe_mode_key     = "";
      m_gv_safe_reason_key   = "";
      m_gv_consec_err_key    = "";
      m_state_file_rel       = "";
      m_equity_hwm           = 0.0;
      m_daily_start_equity   = 0.0;
      m_daily_peak_equity    = 0.0;
      m_server_day_yyyymmdd  = 0;
      m_dd_emergency_latched = false;
      m_safe_mode_latched    = false;
      m_safe_reason_latched  = 0;
      m_consecutive_errors   = 0;
      m_max_basket_dd_pct    = 0.0;
      m_initialized          = false;
   }

   bool Init(const string symbol, const long magic)
   {
      m_account_login = AccountInfoInteger(ACCOUNT_LOGIN);
      m_symbol        = symbol;
      m_magic         = magic;

      // Account-level keys for equity/drawdown/emergency state (shared across charts on same account)
      string acct_prefix     = StringFormat("OBMAAT_ACCT_%I64d", m_account_login);
      string inst_prefix     = StringFormat("OBMAAT_ST_%I64d_%s_%I64d", m_account_login, m_symbol, m_magic);
      m_gv_hwm_key           = acct_prefix + "_HWM";
      m_gv_daily_eq_key      = acct_prefix + "_DEQ";
      m_gv_daily_peak_key    = acct_prefix + "_DPEQ";
      m_gv_daily_day_key     = acct_prefix + "_DAY";
      m_gv_dd_emg_key        = acct_prefix + "_EMG";
      m_gv_safe_mode_key     = inst_prefix + "_SM";
      m_gv_safe_reason_key   = inst_prefix + "_SMR";
      m_gv_consec_err_key    = inst_prefix + "_ERR";
      m_state_file_rel       = StringFormat("OmniBrain\\state_%I64d_%I64d.dat", m_account_login, m_magic);

      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      double base_eq = (eq > 0.0) ? eq : bal;
      int today = GetServerDayYYYYMMDD();

      double f_hwm = 0.0, f_dstart = 0.0, f_dpeak = 0.0;
      int f_day = 0, f_sreason = 0, f_cerr = 0;
      bool f_emg = false, f_sm = false;
      const bool has_file = ReadStateFile(f_hwm, f_dstart, f_dpeak, f_day, f_emg, f_sm, f_sreason, f_cerr);

      // Restore Account Peak Equity (HWM) - never lower than persisted or current equity
      double gv_hwm = GlobalVariableCheck(m_gv_hwm_key) ? GlobalVariableGet(m_gv_hwm_key) : 0.0;
      // Backward compatibility: migrate legacy per-symbol+magic HWM if present
      string legacy_hwm_key = inst_prefix + "_HWM";
      if(GlobalVariableCheck(legacy_hwm_key))
         gv_hwm = MathMax(gv_hwm, GlobalVariableGet(legacy_hwm_key));
      m_equity_hwm = MathMax(base_eq, MathMax(gv_hwm, f_hwm));

      // Restore Daily Start Equity & Daily Peak Equity for matching server day
      int gv_day = GlobalVariableCheck(m_gv_daily_day_key) ? (int)GlobalVariableGet(m_gv_daily_day_key) : 0;
      double gv_deq = GlobalVariableCheck(m_gv_daily_eq_key) ? GlobalVariableGet(m_gv_daily_eq_key) : 0.0;
      double gv_dpeq = GlobalVariableCheck(m_gv_daily_peak_key) ? GlobalVariableGet(m_gv_daily_peak_key) : 0.0;

      if(gv_day == today && gv_deq > 0.0)
      {
         m_daily_start_equity = gv_deq;
         m_daily_peak_equity  = MathMax(base_eq, MathMax(gv_dpeq, gv_deq));
      }
      else if(has_file && f_day == today && f_dstart > 0.0)
      {
         m_daily_start_equity = f_dstart;
         m_daily_peak_equity  = MathMax(base_eq, MathMax(f_dpeak, f_dstart));
      }
      else
      {
         m_daily_start_equity = MathMax(eq, bal);
         m_daily_peak_equity  = m_daily_start_equity;
      }

      if(has_file && f_day == today)
         m_daily_peak_equity = MathMax(m_daily_peak_equity, f_dpeak);

      // Restore latched DD Emergency & Safe Mode / Error counters
      bool gv_emg = GlobalVariableCheck(m_gv_dd_emg_key) ? (GlobalVariableGet(m_gv_dd_emg_key) > 0.5) : false;
      m_dd_emergency_latched = (gv_emg || f_emg);

      bool gv_sm = GlobalVariableCheck(m_gv_safe_mode_key) ? (GlobalVariableGet(m_gv_safe_mode_key) > 0.5) : false;
      int gv_sr  = GlobalVariableCheck(m_gv_safe_reason_key) ? (int)GlobalVariableGet(m_gv_safe_reason_key) : 0;
      int gv_err = GlobalVariableCheck(m_gv_consec_err_key) ? (int)GlobalVariableGet(m_gv_consec_err_key) : 0;

      m_safe_mode_latched   = (gv_sm || f_sm);
      m_safe_reason_latched = (gv_sm ? gv_sr : (f_sm ? f_sreason : 0));
      m_consecutive_errors  = MathMax(gv_err, f_cerr);

      m_server_day_yyyymmdd = today;
      m_initialized = true;
      PersistState();
      return true;
   }

   void UpdateEquityAndRollover(const datetime server_time = 0)
   {
      if(!m_initialized)
         return;

      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      int today  = GetServerDayYYYYMMDD(server_time);
      bool changed = false;

      if(today != m_server_day_yyyymmdd)
      {
         m_server_day_yyyymmdd = today;
         m_daily_start_equity  = MathMax(eq, bal);
         m_daily_peak_equity   = m_daily_start_equity;
         changed = true;
      }

      if(eq > m_daily_peak_equity)
      {
         m_daily_peak_equity = eq;
         changed = true;
      }

      if(eq > m_equity_hwm)
      {
         m_equity_hwm = eq;
         changed = true;
      }

      if(changed)
         PersistState();
   }

   void SetDrawdownSnapshot(const double daily_start_eq,
                            const double daily_peak_eq,
                            const double acct_peak_eq,
                            const int server_day_key,
                            const bool emergency_triggered)
   {
      if(!m_initialized)
         return;

      bool changed = false;
      if(daily_start_eq > 0.0 && MathAbs(daily_start_eq - m_daily_start_equity) > 1e-6)
      {
         m_daily_start_equity = daily_start_eq;
         changed = true;
      }
      if(daily_peak_eq > 0.0 && MathAbs(daily_peak_eq - m_daily_peak_equity) > 1e-6)
      {
         m_daily_peak_equity = daily_peak_eq;
         changed = true;
      }
      if(acct_peak_eq > 0.0 && MathAbs(acct_peak_eq - m_equity_hwm) > 1e-6)
      {
         m_equity_hwm = acct_peak_eq;
         changed = true;
      }
      if(server_day_key > 0 && server_day_key != m_server_day_yyyymmdd)
      {
         m_server_day_yyyymmdd = server_day_key;
         changed = true;
      }
      if(emergency_triggered != m_dd_emergency_latched)
      {
         m_dd_emergency_latched = emergency_triggered;
         changed = true;
      }
      if(changed)
         PersistState();
   }

   void SetLatchedSafeAndErrors(const bool safe_mode,
                                const int safe_reason,
                                const int consecutive_errors)
   {
      if(!m_initialized)
         return;

      if(safe_mode != m_safe_mode_latched ||
         safe_reason != m_safe_reason_latched ||
         consecutive_errors != m_consecutive_errors)
      {
         m_safe_mode_latched   = safe_mode;
         m_safe_reason_latched = safe_reason;
         m_consecutive_errors  = MathMax(0, consecutive_errors);
         PersistState();
      }
   }

   void ResetDailyStats()
   {
      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      m_daily_start_equity  = MathMax(eq, bal);
      m_daily_peak_equity   = m_daily_start_equity;
      m_server_day_yyyymmdd = GetServerDayYYYYMMDD();
      PersistState();
   }

   double GetDailyDrawdownPct() const
   {
      if(m_daily_start_equity <= 0.0)
         return 0.0;
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq >= m_daily_start_equity)
         return 0.0;
      return ((m_daily_start_equity - eq) / m_daily_start_equity) * 100.0;
   }

   double GetTotalDrawdownPct() const
   {
      if(m_equity_hwm <= 0.0)
         return 0.0;
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq >= m_equity_hwm)
         return 0.0;
      return ((m_equity_hwm - eq) / m_equity_hwm) * 100.0;
   }

   // Strictly reconciles open positions on _Symbol + magic_number from MT5 server truth
   void ReconcileWithServer(PositionSummary &pos_out, BasketSummary &basket_out)
   {
      pos_out.Reset();
      basket_out.Reset();

      double sum_buy_px_vol  = 0.0;
      double sum_sell_px_vol = 0.0;
      datetime oldest_t = 0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;

         string sym = PositionGetString(POSITION_SYMBOL);
         long   mag = PositionGetInteger(POSITION_MAGIC);
         if(sym != m_symbol || mag != m_magic)
            continue;

         ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double vol    = PositionGetDouble(POSITION_VOLUME);
         double price  = PositionGetDouble(POSITION_PRICE_OPEN);
         double profit = PositionGetDouble(POSITION_PROFIT);
         double swap   = PositionGetDouble(POSITION_SWAP);
         datetime ot   = (datetime)PositionGetInteger(POSITION_TIME);

         pos_out.total_count++;
         pos_out.floating_profit += profit;
         pos_out.floating_swap   += swap;

         if(ptype == POSITION_TYPE_BUY)
         {
            pos_out.buy_count++;
            pos_out.buy_volume += vol;
            sum_buy_px_vol     += price * vol;
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            pos_out.sell_count++;
            pos_out.sell_volume += vol;
            sum_sell_px_vol     += price * vol;
         }

         if(oldest_t == 0 || ot < oldest_t)
         {
            oldest_t = ot;
            pos_out.oldest_ticket = ticket;
         }
         if(ot >= pos_out.last_open_time)
         {
            pos_out.last_open_time = ot;
            pos_out.newest_ticket  = ticket;
         }
      }

      if(pos_out.buy_volume > 0.0)
         pos_out.avg_buy_price = sum_buy_px_vol / pos_out.buy_volume;
      if(pos_out.sell_volume > 0.0)
         pos_out.avg_sell_price = sum_sell_px_vol / pos_out.sell_volume;

      pos_out.net_volume       = pos_out.buy_volume - pos_out.sell_volume;
      pos_out.net_floating_pnl = pos_out.floating_profit + pos_out.floating_swap + pos_out.floating_commission;
      pos_out.last_sync_time   = TimeCurrent();

      // Populate BasketSummary from server truth
      if(pos_out.total_count > 0)
      {
         basket_out.is_active           = true;
         basket_out.total_volume        = pos_out.buy_volume + pos_out.sell_volume;
         basket_out.net_exposure_volume = pos_out.net_volume;
         basket_out.basket_pnl          = pos_out.net_floating_pnl;
         basket_out.opened_at           = oldest_t;

         if(pos_out.buy_volume >= pos_out.sell_volume)
         {
            basket_out.primary_direction = DIR_BUY;
            basket_out.grid_levels       = pos_out.buy_count;
            basket_out.hedge_active      = (pos_out.sell_count > 0);
            basket_out.hedge_volume      = pos_out.sell_volume;
         }
         else
         {
            basket_out.primary_direction = DIR_SELL;
            basket_out.grid_levels       = pos_out.sell_count;
            basket_out.hedge_active      = (pos_out.buy_count > 0);
            basket_out.hedge_volume      = pos_out.buy_volume;
         }

         double eq = AccountInfoDouble(ACCOUNT_EQUITY);
         if(eq > 0.0 && basket_out.basket_pnl < 0.0)
            basket_out.basket_dd_pct = (-basket_out.basket_pnl / eq) * 100.0;
         if(basket_out.basket_dd_pct > m_max_basket_dd_pct)
            m_max_basket_dd_pct = basket_out.basket_dd_pct;
         basket_out.max_basket_dd_pct = m_max_basket_dd_pct;
      }
      else
      {
         m_max_basket_dd_pct = 0.0;
      }
   }

   double GetEquityHWM()         const { return m_equity_hwm; }
   double GetDailyStartEquity()  const { return m_daily_start_equity; }
   double GetDailyPeakEquity()   const { return m_daily_peak_equity; }
   int    GetServerDay()         const { return m_server_day_yyyymmdd; }
   bool   IsDDEmergencyLatched() const { return m_dd_emergency_latched; }
   bool   IsSafeModeLatched()    const { return m_safe_mode_latched; }
   int    GetSafeReasonLatched() const { return m_safe_reason_latched; }
   int    GetConsecutiveErrors() const { return m_consecutive_errors; }
};

#endif // __OB_MAAT_STATE_MQH__
