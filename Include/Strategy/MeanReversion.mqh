//+------------------------------------------------------------------+
//|                                                MeanReversion.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Mean Reversion Strategy (Validated Range Only)           |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_STRATEGY_MEANREVERSION_MQH__
#define __OB_MAAT_STRATEGY_MEANREVERSION_MQH__

#include "MTF.mqh"

class CMeanReversionStrategy
{
private:
   ENUM_TIMEFRAMES m_tf;
   int             m_bands_handle;
   int             m_atr_handle;

   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   double          m_bb_mid[];
   double          m_bb_upper[];
   double          m_bb_lower[];
   double          m_atr_b[];

   void ReleaseHandles()
   {
      if(m_bands_handle != INVALID_HANDLE) { IndicatorRelease(m_bands_handle); m_bands_handle = INVALID_HANDLE; }
      if(m_atr_handle   != INVALID_HANDLE) { IndicatorRelease(m_atr_handle);   m_atr_handle   = INVALID_HANDLE; }
   }

public:
   CMeanReversionStrategy()
   {
      m_tf              = PERIOD_M15;
      m_bands_handle    = INVALID_HANDLE;
      m_atr_handle      = INVALID_HANDLE;
      m_cached_bar_time = 0;
      m_cache_valid     = false;
   }

   ~CMeanReversionStrategy()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_M15)
   {
      Deinit();
      m_tf = tf;
      // Strictly _Symbol only
      m_bands_handle = iBands(_Symbol, m_tf, 20, 0, 2.0, PRICE_CLOSE);
      m_atr_handle   = iATR(_Symbol, m_tf, 14);

      if(m_bands_handle == INVALID_HANDLE || m_atr_handle == INVALID_HANDLE)
      {
         ReleaseHandles();
         return false;
      }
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

      // Strictly validated range only
      if(!spec.is_valid || spec.point <= 0.0 || !regime.data_ready || regime.is_abnormal)
         return false;
      if(mtf.blocks_signals || !mtf.m15.has_history)
         return false;
      if(regime.regime != REGIME_SIDEWAY || regime.adx_value >= 22.0 || regime.range_compression_ratio > 1.25)
         return false;

      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < 30 ||
            BarsCalculated(m_bands_handle) < 30 ||
            BarsCalculated(m_atr_handle) < 30)
         {
            return false;
         }

         ArraySetAsSeries(m_rates, true);
         ArraySetAsSeries(m_bb_mid, true);
         ArraySetAsSeries(m_bb_upper, true);
         ArraySetAsSeries(m_bb_lower, true);
         ArraySetAsSeries(m_atr_b, true);

         if(CopyRates(_Symbol, m_tf, 0, 10, m_rates) < 10)        return false;
         if(CopyBuffer(m_bands_handle, 0, 0, 5, m_bb_mid) < 5)     return false;
         if(CopyBuffer(m_bands_handle, 1, 0, 5, m_bb_upper) < 5)   return false;
         if(CopyBuffer(m_bands_handle, 2, 0, 5, m_bb_lower) < 5)   return false;
         if(CopyBuffer(m_atr_handle, 0, 0, 5, m_atr_b) < 5)        return false;

         if(cur_bar > 0)
         {
            m_cached_bar_time = cur_bar;
            m_cache_valid     = true;
         }
      }

      const double atr = m_atr_b[1];
      if(atr <= 0.0)
         return false;

      const double band_width = m_bb_upper[1] - m_bb_lower[1];
      if(band_width < 1.5 * atr)
         return false;

      const double sl_mult = MathMax(1.0, profile.default_sl_atr_mult);
      const double min_r   = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      // BUY fade at lower band with rejection close back inside
      const bool touched_lower = (m_rates[1].low <= m_bb_lower[1] || m_rates[2].low <= m_bb_lower[2]);
      const bool bull_reject   = (m_rates[1].close > m_bb_lower[1] && m_rates[1].close > m_rates[1].open && m_rates[1].close < m_bb_mid[1]);
      if(touched_lower && bull_reject)
      {
         const double entry = ask;
         const double extreme_low = MathMin(m_rates[1].low, m_rates[2].low);
         const double sl = NormalizeDouble(MathMin(entry - sl_mult * atr, extreme_low - 0.5 * atr), spec.digits);
         const double tp = NormalizeDouble(m_bb_mid[1], spec.digits);
         const double risk = entry - sl;
         if(risk <= spec.point || tp <= entry)
            return false;

         const double exp_r = (tp - entry) / risk;
         if(exp_r < min_r)
            return false;
         if(spread_pts > 0.0 && ((tp - entry) / spec.point) < 3.0 * spread_pts)
            return false;

         out.direction     = DIR_BUY;
         out.strategy_name = "MEAN_REVERSION";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = exp_r;
         out.score         = 63.0 + MathMin(12.0, (22.0 - regime.adx_value) * 0.8) + MathMin(6.0, (exp_r - 1.2) * 5.0);
         out.rationale     = StringFormat("Validated SIDEWAY range (ADX=%.1f); lower BB rejection toward mid", regime.adx_value);
         out.invalidation  = StringFormat("Close below %.5f (range breakdown)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = true;
         return true;
      }

      // SELL fade at upper band with rejection close back inside
      const bool touched_upper = (m_rates[1].high >= m_bb_upper[1] || m_rates[2].high >= m_bb_upper[2]);
      const bool bear_reject   = (m_rates[1].close < m_bb_upper[1] && m_rates[1].close < m_rates[1].open && m_rates[1].close > m_bb_mid[1]);
      if(touched_upper && bear_reject)
      {
         const double entry = bid;
         const double extreme_high = MathMax(m_rates[1].high, m_rates[2].high);
         const double sl = NormalizeDouble(MathMax(entry + sl_mult * atr, extreme_high + 0.5 * atr), spec.digits);
         const double tp = NormalizeDouble(m_bb_mid[1], spec.digits);
         const double risk = sl - entry;
         if(risk <= spec.point || tp >= entry)
            return false;

         const double exp_r = (entry - tp) / risk;
         if(exp_r < min_r)
            return false;
         if(spread_pts > 0.0 && ((entry - tp) / spec.point) < 3.0 * spread_pts)
            return false;

         out.direction     = DIR_SELL;
         out.strategy_name = "MEAN_REVERSION";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = exp_r;
         out.score         = 63.0 + MathMin(12.0, (22.0 - regime.adx_value) * 0.8) + MathMin(6.0, (exp_r - 1.2) * 5.0);
         out.rationale     = StringFormat("Validated SIDEWAY range (ADX=%.1f); upper BB rejection toward mid", regime.adx_value);
         out.invalidation  = StringFormat("Close above %.5f (range breakout)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = true;
         return true;
      }

      return false;
   }
};

#endif // __OB_MAAT_STRATEGY_MEANREVERSION_MQH__
