//+------------------------------------------------------------------+
//|                                                       System.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Core System Lifecycle, Safe Mode & Config Clamping       |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_SYSTEM_MQH__
#define __OB_MAAT_SYSTEM_MQH__

#include "Contracts.mqh"

class CSystemManager
{
private:
   SystemInputConfig     m_config;
   ENUM_SYSTEM_STATUS    m_status;
   bool                  m_safe_mode;
   ENUM_SAFE_MODE_REASON m_safe_reason;
   string                m_safe_detail;
   bool                  m_emergency_stop;
   int                   m_consecutive_errors;
   datetime              m_init_time;

   double ClampDouble(const double val, const double min_v, const double max_v) const
   {
      if(val < min_v) return min_v;
      if(val > max_v) return max_v;
      return val;
   }

   int ClampInt(const int val, const int min_v, const int max_v) const
   {
      if(val < min_v) return min_v;
      if(val > max_v) return max_v;
      return val;
   }

public:
   CSystemManager()
   {
      m_config.Reset();
      m_status             = STATUS_NOT_VALIDATED;
      m_safe_mode          = false;
      m_safe_reason        = SAFE_NONE;
      m_safe_detail        = "";
      m_emergency_stop     = false;
      m_consecutive_errors = 0;
      m_init_time          = 0;
   }

   void Init(const SystemInputConfig &raw_cfg)
   {
      m_config = raw_cfg;

      // Clamp all numeric risk & operational inputs to hard safe bounds
      if(m_config.magic_number <= 0)
         m_config.magic_number = OB_DEFAULT_MAGIC_NUMBER;

      m_config.risk_per_trade_pct     = ClampDouble(m_config.risk_per_trade_pct, 0.05, 5.0);
      m_config.max_daily_dd_pct       = ClampDouble(m_config.max_daily_dd_pct, 0.5, 20.0);
      m_config.max_total_dd_pct       = ClampDouble(m_config.max_total_dd_pct, 1.0, 50.0);
      m_config.max_basket_dd_pct      = ClampDouble(m_config.max_basket_dd_pct, 0.5, 25.0);
      m_config.max_spread_points      = ClampDouble(m_config.max_spread_points, 1.0, 10000.0);
      m_config.max_grid_levels        = ClampInt(m_config.max_grid_levels, 0, 10);
      m_config.max_hedge_ratio        = ClampDouble(m_config.max_hedge_ratio, 0.0, 1.0);
      m_config.max_quote_age_sec      = ClampInt(m_config.max_quote_age_sec, 2, 300);
      m_config.max_consecutive_errors = ClampInt(m_config.max_consecutive_errors, 1, 20);

      m_safe_mode          = false;
      m_safe_reason        = SAFE_NONE;
      m_safe_detail        = "";
      m_emergency_stop     = false;
      m_consecutive_errors = 0;
      m_init_time          = TimeCurrent();

      // Validate trading mode against actual MT5 account type
      ENUM_ACCOUNT_TRADE_MODE acct_mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
      if(m_config.trading_mode == MODE_DEMO && acct_mode == ACCOUNT_TRADE_MODE_REAL)
      {
         TriggerSafeMode(SAFE_STATE_UNCERTAIN, "MODE_DEMO selected on REAL account");
         m_status = STATUS_BLOCKED;
         return;
      }
      if(m_config.trading_mode == MODE_LIVE && acct_mode != ACCOUNT_TRADE_MODE_REAL)
      {
         // Downgrade safely to SCAN_ONLY if LIVE requested on non-real account
         m_config.trading_mode = MODE_SCAN_ONLY;
         m_config.allow_new_entries = false;
      }

      m_status = (m_config.trading_mode == MODE_SCAN_ONLY) ? STATUS_INACTIVE : STATUS_ACTIVE;
   }

   void TriggerSafeMode(const ENUM_SAFE_MODE_REASON reason, const string detail = "")
   {
      if(reason == SAFE_NONE)
         return;
      m_safe_mode   = true;
      m_safe_reason = reason;
      m_safe_detail = detail;
      m_status      = STATUS_BLOCKED;
   }

   bool ClearSafeMode(const bool force = false)
   {
      if(m_emergency_stop && !force)
         return false;
      if(m_safe_reason == SAFE_MAGIC_CONFLICT || m_safe_reason == SAFE_MISSING_SPEC)
         return false;
      m_safe_mode          = false;
      m_safe_reason        = SAFE_NONE;
      m_safe_detail        = "";
      m_consecutive_errors = 0;
      m_status = (m_config.trading_mode == MODE_SCAN_ONLY) ? STATUS_INACTIVE : STATUS_ACTIVE;
      return true;
   }

   void SetEmergencyStop(const bool active)
   {
      m_emergency_stop = active;
      if(active)
      {
         m_config.allow_new_entries = false;
         TriggerSafeMode(SAFE_MANUAL, "Emergency Stop engaged");
      }
   }

   void RecordError()
   {
      m_consecutive_errors++;
      if(m_consecutive_errors >= m_config.max_consecutive_errors)
         TriggerSafeMode(SAFE_REPEATED_ERRORS, "Consecutive execution/runtime errors exceeded limit");
   }

   void ResetErrors()
   {
      m_consecutive_errors = 0;
   }

   void SetAllowNewEntries(const bool allow) { m_config.allow_new_entries = allow; }
   void SetUseGrid(const bool use_grid)      { m_config.use_grid = use_grid; }
   void SetUseHedge(const bool use_hedge)    { m_config.use_hedge = use_hedge; }
   void SetStatus(const ENUM_SYSTEM_STATUS s){ m_status = s; }

   bool IsTradingModeLiveOrDemo() const
   {
      return (m_config.trading_mode == MODE_DEMO || m_config.trading_mode == MODE_LIVE);
   }

   bool IsTerminalTradeAllowed() const
   {
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
         return false;
      if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
         return false;
      return true;
   }

   bool IsNewEntriesAllowed() const
   {
      if(m_safe_mode || m_emergency_stop)
         return false;
      if(!IsTradingModeLiveOrDemo())
         return false;
      if(!m_config.allow_new_entries)
         return false;
      if(!IsTerminalTradeAllowed())
         return false;
      return true;
   }

   SystemInputConfig     GetConfig()            const { return m_config; }
   ENUM_SYSTEM_STATUS    GetStatus()            const { return m_status; }
   bool                  IsSafeMode()           const { return m_safe_mode; }
   ENUM_SAFE_MODE_REASON GetSafeModeReason()    const { return m_safe_reason; }
   string                GetSafeModeDetail()    const { return m_safe_detail; }
   bool                  IsEmergencyStopped()   const { return m_emergency_stop; }
   int                   GetConsecutiveErrors() const { return m_consecutive_errors; }
   long                  GetMagicNumber()       const { return m_config.magic_number; }
   ENUM_TRADING_MODE     GetTradingMode()       const { return m_config.trading_mode; }
};

#endif // __OB_MAAT_SYSTEM_MQH__
