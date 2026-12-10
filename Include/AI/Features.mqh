//+------------------------------------------------------------------+
//|                                                     Features.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Local Feature Extraction & Schema Normalization          |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_AI_FEATURES_MQH__
#define __OB_MAAT_AI_FEATURES_MQH__

#include "../Core/Contracts.mqh"

#define OB_AI_FEATURE_SCHEMA_VERSION "1.0.0"
#define OB_AI_MARKET_FEATURE_COUNT   24
#define OB_AI_RECOVERY_FEATURE_COUNT 32
#define OB_AI_FEATURE_CLIP_MIN       -5.0
#define OB_AI_FEATURE_CLIP_MAX       5.0

//+------------------------------------------------------------------+
//| Single-Symbol Feature Extractor (No Market Watch Scanning)       |
//+------------------------------------------------------------------+
class CAIFeatureExtractor
{
private:
   ENUM_TIMEFRAMES m_tf;
   bool            m_initialized;
   string          m_last_error;
   int             m_last_clipped_count;
   double          m_last_drift_ratio;

   // Cached indicator handles (strictly _Symbol)
   int             m_h_atr;
   int             m_h_ema20;
   int             m_h_ema50;
   int             m_h_ema200;
   int             m_h_rsi14;
   int             m_h_adx14;
   int             m_h_bands;
   int             m_h_h1_ema20;
   int             m_h_h1_ema50;
   int             m_h_h1_atr;

   double          ClampFeature(const double val, int &clipped_count) const
   {
      if(!MathIsValidNumber(val))
      {
         clipped_count++;
         return 0.0;
      }
      if(val < OB_AI_FEATURE_CLIP_MIN) { clipped_count++; return OB_AI_FEATURE_CLIP_MIN; }
      if(val > OB_AI_FEATURE_CLIP_MAX) { clipped_count++; return OB_AI_FEATURE_CLIP_MAX; }
      return val;
   }

   double          ClampFeature(const double val) const
   {
      int dummy = 0;
      return ClampFeature(val, dummy);
   }

   bool            ReadBuffer(const int handle, const int buffer_idx, const int start_pos, const int count, double &dst[])
   {
      if(handle == INVALID_HANDLE)
      {
         m_last_error = "Invalid indicator handle";
         return false;
      }
      ArrayResize(dst, count);
      ArraySetAsSeries(dst, true);
      int copied = CopyBuffer(handle, buffer_idx, start_pos, count, dst);
      if(copied < count)
      {
         m_last_error = StringFormat("CopyBuffer insufficient bars (%d < %d)", copied, count);
         return false;
      }
      for(int i = 0; i < count; i++)
      {
         if(!MathIsValidNumber(dst[i]))
         {
            m_last_error = "Indicator buffer contains NaN/Inf";
            return false;
         }
      }
      return true;
   }

   void            ReleaseHandle(int &handle)
   {
      if(handle != INVALID_HANDLE)
      {
         IndicatorRelease(handle);
         handle = INVALID_HANDLE;
      }
   }

public:
                   CAIFeatureExtractor()
   {
      m_tf                 = PERIOD_CURRENT;
      m_initialized        = false;
      m_last_error         = "";
      m_last_clipped_count = 0;
      m_last_drift_ratio   = 0.0;
      m_h_atr       = INVALID_HANDLE;
      m_h_ema20     = INVALID_HANDLE;
      m_h_ema50     = INVALID_HANDLE;
      m_h_ema200    = INVALID_HANDLE;
      m_h_rsi14     = INVALID_HANDLE;
      m_h_adx14     = INVALID_HANDLE;
      m_h_bands     = INVALID_HANDLE;
      m_h_h1_ema20  = INVALID_HANDLE;
      m_h_h1_ema50  = INVALID_HANDLE;
      m_h_h1_atr    = INVALID_HANDLE;
   }

                  ~CAIFeatureExtractor()
   {
      Deinit();
   }

   bool            Init(const ENUM_TIMEFRAMES tf = PERIOD_CURRENT)
   {
      Deinit();
      m_tf = tf;

      // Strictly _Symbol only
      m_h_atr      = iATR(_Symbol, m_tf, 14);
      m_h_ema20    = iMA(_Symbol, m_tf, 20, 0, MODE_EMA, PRICE_CLOSE);
      m_h_ema50    = iMA(_Symbol, m_tf, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_h_ema200   = iMA(_Symbol, m_tf, 200, 0, MODE_EMA, PRICE_CLOSE);
      m_h_rsi14    = iRSI(_Symbol, m_tf, 14, PRICE_CLOSE);
      m_h_adx14    = iADX(_Symbol, m_tf, 14);
      m_h_bands    = iBands(_Symbol, m_tf, 20, 0, 2.0, PRICE_CLOSE);

      m_h_h1_ema20 = iMA(_Symbol, PERIOD_H1, 20, 0, MODE_EMA, PRICE_CLOSE);
      m_h_h1_ema50 = iMA(_Symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_h_h1_atr   = iATR(_Symbol, PERIOD_H1, 14);

      if(m_h_atr == INVALID_HANDLE || m_h_ema20 == INVALID_HANDLE || m_h_ema50 == INVALID_HANDLE ||
         m_h_ema200 == INVALID_HANDLE || m_h_rsi14 == INVALID_HANDLE || m_h_adx14 == INVALID_HANDLE ||
         m_h_bands == INVALID_HANDLE || m_h_h1_ema20 == INVALID_HANDLE || m_h_h1_ema50 == INVALID_HANDLE ||
         m_h_h1_atr == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Failed to create indicator handles for %s (err=%d)", _Symbol, GetLastError());
         Deinit();
         return false;
      }

      m_initialized = true;
      m_last_error  = "";
      return true;
   }

   void            Deinit()
   {
      ReleaseHandle(m_h_atr);
      ReleaseHandle(m_h_ema20);
      ReleaseHandle(m_h_ema50);
      ReleaseHandle(m_h_ema200);
      ReleaseHandle(m_h_rsi14);
      ReleaseHandle(m_h_adx14);
      ReleaseHandle(m_h_bands);
      ReleaseHandle(m_h_h1_ema20);
      ReleaseHandle(m_h_h1_ema50);
      ReleaseHandle(m_h_h1_atr);
      m_initialized = false;
   }

   string          GetSchemaVersion() const { return OB_AI_FEATURE_SCHEMA_VERSION; }
   string          GetLastErrorText() const { return m_last_error; }
   bool            IsInitialized() const    { return m_initialized; }
   int             GetLastClippedCount() const { return m_last_clipped_count; }
   double          GetLastDriftRatio() const   { return m_last_drift_ratio; }

   // Build 24 normalized market features from closed bars (shift >= 1)
   bool            ExtractMarketFeatures(float &out_features[])
   {
      if(!m_initialized)
      {
         m_last_error = "FeatureExtractor not initialized";
         return false;
      }

      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      const int bars_needed = 25;
      if(CopyRates(_Symbol, m_tf, 1, bars_needed, rates) < bars_needed)
      {
         m_last_error = StringFormat("Insufficient rates for %s (%d needed)", _Symbol, bars_needed);
         return false;
      }

      double atr[], ema20[], ema50[], ema200[], rsi[], adx_main[], adx_plus[], adx_minus[];
      double bb_mid[], bb_upper[], bb_lower[], h1_ema20[], h1_ema50[], h1_atr[];

      if(!ReadBuffer(m_h_atr, 0, 1, 21, atr))         return false;
      if(!ReadBuffer(m_h_ema20, 0, 1, 5, ema20))      return false;
      if(!ReadBuffer(m_h_ema50, 0, 1, 2, ema50))      return false;
      if(!ReadBuffer(m_h_ema200, 0, 1, 2, ema200))    return false;
      if(!ReadBuffer(m_h_rsi14, 0, 1, 2, rsi))        return false;
      if(!ReadBuffer(m_h_adx14, 0, 1, 2, adx_main))   return false;
      if(!ReadBuffer(m_h_adx14, 1, 1, 2, adx_plus))   return false;
      if(!ReadBuffer(m_h_adx14, 2, 1, 2, adx_minus))  return false;
      if(!ReadBuffer(m_h_bands, 0, 1, 2, bb_mid))     return false;
      if(!ReadBuffer(m_h_bands, 1, 1, 2, bb_upper))   return false;
      if(!ReadBuffer(m_h_bands, 2, 1, 2, bb_lower))   return false;
      if(!ReadBuffer(m_h_h1_ema20, 0, 1, 2, h1_ema20))return false;
      if(!ReadBuffer(m_h_h1_ema50, 0, 1, 2, h1_ema50))return false;
      if(!ReadBuffer(m_h_h1_atr, 0, 1, 2, h1_atr))    return false;

      double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      if(point <= 0.0) point = 0.00001;

      double atr_cur = MathMax(atr[0], point);
      double close0  = rates[0].close;
      if(close0 <= 0.0)
      {
         m_last_error = "Invalid close price";
         return false;
      }

      double atr_sum = 0.0;
      double vol_sum = 0.0;
      for(int i = 0; i < 20; i++)
      {
         atr_sum += atr[i];
         vol_sum += (double)rates[i].tick_volume;
      }
      double atr_mean = MathMax(atr_sum / 20.0, point);
      double vol_mean = MathMax(vol_sum / 20.0, 1.0);

      double bar_range = MathMax(rates[0].high - rates[0].low, point);
      double bb_half   = MathMax(0.5 * (bb_upper[0] - bb_lower[0]), point);
      // DEF-009: Use closed bar's historical spread to match training feature df["spread"]
      double spread_pts= (rates[0].spread > 0) ? (double)rates[0].spread : (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
      double spread_px = spread_pts * point;

      MqlDateTime dt;
      TimeToStruct(rates[0].time, dt);
      double hour_rad = 2.0 * M_PI * ((double)dt.hour / 24.0);
      double h1_atr0  = MathMax(h1_atr[0], point);

      int clipped = 0;
      ArrayResize(out_features, OB_AI_MARKET_FEATURE_COUNT);
      out_features[0]  = (float)ClampFeature((rates[0].close - rates[1].close) / atr_cur, clipped);
      out_features[1]  = (float)ClampFeature((rates[0].close - rates[3].close) / atr_cur, clipped);
      out_features[2]  = (float)ClampFeature((rates[0].close - rates[10].close) / atr_cur, clipped);
      out_features[3]  = (float)ClampFeature((close0 - ema20[0]) / atr_cur, clipped);
      out_features[4]  = (float)ClampFeature((close0 - ema50[0]) / atr_cur, clipped);
      out_features[5]  = (float)ClampFeature((close0 - ema200[0]) / atr_cur, clipped);
      out_features[6]  = (float)ClampFeature((ema20[0] - ema50[0]) / atr_cur, clipped);
      out_features[7]  = (float)ClampFeature((ema20[0] - ema20[3]) / (3.0 * atr_cur), clipped);
      out_features[8]  = (float)ClampFeature((rsi[0] - 50.0) / 25.0, clipped);
      out_features[9]  = (float)ClampFeature((adx_main[0] - 25.0) / 15.0, clipped);
      out_features[10] = (float)ClampFeature((adx_plus[0] - adx_minus[0]) / 50.0, clipped);
      out_features[11] = (float)ClampFeature((atr_cur / close0) * 100.0, clipped);
      out_features[12] = (float)ClampFeature((atr_cur / atr_mean) - 1.0, clipped);
      out_features[13] = (float)ClampFeature(((bb_upper[0] - bb_lower[0]) / close0) * 100.0, clipped);
      out_features[14] = (float)ClampFeature((close0 - bb_mid[0]) / bb_half, clipped);
      out_features[15] = (float)ClampFeature((bar_range / atr_cur) - 1.0, clipped);
      out_features[16] = (float)ClampFeature((rates[0].close - rates[0].open) / bar_range, clipped);
      out_features[17] = (float)ClampFeature((rates[0].high - MathMax(rates[0].open, rates[0].close)) / bar_range, clipped);
      out_features[18] = (float)ClampFeature((MathMin(rates[0].open, rates[0].close) - rates[0].low) / bar_range, clipped);
      out_features[19] = (float)ClampFeature(spread_px / atr_cur, clipped);
      out_features[20] = (float)ClampFeature(((double)rates[0].tick_volume / vol_mean) - 1.0, clipped);
      out_features[21] = (float)ClampFeature((h1_ema20[0] - h1_ema50[0]) / h1_atr0, clipped);
      out_features[22] = (float)ClampFeature(MathSin(hour_rad), clipped);
      out_features[23] = (float)ClampFeature(MathCos(hour_rad), clipped);
      m_last_clipped_count = clipped;
      m_last_drift_ratio   = (double)clipped / (double)OB_AI_MARKET_FEATURE_COUNT;

      for(int i = 0; i < OB_AI_MARKET_FEATURE_COUNT; i++)
      {
         if(!MathIsValidNumber(out_features[i]))
         {
            m_last_error = StringFormat("Feature[%d] is NaN/Inf", i);
            return false;
         }
      }

      m_last_error = "";
      return true;
   }

   // Build 32 normalized features (24 market + 8 position/basket context)
   bool            ExtractRecoveryFeatures(const PositionSummary &pos,
                                           const BasketSummary &basket,
                                           const double equity,
                                           const double margin_level,
                                           float &out_features[])
   {
      float mkt[];
      if(!ExtractMarketFeatures(mkt))
         return false;

      ArrayResize(out_features, OB_AI_RECOVERY_FEATURE_COUNT);
      for(int i = 0; i < OB_AI_MARKET_FEATURE_COUNT; i++)
         out_features[i] = mkt[i];

      double safe_equity = MathMax(equity, 1.0);
      double has_pos     = (pos.total_count > 0) ? 1.0 : 0.0;
      double net_dir     = 0.0;
      if(pos.net_volume > 1e-9)       net_dir = 1.0;
      else if(pos.net_volume < -1e-9) net_dir = -1.0;

      double total_lots  = pos.buy_volume + pos.sell_volume;
      double pnl_pct     = (pos.net_floating_pnl / safe_equity) * 100.0;
      double ml_norm     = (margin_level > 0.0) ? (margin_level / 1000.0) : 0.0;

      out_features[24] = (float)ClampFeature(has_pos);
      out_features[25] = (float)ClampFeature(net_dir);
      out_features[26] = (float)ClampFeature(total_lots);
      out_features[27] = (float)ClampFeature((double)basket.grid_levels / 5.0);
      out_features[28] = (float)ClampFeature(basket.hedge_active ? 1.0 : 0.0);
      out_features[29] = (float)ClampFeature(pnl_pct);
      out_features[30] = (float)ClampFeature(basket.basket_dd_pct / 10.0);
      out_features[31] = (float)ClampFeature(ml_norm);

      for(int i = 0; i < OB_AI_RECOVERY_FEATURE_COUNT; i++)
      {
         if(!MathIsValidNumber(out_features[i]))
         {
            m_last_error = StringFormat("Recovery feature[%d] is NaN/Inf", i);
            return false;
         }
      }

      m_last_error = "";
      return true;
   }
};

#endif // __OB_MAAT_AI_FEATURES_MQH__
