//+------------------------------------------------------------------+
//|                                                       Regime.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|              Market Regime Engine (Indicators + AI + Hysteresis) |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_STRATEGY_REGIME_MQH__
#define __OB_MAAT_STRATEGY_REGIME_MQH__

#include "../Core/Contracts.mqh"

//+------------------------------------------------------------------+
//| Internal Strategy Candidate Output                               |
//+------------------------------------------------------------------+
struct StrategyCandidate
{
   ENUM_SIGNAL_DIRECTION direction;
   string                strategy_name;
   string                rationale;
   string                invalidation;
   double                entry_price;
   double                stop_loss;
   double                take_profit;
   double                expected_r;
   double                score;        // 0.0 .. 100.0
   bool                  is_valid;
   datetime              bar_time;

   void Reset()
   {
      direction     = DIR_NONE;
      strategy_name = "NONE";
      rationale     = "";
      invalidation  = "";
      entry_price   = 0.0;
      stop_loss     = 0.0;
      take_profit   = 0.0;
      expected_r    = 0.0;
      score         = 0.0;
      is_valid      = false;
      bar_time      = 0;
   }
};

//+------------------------------------------------------------------+
//| Regime Evaluation Snapshot                                       |
//+------------------------------------------------------------------+
struct RegimeSnapshot
{
   ENUM_REGIME_TYPE regime;
   ENUM_REGIME_TYPE raw_regime;
   int              persistence_bars;
   double           adx_value;
   double           plus_di;
   double           minus_di;
   double           ema_fast;
   double           ema_slow;
   double           ema_slope_atr;
   double           atr_points;
   double           realized_vol_points;
   double           atr_rv_ratio;
   double           range_compression_ratio;
   double           spread_points;
   double           spread_atr_ratio;
   double           gap_atr_ratio;
   bool             is_abnormal;
   string           abnormal_reason;
   bool             data_ready;
   datetime         bar_time;

   void Reset()
   {
      regime                  = REGIME_UNKNOWN;
      raw_regime              = REGIME_UNKNOWN;
      persistence_bars        = 0;
      adx_value               = 0.0;
      plus_di                 = 0.0;
      minus_di                = 0.0;
      ema_fast                = 0.0;
      ema_slow                = 0.0;
      ema_slope_atr           = 0.0;
      atr_points              = 0.0;
      realized_vol_points     = 0.0;
      atr_rv_ratio            = 1.0;
      range_compression_ratio = 1.0;
      spread_points           = 0.0;
      spread_atr_ratio        = 0.0;
      gap_atr_ratio           = 0.0;
      is_abnormal             = false;
      abnormal_reason         = "";
      data_ready              = false;
      bar_time                = 0;
   }
};

//+------------------------------------------------------------------+
//| CRegimeEngine: Strictly _Symbol, Cached Handles, Bounded History |
//+------------------------------------------------------------------+
class CRegimeEngine
{
private:
   ENUM_TIMEFRAMES  m_tf;
   int              m_adx_handle;
   int              m_ema_fast_handle;
   int              m_ema_slow_handle;
   int              m_atr_handle;

   int              m_min_persistence_bars;
   ENUM_REGIME_TYPE m_confirmed_regime;
   ENUM_REGIME_TYPE m_pending_regime;
   int              m_pending_count;
   datetime         m_last_bar_time;

   datetime         m_cached_bar_time;
   bool             m_cache_valid;
   double           m_cached_atr_price;
   RegimeSnapshot   m_cached_base;

   void ReleaseHandles()
   {
      if(m_adx_handle != INVALID_HANDLE)      { IndicatorRelease(m_adx_handle);      m_adx_handle = INVALID_HANDLE; }
      if(m_ema_fast_handle != INVALID_HANDLE) { IndicatorRelease(m_ema_fast_handle); m_ema_fast_handle = INVALID_HANDLE; }
      if(m_ema_slow_handle != INVALID_HANDLE) { IndicatorRelease(m_ema_slow_handle); m_ema_slow_handle = INVALID_HANDLE; }
      if(m_atr_handle != INVALID_HANDLE)      { IndicatorRelease(m_atr_handle);      m_atr_handle = INVALID_HANDLE; }
   }

public:
   CRegimeEngine()
   {
      m_tf                   = PERIOD_H1;
      m_adx_handle           = INVALID_HANDLE;
      m_ema_fast_handle      = INVALID_HANDLE;
      m_ema_slow_handle      = INVALID_HANDLE;
      m_atr_handle           = INVALID_HANDLE;
      m_min_persistence_bars = 2;
      m_confirmed_regime     = REGIME_UNKNOWN;
      m_pending_regime       = REGIME_UNKNOWN;
      m_pending_count        = 0;
      m_last_bar_time        = 0;
      m_cached_bar_time      = 0;
      m_cache_valid          = false;
      m_cached_atr_price     = 0.0;
      m_cached_base.Reset();
   }

   ~CRegimeEngine()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_H1, const int persistence_bars = 2)
   {
      Deinit();
      m_tf                   = tf;
      m_min_persistence_bars = MathMax(1, MathMin(5, persistence_bars));

      // Strictly _Symbol only
      m_adx_handle      = iADX(_Symbol, m_tf, 14);
      m_ema_fast_handle = iMA(_Symbol, m_tf, 20, 0, MODE_EMA, PRICE_CLOSE);
      m_ema_slow_handle = iMA(_Symbol, m_tf, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_atr_handle      = iATR(_Symbol, m_tf, 14);

      if(m_adx_handle == INVALID_HANDLE || m_ema_fast_handle == INVALID_HANDLE ||
         m_ema_slow_handle == INVALID_HANDLE || m_atr_handle == INVALID_HANDLE)
      {
         ReleaseHandles();
         return false;
      }
      return true;
   }

   void Deinit()
   {
      ReleaseHandles();
      m_confirmed_regime = REGIME_UNKNOWN;
      m_pending_regime   = REGIME_UNKNOWN;
      m_pending_count    = 0;
      m_last_bar_time    = 0;
      m_cached_bar_time  = 0;
      m_cache_valid      = false;
      m_cached_atr_price = 0.0;
      m_cached_base.Reset();
   }

   int GetHandleCount() const
   {
      int c = 0;
      if(m_adx_handle != INVALID_HANDLE)      c++;
      if(m_ema_fast_handle != INVALID_HANDLE) c++;
      if(m_ema_slow_handle != INVALID_HANDLE) c++;
      if(m_atr_handle != INVALID_HANDLE)      c++;
      return c;
   }

   //--- Shared lightweight Wilder ATR(14) on closed bars [1..] from series MqlRates
   static double ComputeWilderATR(const MqlRates &rates[], const int total_bars, const int period = 14)
   {
      if(total_bars < period + 2)
         return 0.0;

      const int oldest = total_bars - 2;
      double sum_tr = 0.0;
      for(int k = oldest; k > oldest - period; k--)
      {
         const double hl = rates[k].high - rates[k].low;
         const double hc = MathAbs(rates[k].high - rates[k + 1].close);
         const double lc = MathAbs(rates[k].low  - rates[k + 1].close);
         sum_tr += MathMax(hl, MathMax(hc, lc));
      }
      double atr = sum_tr / (double)period;

      for(int k = oldest - period; k >= 1; k--)
      {
         const double hl = rates[k].high - rates[k].low;
         const double hc = MathAbs(rates[k].high - rates[k + 1].close);
         const double lc = MathAbs(rates[k].low  - rates[k + 1].close);
         const double tr = MathMax(hl, MathMax(hc, lc));
         atr = (atr * (double)(period - 1) + tr) / (double)period;
      }
      return atr;
   }

   //--- Shared lightweight EMA on closed bars [1..] from series MqlRates (returns bar[1] and bar[shift_out])
   static bool ComputeEMA(const MqlRates &rates[], const int total_bars, const int period,
                          double &out_bar1, double &out_bar_shift, const int shift_idx = 3)
   {
      out_bar1 = 0.0;
      out_bar_shift = 0.0;
      if(total_bars < period + shift_idx + 2 || period <= 0)
         return false;

      const int oldest = total_bars - 1;
      double sum = 0.0;
      for(int k = oldest; k > oldest - period; k--)
         sum += rates[k].close;

      double ema = sum / (double)period;
      const double alpha = 2.0 / ((double)period + 1.0);

      for(int k = oldest - period; k >= 1; k--)
      {
         ema = alpha * rates[k].close + (1.0 - alpha) * ema;
         if(k == shift_idx)
            out_bar_shift = ema;
         if(k == 1)
            out_bar1 = ema;
      }
      return (out_bar1 > 0.0);
   }

   bool Evaluate(const SymbolSpecInfo &spec,
                 const AssetProfileConfig &profile,
                 const AIStatusInfo &ai,
                 const double current_spread_points,
                 RegimeSnapshot &out)
   {
      out.Reset();
      out.spread_points = current_spread_points;

      if(!spec.is_valid || spec.point <= 0.0)
      {
         out.is_abnormal     = true;
         out.abnormal_reason = "INVALID_SYMBOL_SPEC";
         out.raw_regime      = REGIME_ABNORMAL;
         out.regime          = REGIME_ABNORMAL;
         m_confirmed_regime  = REGIME_ABNORMAL;
         return false;
      }

      if(m_adx_handle == INVALID_HANDLE || m_ema_fast_handle == INVALID_HANDLE ||
         m_ema_slow_handle == INVALID_HANDLE || m_atr_handle == INVALID_HANDLE)
      {
         return false;
      }

      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(m_cache_valid && cur_bar > 0 && cur_bar == m_cached_bar_time)
      {
         out               = m_cached_base;
         out.spread_points = current_spread_points;
         if(m_cached_atr_price > 0.0)
            out.spread_atr_ratio = current_spread_points / MathMax(1.0, out.atr_points);
      }
      else
      {
         const int bars_needed = 40;
         if(bars_needed > OB_MAX_INDICATOR_BARS)
            return false;

         if(Bars(_Symbol, m_tf) < bars_needed ||
            BarsCalculated(m_adx_handle) < bars_needed ||
            BarsCalculated(m_ema_fast_handle) < bars_needed ||
            BarsCalculated(m_ema_slow_handle) < bars_needed ||
            BarsCalculated(m_atr_handle) < bars_needed)
         {
            return false;
         }

         MqlRates rates[];
         double adx_main[], adx_plus[], adx_minus[];
         double ema_fast[], ema_slow[], atr_buf[];

         ArraySetAsSeries(rates, true);
         ArraySetAsSeries(adx_main, true);
         ArraySetAsSeries(adx_plus, true);
         ArraySetAsSeries(adx_minus, true);
         ArraySetAsSeries(ema_fast, true);
         ArraySetAsSeries(ema_slow, true);
         ArraySetAsSeries(atr_buf, true);

         if(CopyRates(_Symbol, m_tf, 0, bars_needed, rates) < bars_needed)
            return false;
         if(CopyBuffer(m_adx_handle, 0, 0, 10, adx_main) < 10)
            return false;
         if(CopyBuffer(m_adx_handle, 1, 0, 10, adx_plus) < 10)
            return false;
         if(CopyBuffer(m_adx_handle, 2, 0, 10, adx_minus) < 10)
            return false;
         if(CopyBuffer(m_ema_fast_handle, 0, 0, 10, ema_fast) < 10)
            return false;
         if(CopyBuffer(m_ema_slow_handle, 0, 0, 10, ema_slow) < 10)
            return false;
         if(CopyBuffer(m_atr_handle, 0, 0, 10, atr_buf) < 10)
            return false;

         // Use last closed bar [1] for stability
         out.data_ready = true;
         out.bar_time   = rates[1].time;
         out.adx_value  = adx_main[1];
         out.plus_di    = adx_plus[1];
         out.minus_di   = adx_minus[1];
         out.ema_fast   = ema_fast[1];
         out.ema_slow   = ema_slow[1];

         const double atr_price = atr_buf[1];
         out.atr_points = atr_price / spec.point;

         if(atr_price > 0.0)
         {
            out.ema_slope_atr    = (ema_fast[1] - ema_fast[4]) / (3.0 * atr_price);
            out.spread_atr_ratio = current_spread_points / MathMax(1.0, out.atr_points);
            out.gap_atr_ratio    = MathAbs(rates[1].open - rates[2].close) / atr_price;
         }

         // Realized volatility (20-bar std dev of close-to-close changes in points)
         double diffs[20];
         double sum_diff = 0.0;
         for(int i = 1; i <= 20; i++)
         {
            diffs[i - 1] = (rates[i].close - rates[i + 1].close) / spec.point;
            sum_diff += diffs[i - 1];
         }
         const double mean_diff = sum_diff / 20.0;
         double var_sum = 0.0;
         for(int i = 0; i < 20; i++)
         {
            const double d = diffs[i] - mean_diff;
            var_sum += d * d;
         }
         out.realized_vol_points = MathSqrt(var_sum / 20.0);
         if(out.realized_vol_points > 0.0)
            out.atr_rv_ratio = out.atr_points / out.realized_vol_points;
         else
            out.atr_rv_ratio = 1.0;

         // Range compression/expansion: recent 5 closed bars vs prior 20 closed bars
         double recent_range = 0.0;
         for(int i = 1; i <= 5; i++)
            recent_range += (rates[i].high - rates[i].low);
         recent_range /= 5.0;

         double base_range = 0.0;
         for(int i = 6; i <= 25; i++)
            base_range += (rates[i].high - rates[i].low);
         base_range /= 20.0;

         if(base_range > 0.0)
            out.range_compression_ratio = recent_range / base_range;
         else
            out.range_compression_ratio = 1.0;

         if(cur_bar > 0)
         {
            m_cached_bar_time  = cur_bar;
            m_cached_atr_price = atr_price;
            m_cached_base      = out;
            m_cache_valid      = true;
         }
      }

      // Abnormal market checks (ABNORMAL blocks new exposure)
      string ab_reason = "";
      if(profile.max_spread_points > 0.0 && current_spread_points > profile.max_spread_points)
         ab_reason = "SPREAD_EXCEEDS_MAX";
      else if(out.atr_points > 0.0 && profile.max_spread_atr_ratio > 0.0 &&
              out.spread_atr_ratio > profile.max_spread_atr_ratio)
         ab_reason = "SPREAD_ATR_RATIO_HIGH";
      else if(out.gap_atr_ratio > 2.5)
         ab_reason = "GAP_ANOMALY";
      else if(out.realized_vol_points > 0.0 && (out.atr_rv_ratio > 3.0 || out.atr_rv_ratio < 0.25))
         ab_reason = "ATR_RV_ANOMALY";
      else if(profile.min_atr_points > 0.0 && out.atr_points < profile.min_atr_points * 0.25)
         ab_reason = "DEAD_VOLATILITY";
      else if(profile.max_atr_points > 0.0 && out.atr_points > profile.max_atr_points)
         ab_reason = "EXTREME_VOLATILITY";
      else if(ai.status == STATUS_ACTIVE && ai.ai_regime == REGIME_ABNORMAL)
         ab_reason = "AI_ABNORMAL_FLAG";

      if(ab_reason != "")
      {
         out.is_abnormal     = true;
         out.abnormal_reason = ab_reason;
         out.raw_regime      = REGIME_ABNORMAL;
      }
      else if(out.atr_rv_ratio > 1.80 || out.range_compression_ratio > 1.75)
      {
         out.raw_regime = REGIME_HIGH_VOLATILITY;
      }
      else if(out.adx_value >= 22.0 && out.ema_fast > out.ema_slow &&
              out.ema_slope_atr > 0.05 && out.plus_di > out.minus_di)
      {
         out.raw_regime = REGIME_BULL_TREND;
      }
      else if(out.adx_value >= 22.0 && out.ema_fast < out.ema_slow &&
              out.ema_slope_atr < -0.05 && out.minus_di > out.plus_di)
      {
         out.raw_regime = REGIME_BEAR_TREND;
      }
      else if(out.adx_value < 22.0 && MathAbs(out.ema_slope_atr) < 0.12)
      {
         out.raw_regime = REGIME_SIDEWAY;
      }
      else if(ai.status == STATUS_ACTIVE && ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN &&
              ai.ai_regime != REGIME_UNKNOWN && ai.ai_regime != REGIME_ABNORMAL)
      {
         // Advisory AI tie-breaker when indicators are transitional
         out.raw_regime = ai.ai_regime;
      }
      else if(out.ema_fast > out.ema_slow && out.plus_di >= out.minus_di)
      {
         out.raw_regime = REGIME_BULL_TREND;
      }
      else if(out.ema_fast < out.ema_slow && out.minus_di > out.plus_di)
      {
         out.raw_regime = REGIME_BEAR_TREND;
      }
      else
      {
         out.raw_regime = REGIME_SIDEWAY;
      }

      // Persistence / Hysteresis
      if(out.is_abnormal)
      {
         // Immediate switch to ABNORMAL for safety
         m_confirmed_regime = REGIME_ABNORMAL;
         m_pending_regime   = REGIME_ABNORMAL;
         m_pending_count    = m_min_persistence_bars;
         m_last_bar_time    = out.bar_time;
      }
      else if(m_confirmed_regime == REGIME_UNKNOWN)
      {
         m_confirmed_regime = out.raw_regime;
         m_pending_regime   = out.raw_regime;
         m_pending_count    = 1;
         m_last_bar_time    = out.bar_time;
      }
      else if(out.bar_time != m_last_bar_time)
      {
         m_last_bar_time = out.bar_time;
         if(out.raw_regime == m_confirmed_regime)
         {
            m_pending_regime = out.raw_regime;
            m_pending_count  = m_min_persistence_bars;
         }
         else
         {
            if(out.raw_regime == m_pending_regime)
               m_pending_count++;
            else
            {
               m_pending_regime = out.raw_regime;
               m_pending_count  = 1;
            }

            if(m_pending_count >= m_min_persistence_bars)
               m_confirmed_regime = m_pending_regime;
         }
      }

      out.regime           = m_confirmed_regime;
      out.persistence_bars = m_pending_count;
      return true;
   }
};

#endif // __OB_MAAT_STRATEGY_REGIME_MQH__
