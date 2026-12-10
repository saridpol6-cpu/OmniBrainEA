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

   void ReleaseHandles()
   {
      if(m_bands_handle != INVALID_HANDLE) { IndicatorRelease(m_bands_handle); m_bands_handle = INVALID_HANDLE; }
      if(m_atr_handle   != INVALID_HANDLE) { IndicatorRelease(m_atr_handle);   m_atr_handle   = INVALID_HANDLE; }
   }

public:
   CMeanReversionStrategy()
   {
      m_tf           = PERIOD_M15;
      m_bands_handle = INVALID_HANDLE;
      m_atr_handle   = INVALID_HANDLE;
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

      if(Bars(_Symbol, m_tf) < 30 ||
         BarsCalculated(m_bands_handle) < 30 ||
         BarsCalculated(m_atr_handle) < 30)
      {
         return false;
      }

      MqlRates rates[];
      double bb_mid[], bb_upper[], bb_lower[], atr_b[];
      ArraySetAsSeries(rates, true);
      ArraySetAsSeries(bb_mid, true);
      ArraySetAsSeries(bb_upper, true);
      ArraySetAsSeries(bb_lower, true);
      ArraySetAsSeries(atr_b, true);

      if(CopyRates(_Symbol, m_tf, 0, 10, rates) < 10)    return false;
      if(CopyBuffer(m_bands_handle, 0, 0, 5, bb_mid) < 5)   return false;
      if(CopyBuffer(m_bands_handle, 1, 0, 5, bb_upper) < 5) return false;
      if(CopyBuffer(m_bands_handle, 2, 0, 5, bb_lower) < 5) return false;
      if(CopyBuffer(m_atr_handle, 0, 0, 5, atr_b) < 5)      return false;

      const double atr = atr_b[1];
      if(atr <= 0.0)
         return false;

      const double band_width = bb_upper[1] - bb_lower[1];
      if(band_width < 1.5 * atr)
         return false;

      const double sl_mult = MathMax(1.0, profile.default_sl_atr_mult);

      // BUY fade at lower band with rejection close back inside
      const bool touched_lower = (rates[1].low <= bb_lower[1] || rates[2].low <= bb_lower[2]);
      const bool bull_reject   = (rates[1].close > bb_lower[1] && rates[1].close > rates[1].open && rates[1].close < bb_mid[1]);
      if(touched_lower && bull_reject)
      {
         const double entry = ask;
         const double extreme_low = MathMin(rates[1].low, rates[2].low);
         const double sl = NormalizeDouble(MathMin(entry - sl_mult * atr, extreme_low - 0.5 * atr), spec.digits);
         const double tp = NormalizeDouble(bb_mid[1], spec.digits);
         const double risk = entry - sl;
         if(risk <= spec.point || tp <= entry)
            return false;

         const double exp_r = (tp - entry) / risk;
         if(exp_r < 1.2)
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
         out.bar_time      = rates[1].time;
         out.is_valid      = true;
         return true;
      }

      // SELL fade at upper band with rejection close back inside
      const bool touched_upper = (rates[1].high >= bb_upper[1] || rates[2].high >= bb_upper[2]);
      const bool bear_reject   = (rates[1].close < bb_upper[1] && rates[1].close < rates[1].open && rates[1].close > bb_mid[1]);
      if(touched_upper && bear_reject)
      {
         const double entry = bid;
         const double extreme_high = MathMax(rates[1].high, rates[2].high);
         const double sl = NormalizeDouble(MathMax(entry + sl_mult * atr, extreme_high + 0.5 * atr), spec.digits);
         const double tp = NormalizeDouble(bb_mid[1], spec.digits);
         const double risk = sl - entry;
         if(risk <= spec.point || tp >= entry)
            return false;

         const double exp_r = (entry - tp) / risk;
         if(exp_r < 1.2)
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
         out.bar_time      = rates[1].time;
         out.is_valid      = true;
         return true;
      }

      return false;
   }
};

#endif // __OB_MAAT_STRATEGY_MEANREVERSION_MQH__
