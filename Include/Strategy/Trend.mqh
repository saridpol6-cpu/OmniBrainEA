//+------------------------------------------------------------------+
//|                                                        Trend.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|              Trend / Pullback Strategy (Non-Redundant Checks)    |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_STRATEGY_TREND_MQH__
#define __OB_MAAT_STRATEGY_TREND_MQH__

#include "MTF.mqh"

class CTrendStrategy
{
private:
   ENUM_TIMEFRAMES m_tf;
   int             m_ema_fast_handle;
   int             m_ema_slow_handle;
   int             m_atr_handle;

   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   double          m_ema_f[];
   double          m_ema_s[];
   double          m_atr_b[];

   void ReleaseHandles()
   {
      if(m_ema_fast_handle != INVALID_HANDLE) { IndicatorRelease(m_ema_fast_handle); m_ema_fast_handle = INVALID_HANDLE; }
      if(m_ema_slow_handle != INVALID_HANDLE) { IndicatorRelease(m_ema_slow_handle); m_ema_slow_handle = INVALID_HANDLE; }
      if(m_atr_handle      != INVALID_HANDLE) { IndicatorRelease(m_atr_handle);      m_atr_handle      = INVALID_HANDLE; }
   }

public:
   CTrendStrategy()
   {
      m_tf              = PERIOD_M15;
      m_ema_fast_handle = INVALID_HANDLE;
      m_ema_slow_handle = INVALID_HANDLE;
      m_atr_handle      = INVALID_HANDLE;
      m_cached_bar_time = 0;
      m_cache_valid     = false;
   }

   ~CTrendStrategy()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_M15)
   {
      Deinit();
      m_tf = tf;
      // Strictly _Symbol only
      m_ema_fast_handle = iMA(_Symbol, m_tf, 20, 0, MODE_EMA, PRICE_CLOSE);
      m_ema_slow_handle = iMA(_Symbol, m_tf, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_atr_handle      = iATR(_Symbol, m_tf, 14);

      if(m_ema_fast_handle == INVALID_HANDLE || m_ema_slow_handle == INVALID_HANDLE || m_atr_handle == INVALID_HANDLE)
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

      if(!spec.is_valid || spec.point <= 0.0 || !regime.data_ready || regime.is_abnormal)
         return false;
      if(mtf.blocks_signals || !mtf.m15.has_history || !mtf.h1.has_history)
         return false;
      if(regime.regime != REGIME_BULL_TREND && regime.regime != REGIME_BEAR_TREND)
         return false;

      const int bars_needed = 25;
      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < 55 ||
            BarsCalculated(m_ema_fast_handle) < 55 ||
            BarsCalculated(m_ema_slow_handle) < 55 ||
            BarsCalculated(m_atr_handle) < 55)
         {
            return false;
         }

         ArraySetAsSeries(m_rates, true);
         ArraySetAsSeries(m_ema_f, true);
         ArraySetAsSeries(m_ema_s, true);
         ArraySetAsSeries(m_atr_b, true);

         if(CopyRates(_Symbol, m_tf, 0, bars_needed, m_rates) < bars_needed) return false;
         if(CopyBuffer(m_ema_fast_handle, 0, 0, 10, m_ema_f) < 10)          return false;
         if(CopyBuffer(m_ema_slow_handle, 0, 0, 10, m_ema_s) < 10)          return false;
         if(CopyBuffer(m_atr_handle, 0, 0, 10, m_atr_b) < 10)               return false;

         if(cur_bar > 0)
         {
            m_cached_bar_time = cur_bar;
            m_cache_valid     = true;
         }
      }

      const double atr = m_atr_b[1];
      if(atr <= 0.0)
         return false;

      const double range1 = m_rates[1].high - m_rates[1].low;
      const double body1  = MathAbs(m_rates[1].close - m_rates[1].open);
      if(range1 <= 0.0)
         return false;

      const double sl_mult = (profile.default_sl_atr_mult > 0.5) ? profile.default_sl_atr_mult : 1.5;
      const double tp_mult = (profile.default_tp_atr_mult > 1.0) ? profile.default_tp_atr_mult : 2.5;
      const double min_r   = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      // BUY: Bull regime + MTF aligned + pullback into EMA20/50 zone + bullish resumption
      if(regime.regime == REGIME_BULL_TREND && mtf.buy_aligned && m_ema_f[1] > m_ema_s[1])
      {
         const bool pulled_back = (m_rates[1].low <= m_ema_f[1] + 0.25 * atr || m_rates[2].low <= m_ema_f[2] + 0.25 * atr) &&
                                  (m_rates[1].low >= m_ema_s[1] - 0.50 * atr);
         const bool resumed     = (m_rates[1].close > m_rates[1].open) &&
                                  (m_rates[1].close > m_ema_f[1]) &&
                                  (body1 >= 0.35 * range1);

         if(pulled_back && resumed)
         {
            double swing_low = m_rates[1].low;
            for(int i = 2; i <= 6; i++)
               swing_low = MathMin(swing_low, m_rates[i].low);

            const double entry    = ask;
            const double sl_atr   = entry - sl_mult * atr;
            const double sl_swing = swing_low - 0.25 * atr;
            const double sl       = NormalizeDouble(MathMin(sl_atr, MathMax(sl_swing, entry - 2.5 * atr)), spec.digits);
            const double risk     = entry - sl;
            if(risk <= spec.point)
               return false;

            const double tp_dist  = MathMax(tp_mult * atr, min_r * risk);
            if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
               return false;
            const double tp       = NormalizeDouble(entry + tp_dist, spec.digits);

            out.direction     = DIR_BUY;
            out.strategy_name = "TREND_PULLBACK";
            out.entry_price   = NormalizeDouble(entry, spec.digits);
            out.stop_loss     = sl;
            out.take_profit   = tp;
            out.expected_r    = (tp - entry) / risk;
            out.score         = 66.0 + MathMin(14.0, (regime.adx_value - 22.0) * 0.6) + (mtf.bull_score >= 8 ? 6.0 : 0.0);
            out.rationale     = StringFormat("Bull trend pullback to EMA20/50; ADX=%.1f; MTF=%s", regime.adx_value, mtf.bias_label);
            out.invalidation  = StringFormat("Close below %.5f (pullback swing low)", sl);
            out.bar_time      = m_rates[1].time;
            out.is_valid      = (out.expected_r >= min_r);
            return out.is_valid;
         }
      }

      // SELL: Bear regime + MTF aligned + pullback into EMA20/50 zone + bearish resumption
      if(regime.regime == REGIME_BEAR_TREND && mtf.sell_aligned && m_ema_f[1] < m_ema_s[1])
      {
         const bool pulled_back = (m_rates[1].high >= m_ema_f[1] - 0.25 * atr || m_rates[2].high >= m_ema_f[2] - 0.25 * atr) &&
                                  (m_rates[1].high <= m_ema_s[1] + 0.50 * atr);
         const bool resumed     = (m_rates[1].close < m_rates[1].open) &&
                                  (m_rates[1].close < m_ema_f[1]) &&
                                  (body1 >= 0.35 * range1);

         if(pulled_back && resumed)
         {
            double swing_high = m_rates[1].high;
            for(int i = 2; i <= 6; i++)
               swing_high = MathMax(swing_high, m_rates[i].high);

            const double entry    = bid;
            const double sl_atr   = entry + sl_mult * atr;
            const double sl_swing = swing_high + 0.25 * atr;
            const double sl       = NormalizeDouble(MathMax(sl_atr, MathMin(sl_swing, entry + 2.5 * atr)), spec.digits);
            const double risk     = sl - entry;
            if(risk <= spec.point)
               return false;

            const double tp_dist  = MathMax(tp_mult * atr, min_r * risk);
            if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
               return false;
            const double tp       = NormalizeDouble(entry - tp_dist, spec.digits);

            out.direction     = DIR_SELL;
            out.strategy_name = "TREND_PULLBACK";
            out.entry_price   = NormalizeDouble(entry, spec.digits);
            out.stop_loss     = sl;
            out.take_profit   = tp;
            out.expected_r    = (entry - tp) / risk;
            out.score         = 66.0 + MathMin(14.0, (regime.adx_value - 22.0) * 0.6) + (mtf.bear_score >= 8 ? 6.0 : 0.0);
            out.rationale     = StringFormat("Bear trend pullback to EMA20/50; ADX=%.1f; MTF=%s", regime.adx_value, mtf.bias_label);
            out.invalidation  = StringFormat("Close above %.5f (pullback swing high)", sl);
            out.bar_time      = m_rates[1].time;
            out.is_valid      = (out.expected_r >= min_r);
            return out.is_valid;
         }
      }

      return false;
   }
};

#endif // __OB_MAAT_STRATEGY_TREND_MQH__
