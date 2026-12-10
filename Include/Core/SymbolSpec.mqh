//+------------------------------------------------------------------+
//|                                                   SymbolSpec.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Real MT5 SymbolInfo* & AccountInfo* Reader (_Symbol Only)   |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_SYMBOLSPEC_MQH__
#define __OB_MAAT_SYMBOLSPEC_MQH__

#include "Contracts.mqh"

class CSymbolSpec
{
private:
   SymbolSpecInfo m_spec;

public:
   CSymbolSpec()
   {
      m_spec.Reset();
      m_spec.symbol = _Symbol;
   }

   bool Refresh(const bool force = false)
   {
      if(!force && m_spec.is_valid && m_spec.last_refresh > 0)
      {
         const datetime now = TimeCurrent();
         if(now >= m_spec.last_refresh && (now - m_spec.last_refresh) < 5)
            return true;
      }

      m_spec.symbol           = _Symbol;
      m_spec.digits           = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      m_spec.point            = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      m_spec.tick_size        = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      m_spec.tick_value       = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      m_spec.contract_size    = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
      m_spec.volume_min       = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      m_spec.volume_max       = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      m_spec.volume_step      = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      m_spec.stops_level      = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
      m_spec.freeze_level     = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
      m_spec.trade_mode       = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
      m_spec.calc_mode        = (ENUM_SYMBOL_CALC_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_CALC_MODE);
      m_spec.margin_mode      = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
      m_spec.account_currency = AccountInfoString(ACCOUNT_CURRENCY);
      m_spec.account_leverage = (int)AccountInfoInteger(ACCOUNT_LEVERAGE);
      m_spec.last_refresh     = TimeCurrent();

      m_spec.is_valid = (m_spec.point > 0.0 &&
                         m_spec.tick_size > 0.0 &&
                         m_spec.tick_value > 0.0 &&
                         m_spec.contract_size > 0.0 &&
                         m_spec.volume_min > 0.0 &&
                         m_spec.volume_max >= m_spec.volume_min &&
                         m_spec.volume_step > 0.0 &&
                         m_spec.account_currency != "");
      return m_spec.is_valid;
   }

   SymbolSpecInfo GetSpec() const { return m_spec; }
   bool           IsValid() const { return m_spec.is_valid; }

   bool GetCurrentTick(MqlTick &tick) const
   {
      return SymbolInfoTick(_Symbol, tick);
   }

   bool GetTickMetrics(MqlTick &tick, double &out_spread_points, int &out_quote_age_sec) const
   {
      if(!SymbolInfoTick(_Symbol, tick))
      {
         out_spread_points = 0.0;
         out_quote_age_sec = 999999;
         return false;
      }
      out_spread_points = (m_spec.point > 0.0) ? ((tick.ask - tick.bid) / m_spec.point) : 0.0;
      if(tick.time <= 0)
      {
         out_quote_age_sec = 999999;
      }
      else
      {
         const long age = (long)(TimeCurrent() - tick.time);
         out_quote_age_sec = (age < 0) ? 0 : (int)age;
      }
      return true;
   }

   double GetSpreadPoints() const
   {
      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick) || m_spec.point <= 0.0)
         return 0.0;
      return (tick.ask - tick.bid) / m_spec.point;
   }

   int GetQuoteAgeSeconds() const
   {
      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick) || tick.time <= 0)
         return 999999;
      long age = (long)(TimeCurrent() - tick.time);
      return (age < 0) ? 0 : (int)age;
   }

   double NormalizePrice(const double price) const
   {
      if(!m_spec.is_valid || m_spec.tick_size <= 0.0)
         return NormalizeDouble(price, m_spec.digits);
      double steps = MathRound(price / m_spec.tick_size);
      return NormalizeDouble(steps * m_spec.tick_size, m_spec.digits);
   }

   double NormalizeVolume(const double raw_volume) const
   {
      if(!m_spec.is_valid || raw_volume < m_spec.volume_min)
         return 0.0;
      double clipped = MathMin(raw_volume, m_spec.volume_max);
      double steps   = MathFloor((clipped + 1e-12) / m_spec.volume_step);
      double norm    = steps * m_spec.volume_step;
      if(norm < m_spec.volume_min)
         return 0.0;
      return NormalizeDouble(norm, 8);
   }

   bool IsTradeAllowedOnSymbol() const
   {
      if(!m_spec.is_valid)
         return false;
      return (m_spec.trade_mode == SYMBOL_TRADE_MODE_FULL);
   }

   bool IsHedgingAccount() const
   {
      return (m_spec.margin_mode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   }
};

#endif // __OB_MAAT_SYMBOLSPEC_MQH__
