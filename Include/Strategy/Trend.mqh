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
   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   int             m_copied_bars;
   double          m_ema_f1;
   double          m_ema_f2;
   double          m_ema_s1;
   double          m_atr_val;
   string          m_last_reject_reason;

   bool Reject(const string reason)
   {
      m_last_reject_reason = reason;
      return false;
   }

public:
   CTrendStrategy()
   {
      m_tf                 = PERIOD_M15;
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_copied_bars        = 0;
      m_ema_f1             = 0.0;
      m_ema_f2             = 0.0;
      m_ema_s1             = 0.0;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   ~CTrendStrategy()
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
      m_copied_bars        = 0;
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

      const bool high_vol_trend = (regime.regime == REGIME_HIGH_VOLATILITY && regime.adx_value >= 25.0);
      if(regime.regime != REGIME_BULL_TREND && regime.regime != REGIME_BEAR_TREND && !high_vol_trend)
         return Reject("REGIME_NOT_TREND");

      const int bars_needed = 120;
      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < 60)
            return Reject("INSUFFICIENT_BARS");

         ArraySetAsSeries(m_rates, true);
         m_copied_bars = CopyRates(_Symbol, m_tf, 0, bars_needed, m_rates);
         if(m_copied_bars < 60)
            return Reject("COPY_RATES_FAIL");

         double ema_s2 = 0.0;
         if(!CRegimeEngine::ComputeEMA(m_rates, m_copied_bars, 20, m_ema_f1, m_ema_f2, 2) ||
            !CRegimeEngine::ComputeEMA(m_rates, m_copied_bars, 50, m_ema_s1, ema_s2, 2))
            return Reject("EMA_CALC_FAIL");

         m_atr_val = CRegimeEngine::ComputeWilderATR(m_rates, m_copied_bars, 14);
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

      const double range1 = m_rates[1].high - m_rates[1].low;
      const double body1  = MathAbs(m_rates[1].close - m_rates[1].open);
      if(range1 <= 0.0)
         return Reject("ZERO_RANGE");

      const double base_sl_mult = (profile.default_sl_atr_mult > 0.5) ? profile.default_sl_atr_mult : 1.5;
      const double sl_mult = high_vol_trend ? (base_sl_mult * 1.25) : base_sl_mult;
      const double tp_mult = (profile.default_tp_atr_mult > 1.0) ? profile.default_tp_atr_mult : 2.5;
      const double min_r   = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      const bool bull_regime = (regime.regime == REGIME_BULL_TREND ||
                                (high_vol_trend && regime.ema_fast > regime.ema_slow && regime.plus_di > regime.minus_di));
      const bool bear_regime = (regime.regime == REGIME_BEAR_TREND ||
                                (high_vol_trend && regime.ema_fast < regime.ema_slow && regime.minus_di > regime.plus_di));

      // BUY: Bull regime + MTF aligned + pullback into EMA20/50 zone + bullish resumption
      if(bull_regime && mtf.buy_aligned && m_ema_f1 > m_ema_s1)
      {
         const bool pulled_back = (m_rates[1].low <= m_ema_f1 + 0.25 * atr || m_rates[2].low <= m_ema_f2 + 0.25 * atr) &&
                                  (m_rates[1].low >= m_ema_s1 - 0.50 * atr);
         const bool resumed     = (m_rates[1].close > m_rates[1].open) &&
                                  (m_rates[1].close > m_ema_f1) &&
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
               return Reject("RISK_TOO_SMALL");

            const double tp_dist  = MathMax(tp_mult * atr, min_r * risk);
            if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
               return Reject("TP_BELOW_3X_SPREAD");
            const double tp       = NormalizeDouble(entry + tp_dist, spec.digits);

            out.direction     = DIR_BUY;
            out.strategy_name = "TREND_PULLBACK";
            out.entry_price   = NormalizeDouble(entry, spec.digits);
            out.stop_loss     = sl;
            out.take_profit   = tp;
            out.expected_r    = (tp - entry) / risk;
            out.score         = 66.0 + MathMin(14.0, MathMax(0.0, regime.adx_value - 22.0) * 0.6) + (mtf.bull_score >= 8 ? 6.0 : 0.0);
            out.rationale     = StringFormat("Bull trend pullback to EMA20/50; ADX=%.1f; MTF=%s", regime.adx_value, mtf.bias_label);
            out.invalidation  = StringFormat("Close below %.5f (pullback swing low)", sl);
            out.bar_time      = m_rates[1].time;
            out.is_valid      = (out.expected_r >= min_r);
            if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
            return out.is_valid;
         }
         return Reject("NO_PULLBACK_OR_RESUME");
      }

      // SELL: Bear regime + MTF aligned + pullback into EMA20/50 zone + bearish resumption
      if(bear_regime && mtf.sell_aligned && m_ema_f1 < m_ema_s1)
      {
         const bool pulled_back = (m_rates[1].high >= m_ema_f1 - 0.25 * atr || m_rates[2].high >= m_ema_f2 - 0.25 * atr) &&
                                  (m_rates[1].high <= m_ema_s1 + 0.50 * atr);
         const bool resumed     = (m_rates[1].close < m_rates[1].open) &&
                                  (m_rates[1].close < m_ema_f1) &&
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
               return Reject("RISK_TOO_SMALL");

            const double tp_dist  = MathMax(tp_mult * atr, min_r * risk);
            if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
               return Reject("TP_BELOW_3X_SPREAD");
            const double tp       = NormalizeDouble(entry - tp_dist, spec.digits);

            out.direction     = DIR_SELL;
            out.strategy_name = "TREND_PULLBACK";
            out.entry_price   = NormalizeDouble(entry, spec.digits);
            out.stop_loss     = sl;
            out.take_profit   = tp;
            out.expected_r    = (entry - tp) / risk;
            out.score         = 66.0 + MathMin(14.0, MathMax(0.0, regime.adx_value - 22.0) * 0.6) + (mtf.bear_score >= 8 ? 6.0 : 0.0);
            out.rationale     = StringFormat("Bear trend pullback to EMA20/50; ADX=%.1f; MTF=%s", regime.adx_value, mtf.bias_label);
            out.invalidation  = StringFormat("Close above %.5f (pullback swing high)", sl);
            out.bar_time      = m_rates[1].time;
            out.is_valid      = (out.expected_r >= min_r);
            if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
            return out.is_valid;
         }
         return Reject("NO_PULLBACK_OR_RESUME");
      }

      return Reject("MTF_OR_EMA_NOT_ALIGNED");
   }
};

#endif // __OB_MAAT_STRATEGY_TREND_MQH__
