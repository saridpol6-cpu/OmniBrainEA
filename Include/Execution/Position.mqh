//+------------------------------------------------------------------+
//|                                                     Position.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Strict _Symbol + InpMagicNumber Position Synchronization    |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_POSITION_MQH__
#define __OB_MAAT_POSITION_MQH__

#include "..\Core\Contracts.mqh"

#define OB_MAX_TRACKED_POSITIONS 64

//+------------------------------------------------------------------+
//| Individual Tracked Position Record                               |
//+------------------------------------------------------------------+
struct TrackedPosition
{
   ulong              ticket;
   string             symbol;
   long               magic;
   ENUM_POSITION_TYPE type;
   double             volume;
   double             open_price;
   double             current_price;
   double             sl;
   double             tp;
   double             profit;
   double             swap;
   double             commission;
   double             risk_money;
   datetime           open_time;
   string             comment;

   void Reset()
   {
      ticket        = 0;
      symbol        = "";
      magic         = 0;
      type          = POSITION_TYPE_BUY;
      volume        = 0.0;
      open_price    = 0.0;
      current_price = 0.0;
      sl            = 0.0;
      tp            = 0.0;
      profit        = 0.0;
      swap          = 0.0;
      commission    = 0.0;
      risk_money    = 0.0;
      open_time     = 0;
      comment       = "";
   }
};

//+------------------------------------------------------------------+
//| CPositionTracker: Strict _Symbol + Magic Position Inventory      |
//+------------------------------------------------------------------+
class CPositionTracker
{
private:
   TrackedPosition m_items[OB_MAX_TRACKED_POSITIONS];
   int             m_count;
   long            m_magic;

   static double CalcPositionRiskMoney(const ENUM_POSITION_TYPE type,
                                       const double volume,
                                       const double open_price,
                                       const double sl,
                                       const double fallback_sl_dist_price = 0.0)
   {
      if(volume <= 0.0 || open_price <= 0.0)
         return 0.0;

      double eff_sl = sl;
      if(eff_sl <= 0.0)
      {
         const double dist = (fallback_sl_dist_price > 0.0) ? fallback_sl_dist_price : (open_price * 0.02);
         eff_sl = (type == POSITION_TYPE_BUY) ? MathMax(1e-9, open_price - dist) : (open_price + dist);
      }
      else
      {
         if(type == POSITION_TYPE_BUY && eff_sl >= open_price)
            return 0.0;
         if(type == POSITION_TYPE_SELL && eff_sl <= open_price)
            return 0.0;
      }

      const ENUM_ORDER_TYPE ot = (type == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double pnl = 0.0;
      if(!OrderCalcProfit(ot, _Symbol, volume, open_price, eff_sl, pnl))
         return 0.0;
      if(!MathIsValidNumber(pnl))
         return 0.0;
      return (pnl < 0.0) ? MathAbs(pnl) : 0.0;
   }

   static double CalcPositionCommission(const ulong pos_id)
   {
      if(pos_id == 0 || !HistorySelectByPosition((long)pos_id))
         return 0.0;
      double comm = 0.0;
      const int deals = HistoryDealsTotal();
      for(int d = 0; d < deals; d++)
      {
         const ulong dt = HistoryDealGetTicket(d);
         if(dt == 0)
            continue;
         comm += HistoryDealGetDouble(dt, DEAL_COMMISSION);
      }
      return comm;
   }

public:
   CPositionTracker()
   {
      m_count = 0;
      m_magic = OB_DEFAULT_MAGIC_NUMBER;
      for(int i = 0; i < OB_MAX_TRACKED_POSITIONS; i++)
         m_items[i].Reset();
   }

   void SetMagic(const long magic) { m_magic = magic; }
   long GetMagic() const           { return m_magic; }
   int  GetCount() const           { return m_count; }

   bool GetAt(const int index, TrackedPosition &out) const
   {
      if(index < 0 || index >= m_count)
         return false;
      out = m_items[index];
      return true;
   }

   bool GetByTicket(const ulong ticket, TrackedPosition &out) const
   {
      for(int i = 0; i < m_count; i++)
      {
         if(m_items[i].ticket == ticket)
         {
            out = m_items[i];
            return true;
         }
      }
      return false;
   }

   //--- Synchronize strictly against _Symbol and m_magic
   void Sync(const long magic, PositionSummary &summary, const double fallback_sl_dist_price = 0.0)
   {
      m_magic = magic;
      m_count = 0;
      summary.Reset();

      double buy_price_vol_sum  = 0.0;
      double sell_price_vol_sum = 0.0;
      datetime oldest_time      = 0;

      const int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;
         if(!PositionSelectByTicket(ticket))
            continue;

         // Strict _Symbol + Magic isolation: never touch Magic 0 or other EAs/symbols
         const string pos_sym   = PositionGetString(POSITION_SYMBOL);
         const long   pos_magic = PositionGetInteger(POSITION_MAGIC);
         if(pos_sym != _Symbol || pos_magic != m_magic)
            continue;

         TrackedPosition rec;
         rec.Reset();
         rec.ticket        = ticket;
         rec.symbol        = pos_sym;
         rec.magic         = pos_magic;
         rec.type          = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         rec.volume        = PositionGetDouble(POSITION_VOLUME);
         rec.open_price    = PositionGetDouble(POSITION_PRICE_OPEN);
         rec.current_price = PositionGetDouble(POSITION_PRICE_CURRENT);
         rec.sl            = PositionGetDouble(POSITION_SL);
         rec.tp            = PositionGetDouble(POSITION_TP);
         const ulong pos_id   = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
         rec.profit        = PositionGetDouble(POSITION_PROFIT);
         rec.swap          = PositionGetDouble(POSITION_SWAP);
         rec.commission    = CalcPositionCommission(pos_id);
         rec.open_time     = (datetime)PositionGetInteger(POSITION_TIME);
         rec.comment       = PositionGetString(POSITION_COMMENT);
         rec.risk_money    = CalcPositionRiskMoney(rec.type, rec.volume, rec.open_price, rec.sl, fallback_sl_dist_price);

         if(m_count < OB_MAX_TRACKED_POSITIONS)
         {
            m_items[m_count] = rec;
            m_count++;
         }

         summary.total_count++;
         if(rec.type == POSITION_TYPE_BUY)
         {
            summary.buy_count++;
            summary.buy_volume += rec.volume;
            buy_price_vol_sum  += rec.open_price * rec.volume;
         }
         else if(rec.type == POSITION_TYPE_SELL)
         {
            summary.sell_count++;
            summary.sell_volume += rec.volume;
            sell_price_vol_sum  += rec.open_price * rec.volume;
         }

         summary.floating_profit     += rec.profit;
         summary.floating_swap       += rec.swap;
         summary.floating_commission += rec.commission;
         summary.open_risk_money     += rec.risk_money;

         if(oldest_time == 0 || rec.open_time < oldest_time)
         {
            oldest_time = rec.open_time;
            summary.oldest_ticket = rec.ticket;
         }
         if(rec.open_time >= summary.last_open_time)
         {
            summary.last_open_time = rec.open_time;
            summary.newest_ticket  = rec.ticket;
         }
      }

      summary.net_volume = summary.buy_volume - summary.sell_volume;
      if(summary.buy_volume > 0.0)
         summary.avg_buy_price = buy_price_vol_sum / summary.buy_volume;
      if(summary.sell_volume > 0.0)
         summary.avg_sell_price = sell_price_vol_sum / summary.sell_volume;

      summary.net_floating_pnl = summary.floating_profit + summary.floating_swap + summary.floating_commission;
      summary.last_sync_time   = TimeTradeServer();
   }

   //--- Check pending orders strictly for _Symbol + m_magic
   int CountPendingOrders(const long magic) const
   {
      int cnt = 0;
      const int total = OrdersTotal();
      for(int i = 0; i < total; i++)
      {
         const ulong ticket = OrderGetTicket(i);
         if(ticket == 0)
            continue;
         if(OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == magic)
            cnt++;
      }
      return cnt;
   }
};

#endif // __OB_MAAT_POSITION_MQH__
