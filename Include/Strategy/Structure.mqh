//+------------------------------------------------------------------+
//|                                                    Structure.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Market Structure Strategy (BOS/CHoCH, Sweep, FVG)         |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_STRATEGY_STRUCTURE_MQH__
#define __OB_MAAT_STRATEGY_STRUCTURE_MQH__

#include "MTF.mqh"

class CStructureStrategy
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
   CStructureStrategy()
   {
      m_tf                 = PERIOD_M15;
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   ~CStructureStrategy()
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

      const int bars_needed = 50;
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

      const double min_r      = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      // Find most recent confirmed swing high and swing low (2-bar fractal, starting from bar 3)
      double last_swing_high = 0.0;
      double prev_swing_high = 0.0;
      double last_swing_low  = 0.0;
      double prev_swing_low  = 0.0;

      for(int i = 3; i < bars_needed - 2; i++)
      {
         if(m_rates[i].high > m_rates[i - 1].high && m_rates[i].high > m_rates[i - 2].high &&
            m_rates[i].high > m_rates[i + 1].high && m_rates[i].high > m_rates[i + 2].high)
         {
            if(last_swing_high == 0.0) last_swing_high = m_rates[i].high;
            else if(prev_swing_high == 0.0) prev_swing_high = m_rates[i].high;
         }

         if(m_rates[i].low < m_rates[i - 1].low && m_rates[i].low < m_rates[i - 2].low &&
            m_rates[i].low < m_rates[i + 1].low && m_rates[i].low < m_rates[i + 2].low)
         {
            if(last_swing_low == 0.0) last_swing_low = m_rates[i].low;
            else if(prev_swing_low == 0.0) prev_swing_low = m_rates[i].low;
         }

         if(prev_swing_high > 0.0 && prev_swing_low > 0.0)
            break;
      }

      if(last_swing_high <= 0.0 || last_swing_low <= 0.0)
         return Reject("NO_SWING_FOUND");

      // Detect recent FVG (bars 1..5)
      bool has_bull_fvg = false;
      bool has_bear_fvg = false;
      for(int i = 1; i <= 3; i++)
      {
         if(m_rates[i].low > m_rates[i + 2].high + 0.1 * atr)
            has_bull_fvg = true;
         if(m_rates[i].high < m_rates[i + 2].low - 0.1 * atr)
            has_bear_fvg = true;
      }

      // Bullish structure events:
      // 1) BOS/CHoCH: close[1] breaks above last_swing_high (and close[2] <= last_swing_high)
      const bool bull_bos = (m_rates[1].close > last_swing_high && m_rates[2].close <= last_swing_high);
      // 2) Liquidity sweep: wick below last_swing_low, close back above it + bullish close
      const bool bull_sweep = (m_rates[1].low < last_swing_low && m_rates[1].close > last_swing_low && m_rates[1].close > m_rates[1].open);

      int bull_events = 0;
      if(bull_bos)     bull_events++;
      if(bull_sweep)   bull_events++;
      if(has_bull_fvg) bull_events++;

      if(bull_events >= 2 && (bull_bos || bull_sweep) && !(mtf.d1.bias == DIR_SELL && mtf.h4.bias == DIR_SELL))
      {
         const double entry = ask;
         const double sl_ref = bull_sweep ? (m_rates[1].low - 0.25 * atr) : (last_swing_low - 0.25 * atr);
         const double sl     = NormalizeDouble(MathMax(entry - 2.0 * atr, MathMin(entry - 1.0 * atr, sl_ref)), spec.digits);
         const double risk   = entry - sl;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         const double tp_dist = MathMax(min_r * risk, profile.default_tp_atr_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");
         const double tp = NormalizeDouble(entry + tp_dist, spec.digits);

         out.direction     = DIR_BUY;
         out.strategy_name = "STRUCTURE_SMC";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (tp - entry) / risk;
         out.score         = 65.0 + (bull_events >= 3 ? 8.0 : 4.0) + (mtf.buy_aligned ? 6.0 : 0.0);
         out.rationale     = StringFormat("Bullish structure (%s%s%s)",
                                          bull_bos ? "BOS/CHoCH " : "",
                                          bull_sweep ? "LiqSweep " : "",
                                          has_bull_fvg ? "FVG" : "");
         out.invalidation  = StringFormat("Close below %.5f (swing/sweep low)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
         return out.is_valid;
      }

      // Bearish structure events:
      const bool bear_bos   = (m_rates[1].close < last_swing_low && m_rates[2].close >= last_swing_low);
      const bool bear_sweep = (m_rates[1].high > last_swing_high && m_rates[1].close < last_swing_high && m_rates[1].close < m_rates[1].open);

      int bear_events = 0;
      if(bear_bos)     bear_events++;
      if(bear_sweep)   bear_events++;
      if(has_bear_fvg) bear_events++;

      if(bear_events >= 2 && (bear_bos || bear_sweep) && !(mtf.d1.bias == DIR_BUY && mtf.h4.bias == DIR_BUY))
      {
         const double entry = bid;
         const double sl_ref = bear_sweep ? (m_rates[1].high + 0.25 * atr) : (last_swing_high + 0.25 * atr);
         const double sl     = NormalizeDouble(MathMin(entry + 2.0 * atr, MathMax(entry + 1.0 * atr, sl_ref)), spec.digits);
         const double risk   = sl - entry;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         const double tp_dist = MathMax(min_r * risk, profile.default_tp_atr_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");
         const double tp = NormalizeDouble(entry - tp_dist, spec.digits);

         out.direction     = DIR_SELL;
         out.strategy_name = "STRUCTURE_SMC";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (entry - tp) / risk;
         out.score         = 65.0 + (bear_events >= 3 ? 8.0 : 4.0) + (mtf.sell_aligned ? 6.0 : 0.0);
         out.rationale     = StringFormat("Bearish structure (%s%s%s)",
                                          bear_bos ? "BOS/CHoCH " : "",
                                          bear_sweep ? "LiqSweep " : "",
                                          has_bear_fvg ? "FVG" : "");
         out.invalidation  = StringFormat("Close above %.5f (swing/sweep high)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
         return out.is_valid;
      }

      return Reject("NO_STRUCTURE_SETUP");
   }
};

#endif // __OB_MAAT_STRATEGY_STRUCTURE_MQH__
