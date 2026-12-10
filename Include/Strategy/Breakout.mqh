//+------------------------------------------------------------------+
//|                                                     Breakout.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|              Compression Breakout Strategy                       |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_STRATEGY_BREAKOUT_MQH__
#define __OB_MAAT_STRATEGY_BREAKOUT_MQH__

#include "MTF.mqh"

class CBreakoutStrategy
{
private:
   ENUM_TIMEFRAMES m_tf;
   int             m_atr_handle;

   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   double          m_atr_b[];

   void ReleaseHandles()
   {
      if(m_atr_handle != INVALID_HANDLE) { IndicatorRelease(m_atr_handle); m_atr_handle = INVALID_HANDLE; }
   }

public:
   CBreakoutStrategy()
   {
      m_tf              = PERIOD_M15;
      m_atr_handle      = INVALID_HANDLE;
      m_cached_bar_time = 0;
      m_cache_valid     = false;
   }

   ~CBreakoutStrategy()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_M15)
   {
      Deinit();
      m_tf         = tf;
      m_atr_handle = iATR(_Symbol, m_tf, 14);
      if(m_atr_handle == INVALID_HANDLE)
         return false;
      return true;
   }

   void Deinit()
   {
      ReleaseHandles();
      m_cached_bar_time = 0;
      m_cache_valid     = false;
   }

   bool Evaluate(const SymbolSpecInfo &spec,
                 const AssetProfileConfig &profile,
                 const RegimeSnapshot &regime,
                 const MTFContext &mtf,
                 const double bid,
                 const double ask,
                 StrategyCandidate &out)
   {
      out.Reset();

      if(!spec.is_valid || spec.point <= 0.0 || !regime.data_ready || regime.is_abnormal)
         return false;
      if(mtf.blocks_signals || !mtf.m15.has_history || !mtf.h1.has_history)
         return false;
      if(regime.regime == REGIME_ABNORMAL || regime.regime == REGIME_UNKNOWN)
         return false;

      const int bars_needed = 25;
      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < 30 || BarsCalculated(m_atr_handle) < 30)
            return false;

         ArraySetAsSeries(m_rates, true);
         ArraySetAsSeries(m_atr_b, true);

         if(CopyRates(_Symbol, m_tf, 0, bars_needed, m_rates) < bars_needed) return false;
         if(CopyBuffer(m_atr_handle, 0, 0, 5, m_atr_b) < 5)                  return false;

         if(cur_bar > 0)
         {
            m_cached_bar_time = cur_bar;
            m_cache_valid     = true;
         }
      }

      const double atr = m_atr_b[1];
      if(atr <= 0.0)
         return false;

      // Prior 15-bar compression box [2..16]
      double box_high = m_rates[2].high;
      double box_low  = m_rates[2].low;
      for(int i = 3; i <= 16; i++)
      {
         box_high = MathMax(box_high, m_rates[i].high);
         box_low  = MathMin(box_low, m_rates[i].low);
      }

      const double box_height = box_high - box_low;
      if(box_height <= 0.0 || box_height > 2.8 * atr)
         return false; // Not compressed enough

      const double bar_range = m_rates[1].high - m_rates[1].low;
      if(bar_range < 1.05 * atr)
         return false; // Breakout bar lacks expansion

      const double tp_mult = MathMax(2.0, profile.default_tp_atr_mult);
      const double min_r   = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      // Bullish breakout above compressed box
      if(m_rates[1].close > box_high && m_rates[1].close > m_rates[1].open &&
         (m_rates[1].close - m_rates[1].low) >= 0.65 * bar_range)
      {
         // Do not break out directly into aligned bearish HTF (D1+H4 both SELL)
         if(mtf.d1.bias == DIR_SELL && mtf.h4.bias == DIR_SELL)
            return false;

         const double entry = ask;
         const double sl_box = box_low - 0.15 * atr;
         const double sl_cap = entry - 1.8 * atr;
         const double sl     = NormalizeDouble(MathMax(sl_box, sl_cap), spec.digits);
         const double risk   = entry - sl;
         if(risk <= spec.point)
            return false;

         const double tp_dist = MathMax(min_r * risk, tp_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return false;
         const double tp = NormalizeDouble(entry + tp_dist, spec.digits);

         out.direction     = DIR_BUY;
         out.strategy_name = "COMPRESSION_BREAKOUT";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (tp - entry) / risk;
         out.score         = 64.0 + (mtf.buy_aligned ? 8.0 : 0.0) + MathMin(8.0, (2.8 - box_height / atr) * 5.0);
         out.rationale     = StringFormat("15-bar box compression (%.2f ATR) broken upward with expansion", box_height / atr);
         out.invalidation  = StringFormat("Close back below %.5f (failed breakout)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         return out.is_valid;
      }

      // Bearish breakout below compressed box
      if(m_rates[1].close < box_low && m_rates[1].close < m_rates[1].open &&
         (m_rates[1].high - m_rates[1].close) >= 0.65 * bar_range)
      {
         if(mtf.d1.bias == DIR_BUY && mtf.h4.bias == DIR_BUY)
            return false;

         const double entry = bid;
         const double sl_box = box_high + 0.15 * atr;
         const double sl_cap = entry + 1.8 * atr;
         const double sl     = NormalizeDouble(MathMin(sl_box, sl_cap), spec.digits);
         const double risk   = sl - entry;
         if(risk <= spec.point)
            return false;

         const double tp_dist = MathMax(min_r * risk, tp_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return false;
         const double tp = NormalizeDouble(entry - tp_dist, spec.digits);

         out.direction     = DIR_SELL;
         out.strategy_name = "COMPRESSION_BREAKOUT";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (entry - tp) / risk;
         out.score         = 64.0 + (mtf.sell_aligned ? 8.0 : 0.0) + MathMin(8.0, (2.8 - box_height / atr) * 5.0);
         out.rationale     = StringFormat("15-bar box compression (%.2f ATR) broken downward with expansion", box_height / atr);
         out.invalidation  = StringFormat("Close back above %.5f (failed breakout)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         return out.is_valid;
      }

      return false;
   }
};

#endif // __OB_MAAT_STRATEGY_BREAKOUT_MQH__
