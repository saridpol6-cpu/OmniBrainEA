//+------------------------------------------------------------------+
//|                                                       Basket.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      _Symbol + Magic Basket Aggregation, Breakeven & DD Metrics  |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_BASKET_MQH__
#define __OB_MAAT_BASKET_MQH__

#include "..\Core\Contracts.mqh"
#include "Position.mqh"

//+------------------------------------------------------------------+
//| CBasketTracker: Aggregates _Symbol + Magic Basket State          |
//+------------------------------------------------------------------+
class CBasketTracker
{
private:
   double   m_max_basket_dd_pct;
   datetime m_basket_opened_at;

public:
   CBasketTracker()
   {
      m_max_basket_dd_pct = 0.0;
      m_basket_opened_at  = 0;
   }

   void Reset()
   {
      m_max_basket_dd_pct = 0.0;
      m_basket_opened_at  = 0;
   }

   void Update(const CPositionTracker &tracker,
               const PositionSummary &pos,
               const SymbolSpecInfo &spec,
               const double equity,
               const double target_tp_points,
               BasketSummary &out)
   {
      out.Reset();

      if(pos.total_count <= 0)
      {
         m_max_basket_dd_pct = 0.0;
         m_basket_opened_at  = 0;
         return;
      }

      out.is_active           = true;
      out.total_volume        = pos.buy_volume + pos.sell_volume;
      out.net_exposure_volume = pos.net_volume;
      out.basket_pnl          = pos.net_floating_pnl;

      if(m_basket_opened_at == 0)
      {
         TrackedPosition oldest;
         if(pos.oldest_ticket != 0 && tracker.GetByTicket(pos.oldest_ticket, oldest))
            m_basket_opened_at = oldest.open_time;
         else
            m_basket_opened_at = pos.last_open_time;
      }
      out.opened_at = m_basket_opened_at;

      // Primary direction & hedge detection (by oldest non-hedge position, fallback to volume)
      ENUM_SIGNAL_DIRECTION primary_dir = DIR_NONE;
      datetime oldest_primary_time = 0;
      const int tcount = tracker.GetCount();
      for(int i = 0; i < tcount; i++)
      {
         TrackedPosition tp;
         if(!tracker.GetAt(i, tp))
            continue;
         if(StringFind(tp.comment, "OB_HEDGE") >= 0)
            continue;
         if(oldest_primary_time == 0 || tp.open_time < oldest_primary_time)
         {
            oldest_primary_time = tp.open_time;
            primary_dir = (tp.type == POSITION_TYPE_BUY) ? DIR_BUY : DIR_SELL;
         }
      }
      if(primary_dir == DIR_NONE)
      {
         if(pos.buy_volume >= pos.sell_volume && pos.buy_count > 0)
            primary_dir = DIR_BUY;
         else if(pos.sell_count > 0)
            primary_dir = DIR_SELL;
      }

      if(primary_dir == DIR_BUY && pos.buy_count > 0)
      {
         out.primary_direction = DIR_BUY;
         out.grid_levels       = MathMax(0, pos.buy_count - 1);
         out.hedge_active      = (pos.sell_count > 0);
         out.hedge_volume      = pos.sell_volume;
      }
      else if(primary_dir == DIR_SELL && pos.sell_count > 0)
      {
         out.primary_direction = DIR_SELL;
         out.grid_levels       = MathMax(0, pos.sell_count - 1);
         out.hedge_active      = (pos.buy_count > 0);
         out.hedge_volume      = pos.buy_volume;
      }

      // Basket drawdown % relative to account equity
      if(equity > 0.0 && out.basket_pnl < 0.0)
         out.basket_dd_pct = (MathAbs(out.basket_pnl) / equity) * 100.0;
      else
         out.basket_dd_pct = 0.0;

      if(out.basket_dd_pct > m_max_basket_dd_pct)
         m_max_basket_dd_pct = out.basket_dd_pct;
      out.max_basket_dd_pct = m_max_basket_dd_pct;

      // Weighted breakeven price for primary direction (or net position)
      if(out.primary_direction == DIR_BUY && pos.avg_buy_price > 0.0)
      {
         out.breakeven_price = NormalizeDouble(pos.avg_buy_price, spec.digits);
         if(target_tp_points > 0.0 && spec.point > 0.0)
            out.target_tp_price = NormalizeDouble(out.breakeven_price + target_tp_points * spec.point, spec.digits);
      }
      else if(out.primary_direction == DIR_SELL && pos.avg_sell_price > 0.0)
      {
         out.breakeven_price = NormalizeDouble(pos.avg_sell_price, spec.digits);
         if(target_tp_points > 0.0 && spec.point > 0.0)
            out.target_tp_price = NormalizeDouble(out.breakeven_price - target_tp_points * spec.point, spec.digits);
      }
   }
};

#endif // __OB_MAAT_BASKET_MQH__
