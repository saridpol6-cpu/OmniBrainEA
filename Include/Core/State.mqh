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
   string   m_gv_daily_day_key;

   double   m_equity_hwm;
   double   m_daily_start_equity;
   int      m_server_day_yyyymmdd;
   double   m_max_basket_dd_pct;
   bool     m_initialized;

   int GetServerDayYYYYMMDD() const
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      return (dt.year * 10000 + dt.mon * 100 + dt.day);
   }

   void PersistState() const
   {
      if(!m_initialized)
         return;
      GlobalVariableSet(m_gv_hwm_key, m_equity_hwm);
      GlobalVariableSet(m_gv_daily_eq_key, m_daily_start_equity);
      GlobalVariableSet(m_gv_daily_day_key, (double)m_server_day_yyyymmdd);
   }

public:
   CStateManager()
   {
      m_account_login       = 0;
      m_symbol              = _Symbol;
      m_magic               = OB_DEFAULT_MAGIC_NUMBER;
      m_gv_hwm_key          = "";
      m_gv_daily_eq_key     = "";
      m_gv_daily_day_key    = "";
      m_equity_hwm          = 0.0;
      m_daily_start_equity  = 0.0;
      m_server_day_yyyymmdd = 0;
      m_max_basket_dd_pct   = 0.0;
      m_initialized         = false;
   }

   bool Init(const string symbol, const long magic)
   {
      m_account_login = AccountInfoInteger(ACCOUNT_LOGIN);
      m_symbol        = symbol;
      m_magic         = magic;

      string prefix      = StringFormat("OBMAAT_ST_%I64d_%s_%I64d", m_account_login, m_symbol, m_magic);
      m_gv_hwm_key       = prefix + "_HWM";
      m_gv_daily_eq_key  = prefix + "_DEQ";
      m_gv_daily_day_key = prefix + "_DAY";

      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      double base_eq = (eq > 0.0) ? eq : bal;
      int today = GetServerDayYYYYMMDD();

      if(GlobalVariableCheck(m_gv_hwm_key))
         m_equity_hwm = MathMax(GlobalVariableGet(m_gv_hwm_key), base_eq);
      else
         m_equity_hwm = base_eq;

      if(GlobalVariableCheck(m_gv_daily_day_key) && GlobalVariableCheck(m_gv_daily_eq_key))
      {
         int saved_day = (int)GlobalVariableGet(m_gv_daily_day_key);
         if(saved_day == today)
            m_daily_start_equity = MathMax(0.01, GlobalVariableGet(m_gv_daily_eq_key));
         else
            m_daily_start_equity = MathMax(eq, bal);
      }
      else
      {
         m_daily_start_equity = MathMax(eq, bal);
      }

      m_server_day_yyyymmdd = today;
      m_initialized = true;
      PersistState();
      return true;
   }

   void UpdateEquityAndRollover()
   {
      if(!m_initialized)
         return;

      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      int today  = GetServerDayYYYYMMDD();
      bool changed = false;

      if(today != m_server_day_yyyymmdd)
      {
         m_server_day_yyyymmdd = today;
         m_daily_start_equity  = MathMax(eq, bal);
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

   void ResetDailyStats()
   {
      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      m_daily_start_equity  = MathMax(eq, bal);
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
   int    GetServerDay()         const { return m_server_day_yyyymmdd; }
};

#endif // __OB_MAAT_STATE_MQH__
