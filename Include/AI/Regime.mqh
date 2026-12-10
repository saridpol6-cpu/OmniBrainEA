//+------------------------------------------------------------------+
//|                                                       Regime.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|                AI Regime Adapter (5-Class Regime)                |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_AI_REGIME_MQH__
#define __OB_MAAT_AI_REGIME_MQH__

#include "../Core/Contracts.mqh"
#include "ONNX.mqh"

//+------------------------------------------------------------------+
//| Regime Inference Adapter (New-Bar / Event Cadence Only)          |
//+------------------------------------------------------------------+
class CAIRegimeAdapter
{
private:
   CONNXModelRunner m_runner;
   datetime         m_last_bar_time;
   ENUM_REGIME_TYPE m_regime;
   double           m_probs[5];
   string           m_last_error;

   ENUM_REGIME_TYPE IndexToRegime(const int idx) const
   {
      switch(idx)
      {
         case 0: return REGIME_SIDEWAY;
         case 1: return REGIME_BULL_TREND;
         case 2: return REGIME_BEAR_TREND;
         case 3: return REGIME_HIGH_VOLATILITY;
         case 4: return REGIME_ABNORMAL;
         default: return REGIME_UNKNOWN;
      }
   }

public:
                    CAIRegimeAdapter()
   {
      m_last_bar_time = 0;
      m_regime        = REGIME_UNKNOWN;
      ArrayInitialize(m_probs, 0.0);
      m_last_error    = "";
   }

                   ~CAIRegimeAdapter()
   {
      Deinit();
   }

   bool             Init(const string model_path = "Models/ob_maat_regime_v1.onnx",
                         const string expected_sha256 = "",
                         const string model_version = "1.0.0",
                         const bool required = false)
   {
      ONNXModelSpec spec;
      spec.Reset();
      spec.model_key       = "regime";
      spec.file_path       = model_path;
      spec.version         = model_version;
      spec.expected_sha256 = expected_sha256;
      spec.input_name      = "features";
      spec.output_name     = "regime_probs";
      spec.input_dim       = 24;
      spec.output_dim      = 5;
      spec.required        = required;

      m_last_bar_time = 0;
      m_regime        = REGIME_UNKNOWN;
      ArrayInitialize(m_probs, 0.0);

      bool ok = m_runner.Init(spec);
      m_last_error = m_runner.GetLastErrorText();
      return ok;
   }

   void             Deinit()
   {
      m_runner.Release();
   }

   // Runs ONLY on new bar or explicit event trigger; never every tick
   bool             Evaluate(const datetime bar_time, const float &features[], const bool force_event = false)
   {
      if(!m_runner.IsActive())
      {
         m_regime     = REGIME_UNKNOWN;
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      if(!force_event && bar_time > 0 && bar_time == m_last_bar_time)
         return true;

      float raw_out[];
      if(!m_runner.Run(features, raw_out))
      {
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      if(ArraySize(raw_out) != 5)
      {
         m_last_error = "Regime output size != 5";
         return false;
      }

      double sum = 0.0;
      for(int i = 0; i < 5; i++)
      {
         if(!MathIsValidNumber(raw_out[i]) || raw_out[i] < 0.0f)
         {
            m_last_error = "Regime output contains NaN/Inf/negative";
            return false;
         }
         sum += (double)raw_out[i];
      }

      if(!MathIsValidNumber(sum) || sum <= 1e-9)
      {
         m_last_error = "Regime probabilities sum invalid";
         return false;
      }

      int best_idx = 0;
      double best_p = -1.0;
      for(int i = 0; i < 5; i++)
      {
         m_probs[i] = (double)raw_out[i] / sum;
         if(m_probs[i] > best_p)
         {
            best_p   = m_probs[i];
            best_idx = i;
         }
      }

      m_regime = IndexToRegime(best_idx);
      if(bar_time > 0)
         m_last_bar_time = bar_time;
      m_last_error = "";
      return true;
   }

   ENUM_SYSTEM_STATUS GetStatus() const          { return m_runner.GetStatus(); }
   ENUM_REGIME_TYPE   GetRegime() const          { return m_regime; }
   double             GetLastInferenceMs() const { return m_runner.GetLastInferenceMs(); }
   string             GetLastErrorText() const   { return (StringLen(m_last_error) > 0) ? m_last_error : m_runner.GetLastErrorText(); }
};

#endif // __OB_MAAT_AI_REGIME_MQH__
