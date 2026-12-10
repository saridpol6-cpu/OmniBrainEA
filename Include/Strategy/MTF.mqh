//+------------------------------------------------------------------+
//|                                                          MTF.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Multi-Timeframe Context Analyzer (D1/H4/H1/M15/M5)       |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_STRATEGY_MTF_MQH__
#define __OB_MAAT_STRATEGY_MTF_MQH__

#include "Regime.mqh"

//+------------------------------------------------------------------+
//| Single Timeframe Context                                         |
//+------------------------------------------------------------------+
struct TFContext
{
   ENUM_TIMEFRAMES       timeframe;
   bool                  has_history;
   ENUM_SIGNAL_DIRECTION bias;
   double                close_price;
   double                ema_fast;
   double                ema_slow;
   double                atr_price;
   double                slope_atr;
   datetime              bar_time;

   void Reset(const ENUM_TIMEFRAMES tf = PERIOD_CURRENT)
   {
      timeframe   = tf;
      has_history = false;
      bias        = DIR_NONE;
      close_price = 0.0;
      ema_fast    = 0.0;
      ema_slow    = 0.0;
      atr_price   = 0.0;
      slope_atr   = 0.0;
      bar_time    = 0;
   }
};

//+------------------------------------------------------------------+
//| Multi-Timeframe Aggregated Context                               |
//+------------------------------------------------------------------+
struct MTFContext
{
   TFContext d1;
   TFContext h4;
   TFContext h1;
   TFContext m15;
   TFContext m5;

   bool      all_ready;
   bool      blocks_signals;
   string    missing_tfs;
   string    bias_label;
   int       bull_score;
   int       bear_score;
   bool      buy_aligned;
   bool      sell_aligned;

   void Reset()
   {
      d1.Reset(PERIOD_D1);
      h4.Reset(PERIOD_H4);
      h1.Reset(PERIOD_H1);
      m15.Reset(PERIOD_M15);
      m5.Reset(PERIOD_M5);
      all_ready      = false;
      blocks_signals = true;
      missing_tfs    = "ALL";
      bias_label     = "NO_DATA";
      bull_score     = 0;
      bear_score     = 0;
      buy_aligned    = false;
      sell_aligned   = false;
   }
};

//+------------------------------------------------------------------+
//| CMTFAnalyzer: Strictly _Symbol, Cached Handles, Bounded History  |
//+------------------------------------------------------------------+
class CMTFAnalyzer
{
private:
   struct TFHandles
   {
      ENUM_TIMEFRAMES tf;
      string          name;
      int             ema_fast;
      int             ema_slow;
      int             atr;

      void Reset(const ENUM_TIMEFRAMES t = PERIOD_CURRENT, const string n = "")
      {
         tf       = t;
         name     = n;
         ema_fast = INVALID_HANDLE;
         ema_slow = INVALID_HANDLE;
         atr      = INVALID_HANDLE;
      }
   };

   TFHandles m_tf[5];
   datetime  m_cached_bar_time[5];
   TFContext m_cached_ctx[5];

   void ReleaseAll()
   {
      for(int i = 0; i < 5; i++)
      {
         m_tf[i].ema_fast = INVALID_HANDLE;
         m_tf[i].ema_slow = INVALID_HANDLE;
         m_tf[i].atr      = INVALID_HANDLE;
         m_cached_bar_time[i] = 0;
         m_cached_ctx[i].Reset(m_tf[i].tf);
      }
   }

   bool EvaluateOne(const int idx, TFContext &out)
   {
      out.Reset(m_tf[idx].tf);

      const datetime cur_bar = iTime(_Symbol, m_tf[idx].tf, 0);
      if(cur_bar > 0 && cur_bar == m_cached_bar_time[idx] && m_cached_ctx[idx].has_history)
      {
         out = m_cached_ctx[idx];
         return true;
      }

      const int bars_needed = 120;
      if(bars_needed > OB_MAX_INDICATOR_BARS)
         return false;

      if(Bars(_Symbol, m_tf[idx].tf) < 60)
         return false;

      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      const int copied = CopyRates(_Symbol, m_tf[idx].tf, 0, bars_needed, rates);
      if(copied < 60)
         return false;

      double ema_f1 = 0.0, ema_f3 = 0.0, ema_s1 = 0.0, ema_s3 = 0.0;
      if(!CRegimeEngine::ComputeEMA(rates, copied, 20, ema_f1, ema_f3, 3) ||
         !CRegimeEngine::ComputeEMA(rates, copied, 50, ema_s1, ema_s3, 3))
      {
         return false;
      }

      const double atr_val = CRegimeEngine::ComputeWilderATR(rates, copied, 14);
      if(atr_val <= 0.0)
         return false;

      out.has_history = true;
      out.close_price = rates[1].close;
      out.ema_fast    = ema_f1;
      out.ema_slow    = ema_s1;
      out.atr_price   = atr_val;
      out.slope_atr   = (ema_f1 - ema_f3) / (2.0 * atr_val);
      out.bar_time    = rates[1].time;

      if(out.close_price > out.ema_fast && out.ema_fast > out.ema_slow && out.slope_atr > 0.01)
         out.bias = DIR_BUY;
      else if(out.close_price < out.ema_fast && out.ema_fast < out.ema_slow && out.slope_atr < -0.01)
         out.bias = DIR_SELL;
      else
         out.bias = DIR_NONE;

      if(cur_bar > 0)
      {
         m_cached_bar_time[idx] = cur_bar;
         m_cached_ctx[idx]      = out;
      }
      return true;
   }

public:
   CMTFAnalyzer()
   {
      m_tf[0].Reset(PERIOD_D1,  "D1");
      m_tf[1].Reset(PERIOD_H4,  "H4");
      m_tf[2].Reset(PERIOD_H1,  "H1");
      m_tf[3].Reset(PERIOD_M15, "M15");
      m_tf[4].Reset(PERIOD_M5,  "M5");
      for(int i = 0; i < 5; i++)
      {
         m_cached_bar_time[i] = 0;
         m_cached_ctx[i].Reset(m_tf[i].tf);
      }
   }

   ~CMTFAnalyzer()
   {
      Deinit();
   }

   bool Init()
   {
      Deinit();
      return true;
   }

   int GetHandleCount() const { return 0; }

   void Deinit()
   {
      ReleaseAll();
   }

   bool Evaluate(MTFContext &out)
   {
      out.Reset();

      const bool ok_d1  = EvaluateOne(0, out.d1);
      const bool ok_h4  = EvaluateOne(1, out.h4);
      const bool ok_h1  = EvaluateOne(2, out.h1);
      const bool ok_m15 = EvaluateOne(3, out.m15);
      const bool ok_m5  = EvaluateOne(4, out.m5);

      string missing = "";
      if(!ok_d1)  missing += "D1 ";
      if(!ok_h4)  missing += "H4 ";
      if(!ok_h1)  missing += "H1 ";
      if(!ok_m15) missing += "M15 ";
      if(!ok_m5)  missing += "M5 ";
      StringTrimRight(missing);

      out.missing_tfs    = (missing == "") ? "NONE" : missing;
      out.all_ready      = (ok_d1 && ok_h4 && ok_h1 && ok_m15 && ok_m5);

      // Core requirement: H1 + at least one entry TF (M15 or M5). Missing D1/H4 degrades gracefully.
      const bool core_ready = (ok_h1 && (ok_m15 || ok_m5));
      out.blocks_signals = !core_ready;

      if(!core_ready)
      {
         out.bias_label = "NO_DATA";
         return false;
      }

      // Weighted bias: D1(3), H4(3), H1(2), M15(1), M5(1)
      int bull = 0, bear = 0, max_w = 0;
      if(ok_d1)  { max_w += 3; if(out.d1.bias  == DIR_BUY) bull += 3; else if(out.d1.bias  == DIR_SELL) bear += 3; }
      if(ok_h4)  { max_w += 3; if(out.h4.bias  == DIR_BUY) bull += 3; else if(out.h4.bias  == DIR_SELL) bear += 3; }
      if(ok_h1)  { max_w += 2; if(out.h1.bias  == DIR_BUY) bull += 2; else if(out.h1.bias  == DIR_SELL) bear += 2; }
      if(ok_m15) { max_w += 1; if(out.m15.bias == DIR_BUY) bull += 1; else if(out.m15.bias == DIR_SELL) bear += 1; }
      if(ok_m5)  { max_w += 1; if(out.m5.bias  == DIR_BUY) bull += 1; else if(out.m5.bias  == DIR_SELL) bear += 1; }

      out.bull_score = bull;
      out.bear_score = bear;

      // Alignment: available HTF (D1/H4) must not oppose, and H1/M15/M5 confirm
      const bool htf_no_sell = ((!ok_d1 || out.d1.bias != DIR_SELL) && (!ok_h4 || out.h4.bias != DIR_SELL));
      const bool htf_no_buy  = ((!ok_d1 || out.d1.bias != DIR_BUY)  && (!ok_h4 || out.h4.bias != DIR_BUY));
      const int  req_score   = (max_w >= 8) ? 5 : MathMax(2, (int)MathCeil((double)max_w * 0.5));

      out.buy_aligned  = (htf_no_sell && bull >= req_score &&
                          (out.h1.bias == DIR_BUY  || out.m15.bias == DIR_BUY  || out.m5.bias == DIR_BUY));
      out.sell_aligned = (htf_no_buy  && bear >= req_score &&
                          (out.h1.bias == DIR_SELL || out.m15.bias == DIR_SELL || out.m5.bias == DIR_SELL));

      if(bull >= req_score + 1 && bear <= 2)
         out.bias_label = "BULLISH";
      else if(bear >= req_score + 1 && bull <= 2)
         out.bias_label = "BEARISH";
      else if(bull > 0 && bear > 0)
         out.bias_label = "MIXED";
      else
         out.bias_label = "NEUTRAL";

      return true;
   }
};

#endif // __OB_MAAT_STRATEGY_MTF_MQH__
