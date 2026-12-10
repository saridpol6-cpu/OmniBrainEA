//+------------------------------------------------------------------+
//|                                                     Exposure.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Account-Currency Exposure & Position Cap Enforcement     |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_EXPOSURE_MQH__
#define __OB_MAAT_EXPOSURE_MQH__

#include "..\Core\Contracts.mqh"

//+------------------------------------------------------------------+
//| Exposure Snapshot for _Symbol + Magic                            |
//+------------------------------------------------------------------+
struct ExposureSnapshot
{
   int    open_positions;
   double buy_volume;
   double sell_volume;
   double gross_volume;
   double net_volume;
   double open_risk_money;
   double open_risk_pct;
   double max_allowed_gross_vol;
   double max_allowed_net_vol;
   int    max_allowed_positions;

   void Reset()
   {
      open_positions        = 0;
      buy_volume            = 0.0;
      sell_volume           = 0.0;
      gross_volume          = 0.0;
      net_volume            = 0.0;
      open_risk_money       = 0.0;
      open_risk_pct         = 0.0;
      max_allowed_gross_vol = 0.0;
      max_allowed_net_vol   = 0.0;
      max_allowed_positions = 0;
   }
};

//+------------------------------------------------------------------+
//| Account-Wide Exposure Snapshot (All Symbols & Magics)            |
//+------------------------------------------------------------------+
struct AccountExposureSnapshot
{
   int    total_positions;
   int    correlated_positions;
   double total_gross_volume;
   double total_open_risk_money;
   double total_open_risk_pct;

   void Reset()
   {
      total_positions       = 0;
      correlated_positions  = 0;
      total_gross_volume    = 0.0;
      total_open_risk_money = 0.0;
      total_open_risk_pct   = 0.0;
   }
};

//+------------------------------------------------------------------+
//| CExposureManager: Tracks & Bounds Symbol+Magic & Account Exposure|
//+------------------------------------------------------------------+
class CExposureManager
{
private:
   int    m_max_positions;
   double m_max_gross_volume;
   double m_max_net_volume;
   double m_max_open_risk_pct;

   int    m_acct_max_positions;
   double m_acct_max_open_risk_pct;
   int    m_acct_max_corr_positions;

   static string ExtractBaseCurrency(const string sym)
   {
      if(StringLen(sym) >= 6)
         return StringSubstr(sym, 0, 3);
      return sym;
   }

   static string ExtractQuoteCurrency(const string sym)
   {
      if(StringLen(sym) >= 6)
         return StringSubstr(sym, 3, 3);
      return "";
   }

   static bool SymbolsShareCurrency(const string sym_a, const string sym_b)
   {
      if(sym_a == sym_b)
         return true;
      const string ba = ExtractBaseCurrency(sym_a);
      const string qa = ExtractQuoteCurrency(sym_a);
      const string bb = ExtractBaseCurrency(sym_b);
      const string qb = ExtractQuoteCurrency(sym_b);
      if(ba != "" && (ba == bb || ba == qb))
         return true;
      if(qa != "" && (qa == bb || qa == qb))
         return true;
      return false;
   }

public:
   CExposureManager()
   {
      m_max_positions           = 6;
      m_max_gross_volume        = 5.0;
      m_max_net_volume          = 3.0;
      m_max_open_risk_pct       = 5.0;
      m_acct_max_positions      = 12;
      m_acct_max_open_risk_pct  = 10.0;
      m_acct_max_corr_positions = 4;
   }

   void Configure(const int max_positions,
                  const double max_gross_volume,
                  const double max_net_volume,
                  const double max_open_risk_pct)
   {
      m_max_positions     = MathMax(1, max_positions);
      m_max_gross_volume  = MathMax(0.01, max_gross_volume);
      m_max_net_volume    = MathMax(0.01, max_net_volume);
      m_max_open_risk_pct = MathMax(0.10, max_open_risk_pct);
   }

   void ConfigureAccount(const int acct_max_positions,
                         const double acct_max_open_risk_pct,
                         const int acct_max_corr_positions)
   {
      m_acct_max_positions      = MathMax(1, acct_max_positions);
      m_acct_max_open_risk_pct  = MathMax(0.10, acct_max_open_risk_pct);
      m_acct_max_corr_positions = MathMax(1, acct_max_corr_positions);
   }

   void ScanAccountExposure(const double equity, AccountExposureSnapshot &out) const
   {
      out.Reset();
      const int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;

         const string sym   = PositionGetString(POSITION_SYMBOL);
         const double vol   = PositionGetDouble(POSITION_VOLUME);
         const double openp = PositionGetDouble(POSITION_PRICE_OPEN);
         const double sl    = PositionGetDouble(POSITION_SL);
         const ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);

         out.total_positions++;
         out.total_gross_volume += vol;
         if(SymbolsShareCurrency(_Symbol, sym))
            out.correlated_positions++;

         double pos_risk = 0.0;
         if(sl > 0.0 && vol > 0.0 && openp > 0.0)
         {
            const ENUM_ORDER_TYPE ot = (ptype == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
            double pnl = 0.0;
            if(OrderCalcProfit(ot, sym, vol, openp, sl, pnl) && MathIsValidNumber(pnl) && pnl < 0.0)
               pos_risk = MathAbs(pnl);
         }
         else if(vol > 0.0 && openp > 0.0)
         {
            // Conservative fallback for un-SL'd positions: 2% of notional/margin
            double margin_req = 0.0;
            const ENUM_ORDER_TYPE ot = (ptype == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
            if(OrderCalcMargin(ot, sym, vol, openp, margin_req) && MathIsValidNumber(margin_req) && margin_req > 0.0)
               pos_risk = margin_req * 0.25;
         }
         out.total_open_risk_money += pos_risk;
      }
      if(equity > 0.0)
         out.total_open_risk_pct = (out.total_open_risk_money / equity) * 100.0;
   }

   void BuildSnapshot(const PositionSummary &pos,
                      const double equity,
                      ExposureSnapshot &out) const
   {
      out.Reset();
      out.open_positions        = pos.total_count;
      out.buy_volume            = pos.buy_volume;
      out.sell_volume           = pos.sell_volume;
      out.gross_volume          = pos.buy_volume + pos.sell_volume;
      out.net_volume            = pos.net_volume;
      out.open_risk_money       = pos.open_risk_money;
      out.open_risk_pct         = (equity > 0.0) ? (pos.open_risk_money / equity) * 100.0 : 0.0;
      out.max_allowed_gross_vol = m_max_gross_volume;
      out.max_allowed_net_vol   = m_max_net_volume;
      out.max_allowed_positions = m_max_positions;
   }

   //--- Check if adding volume in direction stays within deterministic caps
   bool CheckNewExposure(const PositionSummary &pos,
                         const ENUM_SIGNAL_DIRECTION direction,
                         const double add_volume,
                         const double add_risk_money,
                         const double equity,
                         const SymbolSpecInfo &spec,
                         string &out_reason) const
   {
      if(direction == DIR_NONE || add_volume <= 0.0)
      {
         out_reason = "INVALID_EXPOSURE_REQUEST";
         return false;
      }

      if(pos.total_count + 1 > m_max_positions)
      {
         out_reason = StringFormat("MAX_POSITIONS_REACHED(%d/%d)", pos.total_count, m_max_positions);
         return false;
      }

      const double new_gross = pos.buy_volume + pos.sell_volume + add_volume;
      const double eff_max_gross = (spec.volume_max > 0.0) ? MathMin(m_max_gross_volume, spec.volume_max * m_max_positions) : m_max_gross_volume;
      if(new_gross > eff_max_gross + 1e-8)
      {
         out_reason = StringFormat("MAX_GROSS_VOLUME_EXCEEDED(%.2f>%.2f)", new_gross, eff_max_gross);
         return false;
      }

      const double signed_add = (direction == DIR_BUY) ? add_volume : -add_volume;
      const double new_net_abs = MathAbs(pos.net_volume + signed_add);
      if(new_net_abs > m_max_net_volume + 1e-8)
      {
         out_reason = StringFormat("MAX_NET_VOLUME_EXCEEDED(%.2f>%.2f)", new_net_abs, m_max_net_volume);
         return false;
      }

      if(equity > 0.0 && add_risk_money > 0.0)
      {
         const double total_risk_pct = ((pos.open_risk_money + add_risk_money) / equity) * 100.0;
         if(total_risk_pct > m_max_open_risk_pct + 1e-6)
         {
            out_reason = StringFormat("MAX_OPEN_RISK_EXCEEDED(%.2f%%>%.2f%%)",
                                      total_risk_pct, m_max_open_risk_pct);
            return false;
         }
      }

      // Account-wide exposure & correlation checks across all symbols/magics
      AccountExposureSnapshot acct;
      ScanAccountExposure(equity, acct);
      if(acct.total_positions + 1 > m_acct_max_positions)
      {
         out_reason = StringFormat("ACCT_MAX_POSITIONS(%d/%d)", acct.total_positions, m_acct_max_positions);
         return false;
      }
      if(acct.correlated_positions + 1 > m_acct_max_corr_positions)
      {
         out_reason = StringFormat("CORRELATED_EXPOSURE_CAP(%d/%d)", acct.correlated_positions, m_acct_max_corr_positions);
         return false;
      }
      if(equity > 0.0 && add_risk_money > 0.0)
      {
         const double acct_risk_pct = ((acct.total_open_risk_money + add_risk_money) / equity) * 100.0;
         if(acct_risk_pct > m_acct_max_open_risk_pct + 1e-6)
         {
            out_reason = StringFormat("ACCT_MAX_OPEN_RISK(%.2f%%>%.2f%%)",
                                      acct_risk_pct, m_acct_max_open_risk_pct);
            return false;
         }
      }

      out_reason = "EXPOSURE_OK";
      return true;
   }

   //--- Calculate monetary risk in account currency via OrderCalcProfit()
   static bool CalcMonetaryRisk(const ENUM_SIGNAL_DIRECTION direction,
                                const double volume,
                                const double entry_price,
                                const double stop_loss,
                                double &out_risk_money)
   {
      out_risk_money = 0.0;
      if(direction == DIR_NONE || volume <= 0.0 || entry_price <= 0.0 || stop_loss <= 0.0)
         return false;

      if(direction == DIR_BUY && stop_loss >= entry_price)
         return false;
      if(direction == DIR_SELL && stop_loss <= entry_price)
         return false;

      const ENUM_ORDER_TYPE order_type = (direction == DIR_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double profit = 0.0;
      ResetLastError();
      if(!OrderCalcProfit(order_type, _Symbol, volume, entry_price, stop_loss, profit))
         return false;

      if(!MathIsValidNumber(profit))
         return false;

      out_risk_money = MathAbs(profit);
      return (out_risk_money > 0.0);
   }
};

#endif // __OB_MAAT_EXPOSURE_MQH__
