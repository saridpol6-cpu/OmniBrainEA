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
   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   double          m_atr_val;
   string          m_last_reject_reason;

   bool Reject(const string reason)
   {
      m_last_reject_reason = reason;
      return false;
   }

public:
   CBreakoutStrategy()
   {
      m_tf                 = PERIOD_M15;
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   ~CBreakoutStrategy()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_M15)
   {
      Deinit();
      m_tf = tf;
      return true;
   }

   int    GetHandleCount()      const { return 0; }
   string GetLastRejectReason() const { return m_last_reject_reason; }

   void Deinit()
   {
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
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
      m_last_reject_reason = "";

      if(!spec.is_valid || spec.point <= 0.0 || !regime.data_ready || regime.is_abnormal)
         return Reject("REGIME_OR_SPEC_INVALID");
      if(mtf.blocks_signals || !mtf.h1.has_history)
         return Reject("MTF_NOT_READY");
      if(regime.regime == REGIME_ABNORMAL || regime.regime == REGIME_UNKNOWN)
         return Reject("REGIME_BLOCKED");

      const int bars_needed = 35;
      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < bars_needed)
            return Reject("INSUFFICIENT_BARS");

         ArraySetAsSeries(m_rates, true);
         const int copied = CopyRates(_Symbol, m_tf, 0, bars_needed, m_rates);
         if(copied < bars_needed)
            return Reject("COPY_RATES_FAIL");

         m_atr_val = CRegimeEngine::ComputeWilderATR(m_rates, copied, 14);
         if(m_atr_val <= 0.0)
            return Reject("ATR_ZERO");

         if(cur_bar > 0)
         {
            m_cached_bar_time = cur_bar;
            m_cache_valid     = true;
         }
      }

      const double atr = m_atr_val;
      if(atr <= 0.0)
         return Reject("ATR_ZERO");

      // Prior 15-bar compression box [2..16]
      double box_high = m_rates[2].high;
      double box_low  = m_rates[2].low;
      for(int i = 3; i <= 16; i++)
      {
         box_high = MathMax(box_high, m_rates[i].high);
         box_low  = MathMin(box_low, m_rates[i].low);
      }

      const double max_box_atr = (regime.regime == REGIME_HIGH_VOLATILITY) ? 3.2 : 2.8;
      const double box_height  = box_high - box_low;
      if(box_height <= 0.0 || box_height > max_box_atr * atr)
         return Reject("NO_COMPRESSION_BOX"); // Not compressed enough

      const double bar_range = m_rates[1].high - m_rates[1].low;
      if(bar_range < 1.05 * atr)
         return Reject("NO_EXPANSION_BAR"); // Breakout bar lacks expansion

      const double tp_mult = MathMax(2.0, profile.default_tp_atr_mult);
      const double min_r   = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      // Bullish breakout above compressed box
      if(m_rates[1].close > box_high && m_rates[1].close > m_rates[1].open &&
         (m_rates[1].close - m_rates[1].low) >= 0.65 * bar_range)
      {
         // Do not break out directly into aligned bearish HTF (D1+H4 both SELL)
         if(mtf.d1.bias == DIR_SELL && mtf.h4.bias == DIR_SELL)
            return Reject("HTF_OPPOSING_SELL");

         const double entry = ask;
         const double sl_box = box_low - 0.15 * atr;
         const double sl_cap = entry - 1.8 * atr;
         const double sl     = NormalizeDouble(MathMax(sl_box, sl_cap), spec.digits);
         const double risk   = entry - sl;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         const double tp_dist = MathMax(min_r * risk, tp_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");
         const double tp = NormalizeDouble(entry + tp_dist, spec.digits);

         out.direction     = DIR_BUY;
         out.strategy_name = "COMPRESSION_BREAKOUT";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (tp - entry) / risk;
         out.score         = 65.0 + (mtf.buy_aligned ? 8.0 : 0.0) + MathMin(8.0, MathMax(0.0, max_box_atr - box_height / atr) * 5.0);
         out.rationale     = StringFormat("15-bar box compression (%.2f ATR) broken upward with expansion", box_height / atr);
         out.invalidation  = StringFormat("Close back below %.5f (failed breakout)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
         return out.is_valid;
      }

      // Bearish breakout below compressed box
      if(m_rates[1].close < box_low && m_rates[1].close < m_rates[1].open &&
         (m_rates[1].high - m_rates[1].close) >= 0.65 * bar_range)
      {
         if(mtf.d1.bias == DIR_BUY && mtf.h4.bias == DIR_BUY)
            return Reject("HTF_OPPOSING_BUY");

         const double entry = bid;
         const double sl_box = box_high + 0.15 * atr;
         const double sl_cap = entry + 1.8 * atr;
         const double sl     = NormalizeDouble(MathMin(sl_box, sl_cap), spec.digits);
         const double risk   = sl - entry;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         const double tp_dist = MathMax(min_r * risk, tp_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");
         const double tp = NormalizeDouble(entry - tp_dist, spec.digits);

         out.direction     = DIR_SELL;
         out.strategy_name = "COMPRESSION_BREAKOUT";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (entry - tp) / risk;
         out.score         = 65.0 + (mtf.sell_aligned ? 8.0 : 0.0) + MathMin(8.0, MathMax(0.0, max_box_atr - box_height / atr) * 5.0);
         out.rationale     = StringFormat("15-bar box compression (%.2f ATR) broken downward with expansion", box_height / atr);
         out.invalidation  = StringFormat("Close back above %.5f (failed breakout)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
         return out.is_valid;
      }

      return Reject("NO_BOX_BREAK");
   }
};

#endif // __OB_MAAT_STRATEGY_BREAKOUT_MQH__
