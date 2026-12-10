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
   int             m_atr_handle;

   void ReleaseHandles()
   {
      if(m_atr_handle != INVALID_HANDLE) { IndicatorRelease(m_atr_handle); m_atr_handle = INVALID_HANDLE; }
   }

public:
   CStructureStrategy()
   {
      m_tf         = PERIOD_M15;
      m_atr_handle = INVALID_HANDLE;
   }

   ~CStructureStrategy()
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
      if(mtf.blocks_signals || !mtf.m15.has_history)
         return false;
      if(regime.regime == REGIME_ABNORMAL || regime.regime == REGIME_UNKNOWN)
         return false;

      const int bars_needed = 50;
      if(Bars(_Symbol, m_tf) < bars_needed || BarsCalculated(m_atr_handle) < bars_needed)
         return false;

      MqlRates rates[];
      double atr_b[];
      ArraySetAsSeries(rates, true);
      ArraySetAsSeries(atr_b, true);

      if(CopyRates(_Symbol, m_tf, 0, bars_needed, rates) < bars_needed) return false;
      if(CopyBuffer(m_atr_handle, 0, 0, 5, atr_b) < 5)                  return false;

      const double atr = atr_b[1];
      if(atr <= 0.0)
         return false;

      // Find most recent confirmed swing high and swing low (2-bar fractal, starting from bar 3)
      double last_swing_high = 0.0;
      double prev_swing_high = 0.0;
      double last_swing_low  = 0.0;
      double prev_swing_low  = 0.0;

      for(int i = 3; i < bars_needed - 2; i++)
      {
         if(rates[i].high > rates[i - 1].high && rates[i].high > rates[i - 2].high &&
            rates[i].high > rates[i + 1].high && rates[i].high > rates[i + 2].high)
         {
            if(last_swing_high == 0.0) last_swing_high = rates[i].high;
            else if(prev_swing_high == 0.0) prev_swing_high = rates[i].high;
         }

         if(rates[i].low < rates[i - 1].low && rates[i].low < rates[i - 2].low &&
            rates[i].low < rates[i + 1].low && rates[i].low < rates[i + 2].low)
         {
            if(last_swing_low == 0.0) last_swing_low = rates[i].low;
            else if(prev_swing_low == 0.0) prev_swing_low = rates[i].low;
         }

         if(prev_swing_high > 0.0 && prev_swing_low > 0.0)
            break;
      }

      if(last_swing_high <= 0.0 || last_swing_low <= 0.0)
         return false;

      // Detect recent FVG (bars 1..5)
      bool has_bull_fvg = false;
      bool has_bear_fvg = false;
      for(int i = 1; i <= 3; i++)
      {
         if(rates[i].low > rates[i + 2].high + 0.1 * atr)
            has_bull_fvg = true;
         if(rates[i].high < rates[i + 2].low - 0.1 * atr)
            has_bear_fvg = true;
      }

      // Bullish structure events:
      // 1) BOS/CHoCH: close[1] breaks above last_swing_high (and close[2] <= last_swing_high)
      const bool bull_bos = (rates[1].close > last_swing_high && rates[2].close <= last_swing_high);
      // 2) Liquidity sweep: wick below last_swing_low, close back above it + bullish close
      const bool bull_sweep = (rates[1].low < last_swing_low && rates[1].close > last_swing_low && rates[1].close > rates[1].open);

      int bull_events = 0;
      if(bull_bos)     bull_events++;
      if(bull_sweep)   bull_events++;
      if(has_bull_fvg) bull_events++;

      if(bull_events >= 2 && (bull_bos || bull_sweep) && !(mtf.d1.bias == DIR_SELL && mtf.h4.bias == DIR_SELL))
      {
         const double entry = ask;
         const double sl_ref = bull_sweep ? (rates[1].low - 0.25 * atr) : (last_swing_low - 0.25 * atr);
         const double sl     = NormalizeDouble(MathMax(entry - 2.0 * atr, MathMin(entry - 1.0 * atr, sl_ref)), spec.digits);
         const double risk   = entry - sl;
         if(risk <= spec.point)
            return false;

         const double tp = NormalizeDouble(entry + MathMax(2.0 * risk, profile.default_tp_atr_mult * atr), spec.digits);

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
         out.bar_time      = rates[1].time;
         out.is_valid      = (out.expected_r >= 1.5);
         return out.is_valid;
      }

      // Bearish structure events:
      const bool bear_bos   = (rates[1].close < last_swing_low && rates[2].close >= last_swing_low);
      const bool bear_sweep = (rates[1].high > last_swing_high && rates[1].close < last_swing_high && rates[1].close < rates[1].open);

      int bear_events = 0;
      if(bear_bos)     bear_events++;
      if(bear_sweep)   bear_events++;
      if(has_bear_fvg) bear_events++;

      if(bear_events >= 2 && (bear_bos || bear_sweep) && !(mtf.d1.bias == DIR_BUY && mtf.h4.bias == DIR_BUY))
      {
         const double entry = bid;
         const double sl_ref = bear_sweep ? (rates[1].high + 0.25 * atr) : (last_swing_high + 0.25 * atr);
         const double sl     = NormalizeDouble(MathMin(entry + 2.0 * atr, MathMax(entry + 1.0 * atr, sl_ref)), spec.digits);
         const double risk   = sl - entry;
         if(risk <= spec.point)
            return false;

         const double tp = NormalizeDouble(entry - MathMax(2.0 * risk, profile.default_tp_atr_mult * atr), spec.digits);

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
         out.bar_time      = rates[1].time;
         out.is_valid      = (out.expected_r >= 1.5);
         return out.is_valid;
      }

      return false;
   }
};

#endif // __OB_MAAT_STRATEGY_STRUCTURE_MQH__
