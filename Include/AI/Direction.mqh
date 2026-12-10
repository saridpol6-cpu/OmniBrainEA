//+------------------------------------------------------------------+
//|                                                    Direction.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|              AI Direction Adapter (BUY / SELL / HOLD)            |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_AI_DIRECTION_MQH__
#define __OB_MAAT_AI_DIRECTION_MQH__

#include "../Core/Contracts.mqh"
#include "ONNX.mqh"

//+------------------------------------------------------------------+
//| Direction Inference Adapter (New-Bar / Event Cadence Only)       |
//+------------------------------------------------------------------+
class CAIDirectionAdapter
{
private:
   CONNXModelRunner m_runner;
   datetime         m_last_bar_time;
   double           m_prob_buy;
   double           m_prob_sell;
   double           m_prob_hold;
   double           m_prob_margin;
   double           m_temperature;
   string           m_direction_label;
   string           m_last_error;

   void             ClearResult()
   {
      m_last_bar_time   = 0;
      m_prob_buy        = 0.0;
      m_prob_sell       = 0.0;
      m_prob_hold       = 0.0;
      m_prob_margin     = 0.0;
      m_direction_label = "HOLD";
      m_last_error      = "";
   }

   // Temperature (power) calibration: T>1 softens, T<1 sharpens the probabilities
   void             Calibrate(double &p_buy, double &p_sell, double &p_hold) const
   {
      if(m_temperature == 1.0)
         return; // Raw probabilities (identical to v1.4.0 behaviour)

      const double inv_t = 1.0 / m_temperature;
      const double e_buy  = MathPow(MathMax(p_buy, 1e-12), inv_t);
      const double e_sell = MathPow(MathMax(p_sell, 1e-12), inv_t);
      const double e_hold = MathPow(MathMax(p_hold, 1e-12), inv_t);
      const double e_sum  = e_buy + e_sell + e_hold;

      p_buy  = e_buy / e_sum;
      p_sell = e_sell / e_sum;
      p_hold = e_hold / e_sum;
   }

   // Gap between the top-1 and the top-2 probability (0..1)
   void             UpdateMargin()
   {
      const double hi  = MathMax(m_prob_buy, MathMax(m_prob_sell, m_prob_hold));
      const double lo  = MathMin(m_prob_buy, MathMin(m_prob_sell, m_prob_hold));
      const double mid = m_prob_buy + m_prob_sell + m_prob_hold - hi - lo;
      m_prob_margin = MathMax(0.0, hi - mid);
   }

   bool             ValidateAndNormalizeProbs(const float &raw[], double &p_buy, double &p_sell, double &p_hold)
   {
      if(ArraySize(raw) != 3)
      {
         m_last_error = "Direction output size != 3";
         return false;
      }

      for(int i = 0; i < 3; i++)
      {
         if(!MathIsValidNumber(raw[i]) || raw[i] < 0.0f)
         {
            m_last_error = "Direction output contains NaN/Inf/negative probability";
            return false;
         }
      }

      double sum = (double)raw[0] + (double)raw[1] + (double)raw[2];
      if(!MathIsValidNumber(sum) || sum <= 1e-9)
      {
         m_last_error = "Direction probabilities sum to zero or invalid";
         return false;
      }

      p_buy  = (double)raw[0] / sum;
      p_sell = (double)raw[1] / sum;
      p_hold = (double)raw[2] / sum;
      return true;
   }

public:
                    CAIDirectionAdapter()
   {
      ClearResult();
      m_temperature = 1.0;
   }

                   ~CAIDirectionAdapter()
   {
      Deinit();
   }

   bool             Init(const string model_path = "Models/ob_maat_direction_v1.onnx",
                         const string expected_sha256 = "",
                         const string model_version = "1.0.0",
                         const bool required = true,
                         const double temperature = 1.0)
   {
      ONNXModelSpec spec;
      spec.Reset();
      spec.model_key       = "direction";
      spec.file_path       = model_path;
      spec.version         = model_version;
      spec.expected_sha256 = expected_sha256;
      spec.input_name      = "features";
      spec.output_name     = "probabilities";
      spec.input_dim       = 24;
      spec.output_dim      = 3;
      spec.required        = required;

      ClearResult();
      m_temperature = 1.0;
      if(temperature > 0.0)
         m_temperature = MathMax(OB_AI_CALIBRATION_MIN_T, MathMin(OB_AI_CALIBRATION_MAX_T, temperature));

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
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      if(!force_event && bar_time > 0 && bar_time == m_last_bar_time)
         return true; // Return cached result on intra-bar ticks

      float raw_out[];
      if(!m_runner.Run(features, raw_out))
      {
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      double pb = 0.0, ps = 0.0, ph = 0.0;
      if(!ValidateAndNormalizeProbs(raw_out, pb, ps, ph))
         return false;

      Calibrate(pb, ps, ph);

      m_prob_buy  = pb;
      m_prob_sell = ps;
      m_prob_hold = ph;
      UpdateMargin();

      if(m_prob_buy > m_prob_sell && m_prob_buy > m_prob_hold)
         m_direction_label = "BUY";
      else if(m_prob_sell > m_prob_buy && m_prob_sell > m_prob_hold)
         m_direction_label = "SELL";
      else
         m_direction_label = "HOLD";

      if(bar_time > 0)
         m_last_bar_time = bar_time;
      m_last_error = "";
      return true;
   }

   ENUM_SYSTEM_STATUS GetStatus() const          { return m_runner.GetStatus(); }
   string             GetModelVersion() const    { return m_runner.GetModelVersion(); }
   string             GetDirectionLabel() const  { return m_direction_label; }
   double             GetProbBuy() const         { return m_prob_buy; }
   double             GetProbSell() const        { return m_prob_sell; }
   double             GetProbHold() const        { return m_prob_hold; }
   double             GetEdgeMargin() const      { return m_prob_margin; }
   double             GetTemperature() const     { return m_temperature; }
   double             GetLastInferenceMs() const { return m_runner.GetLastInferenceMs(); }
   datetime           GetLastInferenceAt() const { return m_runner.GetLastInferenceAt(); }
   string             GetLastErrorText() const   { return (StringLen(m_last_error) > 0) ? m_last_error : m_runner.GetLastErrorText(); }
};

#endif // __OB_MAAT_AI_DIRECTION_MQH__
