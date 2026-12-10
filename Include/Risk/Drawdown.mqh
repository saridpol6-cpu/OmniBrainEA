//+------------------------------------------------------------------+
//|                                                     Drawdown.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|     Daily Equity DD, Account Peak-to-Trough DD, & Basket DD      |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_DRAWDOWN_MQH__
#define __OB_MAAT_DRAWDOWN_MQH__

#include "..\Core\Contracts.mqh"

//+------------------------------------------------------------------+
//| Drawdown State Snapshot                                          |
//+------------------------------------------------------------------+
struct DrawdownState
{
   double       daily_start_equity;
   double       daily_peak_equity;
   double       account_peak_equity;
   double       daily_dd_pct;
   double       total_dd_pct;
   double       basket_dd_pct;
   ENUM_DD_BAND band;
   int          last_server_day_key;   // YYYYMMDD
   datetime     last_reset_time;
   bool         emergency_triggered;

   void Reset()
   {
      daily_start_equity  = 0.0;
      daily_peak_equity   = 0.0;
      account_peak_equity = 0.0;
      daily_dd_pct        = 0.0;
      total_dd_pct        = 0.0;
      basket_dd_pct       = 0.0;
      band                = DD_NORMAL;
      last_server_day_key = 0;
      last_reset_time     = 0;
      emergency_triggered = false;
   }
};

//+------------------------------------------------------------------+
//| CDrawdownControl: Deterministic Multi-Tier Drawdown Monitor      |
//+------------------------------------------------------------------+
class CDrawdownControl
{
private:
   DrawdownState m_state;
   double        m_max_daily_dd_pct;
   double        m_max_total_dd_pct;
   double        m_max_basket_dd_pct;

   static int ComputeServerDayKey(const datetime server_time)
   {
      MqlDateTime dt;
      TimeToStruct(server_time, dt);
      return (dt.year * 10000) + (dt.mon * 100) + dt.day;
   }

public:
   CDrawdownControl()
   {
      m_state.Reset();
      m_max_daily_dd_pct  = 3.0;
      m_max_total_dd_pct  = 8.0;
      m_max_basket_dd_pct = 4.0;
   }

   void Init(const double max_daily_dd_pct,
             const double max_total_dd_pct,
             const double max_basket_dd_pct,
             const double initial_equity = 0.0)
   {
      m_max_daily_dd_pct  = MathMax(0.25, max_daily_dd_pct);
      m_max_total_dd_pct  = MathMax(0.50, max_total_dd_pct);
      m_max_basket_dd_pct = MathMax(0.25, max_basket_dd_pct);

      double eq = (initial_equity > 0.0) ? initial_equity : AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq <= 0.0)
         eq = AccountInfoDouble(ACCOUNT_BALANCE);

      m_state.Reset();
      m_state.daily_start_equity  = eq;
      m_state.daily_peak_equity   = eq;
      m_state.account_peak_equity = eq;
      m_state.last_server_day_key = ComputeServerDayKey(TimeTradeServer());
      m_state.last_reset_time     = TimeTradeServer();
   }

   void RestorePersisted(const double daily_start_eq,
                         const double daily_peak_eq,
                         const double acct_peak_eq,
                         const int server_day_key,
                         const bool emergency_triggered)
   {
      const double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      const datetime now = TimeTradeServer();
      const int today = ComputeServerDayKey(now);

      if(acct_peak_eq > 0.0)
         m_state.account_peak_equity = MathMax(m_state.account_peak_equity, acct_peak_eq);

      if(server_day_key == today && daily_start_eq > 0.0)
      {
         m_state.daily_start_equity  = daily_start_eq;
         m_state.daily_peak_equity   = MathMax(daily_peak_eq, MathMax(daily_start_eq, eq));
         m_state.last_server_day_key = today;
      }

      if(emergency_triggered)
      {
         m_state.emergency_triggered = true;
         m_state.band                = DD_EMERGENCY;
      }

      BasketSummary empty_basket;
      empty_basket.Reset();
      Update(empty_basket, now);
   }

   void ConfigureLimits(const double max_daily_dd_pct,
                        const double max_total_dd_pct,
                        const double max_basket_dd_pct)
   {
      m_max_daily_dd_pct  = MathMax(0.25, max_daily_dd_pct);
      m_max_total_dd_pct  = MathMax(0.50, max_total_dd_pct);
      m_max_basket_dd_pct = MathMax(0.25, max_basket_dd_pct);
   }

   void ResetDailyStats()
   {
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq <= 0.0)
         eq = AccountInfoDouble(ACCOUNT_BALANCE);

      m_state.daily_start_equity  = eq;
      m_state.daily_peak_equity   = eq;
      m_state.daily_dd_pct        = 0.0;
      m_state.last_server_day_key = ComputeServerDayKey(TimeTradeServer());
      m_state.last_reset_time     = TimeTradeServer();
   }

   void ClearEmergency()
   {
      m_state.emergency_triggered = false;
   }

   void Update(const BasketSummary &basket, const datetime server_time)
   {
      const double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq <= 0.0)
         return;

      // Initialize peaks if zero
      if(m_state.daily_start_equity <= 0.0)
         m_state.daily_start_equity = eq;
      if(m_state.daily_peak_equity <= 0.0)
         m_state.daily_peak_equity = eq;
      if(m_state.account_peak_equity <= 0.0)
         m_state.account_peak_equity = eq;

      // Server-day rollover check
      const int day_key = ComputeServerDayKey(server_time > 0 ? server_time : TimeTradeServer());
      if(m_state.last_server_day_key != 0 && day_key != m_state.last_server_day_key)
      {
         m_state.daily_start_equity  = eq;
         m_state.daily_peak_equity   = eq;
         m_state.daily_dd_pct        = 0.0;
         m_state.last_server_day_key = day_key;
         m_state.last_reset_time     = server_time;
      }
      else if(m_state.last_server_day_key == 0)
      {
         m_state.last_server_day_key = day_key;
      }

      // Update peaks
      if(eq > m_state.daily_peak_equity)
         m_state.daily_peak_equity = eq;
      if(eq > m_state.account_peak_equity)
         m_state.account_peak_equity = eq;

      // Compute Daily Equity DD (from daily peak/start, whichever is higher)
      const double daily_ref = MathMax(m_state.daily_start_equity, m_state.daily_peak_equity);
      if(daily_ref > 0.0 && eq < daily_ref)
         m_state.daily_dd_pct = ((daily_ref - eq) / daily_ref) * 100.0;
      else
         m_state.daily_dd_pct = 0.0;

      // Compute Account Peak-to-Trough DD
      if(m_state.account_peak_equity > 0.0 && eq < m_state.account_peak_equity)
         m_state.total_dd_pct = ((m_state.account_peak_equity - eq) / m_state.account_peak_equity) * 100.0;
      else
         m_state.total_dd_pct = 0.0;

      // Basket DD (strictly _Symbol + Magic basket floating loss)
      m_state.basket_dd_pct = (basket.is_active && basket.basket_dd_pct > 0.0) ? basket.basket_dd_pct : 0.0;

      // Evaluate worst ratio against hard limits
      const double daily_ratio  = m_state.daily_dd_pct / m_max_daily_dd_pct;
      const double total_ratio  = m_state.total_dd_pct / m_max_total_dd_pct;
      const double basket_ratio = m_state.basket_dd_pct / m_max_basket_dd_pct;
      const double worst_ratio  = MathMax(daily_ratio, MathMax(total_ratio, basket_ratio));

      if(worst_ratio >= 1.0 || m_state.emergency_triggered)
      {
         m_state.band = DD_EMERGENCY;
         m_state.emergency_triggered = true;
      }
      else if(worst_ratio >= 0.75)
      {
         m_state.band = DD_CRITICAL;
      }
      else if(worst_ratio >= 0.50)
      {
         m_state.band = DD_DEFENSE;
      }
      else
      {
         m_state.band = DD_NORMAL;
      }
   }

   double GetRiskScaleFactor() const
   {
      switch(m_state.band)
      {
         case DD_NORMAL:    return 1.00;
         case DD_DEFENSE:   return 0.50;
         case DD_CRITICAL:  return 0.00;
         case DD_EMERGENCY: return 0.00;
         default:           return 0.00;
      }
   }

   DrawdownState GetState() const       { return m_state; }
   ENUM_DD_BAND  GetBand() const        { return m_state.band; }
   double        GetDailyDDPct() const  { return m_state.daily_dd_pct; }
   double        GetTotalDDPct() const  { return m_state.total_dd_pct; }
   double        GetBasketDDPct() const { return m_state.basket_dd_pct; }
   bool          IsEmergency() const    { return (m_state.band == DD_EMERGENCY || m_state.emergency_triggered); }
};

#endif // __OB_MAAT_DRAWDOWN_MQH__
