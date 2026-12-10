//+------------------------------------------------------------------+
//|                                                     Recovery.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         AI Recovery Adapter & Unified AI Coordinator             |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_AI_RECOVERY_MQH__
#define __OB_MAAT_AI_RECOVERY_MQH__

#include "../Core/Contracts.mqh"
#include "ONNX.mqh"
#include "Features.mqh"
#include "Direction.mqh"
#include "Regime.mqh"

//+------------------------------------------------------------------+
//| Recovery Inference Adapter (HOLD/REDUCE/GRID/HEDGE/EXIT)         |
//+------------------------------------------------------------------+
class CAIRecoveryAdapter
{
private:
   CONNXModelRunner        m_runner;
   datetime                m_last_bar_time;
   int                     m_last_pos_count;
   int                     m_last_grid_levels;
   bool                    m_last_hedge_active;
   ENUM_AI_RECOVERY_ACTION m_action;
   double                  m_probs[5];
   string                  m_last_error;

   ENUM_AI_RECOVERY_ACTION IndexToAction(const int idx) const
   {
      switch(idx)
      {
         case 0: return AI_REC_HOLD;
         case 1: return AI_REC_REDUCE;
         case 2: return AI_REC_GRID;
         case 3: return AI_REC_HEDGE;
         case 4: return AI_REC_EXIT;
         default: return AI_REC_HOLD;
      }
   }

public:
                           CAIRecoveryAdapter()
   {
      m_last_bar_time     = 0;
      m_last_pos_count    = -1;
      m_last_grid_levels  = -1;
      m_last_hedge_active = false;
      m_action            = AI_REC_HOLD;
      ArrayInitialize(m_probs, 0.0);
      m_last_error        = "";
   }

                          ~CAIRecoveryAdapter()
   {
      Deinit();
   }

   bool                    Init(const string model_path = "Models/ob_maat_recovery_v1.onnx",
                                const string expected_sha256 = "",
                                const string model_version = "1.0.0",
                                const bool required = false)
   {
      ONNXModelSpec spec;
      spec.Reset();
      spec.model_key       = "recovery";
      spec.file_path       = model_path;
      spec.version         = model_version;
      spec.expected_sha256 = expected_sha256;
      spec.input_name      = "features";
      spec.output_name     = "recovery_probs";
      spec.input_dim       = 32;
      spec.output_dim      = 5;
      spec.required        = required;

      m_last_bar_time     = 0;
      m_last_pos_count    = -1;
      m_last_grid_levels  = -1;
      m_last_hedge_active = false;
      m_action            = AI_REC_HOLD;
      ArrayInitialize(m_probs, 0.0);

      bool ok = m_runner.Init(spec);
      m_last_error = m_runner.GetLastErrorText();
      return ok;
   }

   void                    Deinit()
   {
      m_runner.Release();
   }

   // Runs ONLY on new bar or position/basket state change event
   bool                    Evaluate(const datetime bar_time,
                                    const PositionSummary &pos,
                                    const BasketSummary &basket,
                                    const float &recovery_features[],
                                    const bool force_event = false)
   {
      if(!m_runner.IsActive())
      {
         m_action     = AI_REC_HOLD;
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      bool state_changed = (pos.total_count != m_last_pos_count ||
                            basket.grid_levels != m_last_grid_levels ||
                            basket.hedge_active != m_last_hedge_active);

      if(!force_event && !state_changed && bar_time > 0 && bar_time == m_last_bar_time)
         return true;

      float raw_out[];
      if(!m_runner.Run(recovery_features, raw_out))
      {
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      if(ArraySize(raw_out) != 5)
      {
         m_last_error = "Recovery output size != 5";
         return false;
      }

      double sum = 0.0;
      for(int i = 0; i < 5; i++)
      {
         if(!MathIsValidNumber(raw_out[i]) || raw_out[i] < 0.0f)
         {
            m_last_error = "Recovery output contains NaN/Inf/negative";
            return false;
         }
         sum += (double)raw_out[i];
      }

      if(!MathIsValidNumber(sum) || sum <= 1e-9)
      {
         m_last_error = "Recovery probabilities sum invalid";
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

      m_action            = IndexToAction(best_idx);
      m_last_pos_count    = pos.total_count;
      m_last_grid_levels  = basket.grid_levels;
      m_last_hedge_active = basket.hedge_active;
      if(bar_time > 0)
         m_last_bar_time = bar_time;
      m_last_error = "";
      return true;
   }

   ENUM_SYSTEM_STATUS      GetStatus() const          { return m_runner.GetStatus(); }
   ENUM_AI_RECOVERY_ACTION GetAction() const          { return m_action; }
   double                  GetLastInferenceMs() const { return m_runner.GetLastInferenceMs(); }
   string                  GetLastErrorText() const   { return (StringLen(m_last_error) > 0) ? m_last_error : m_runner.GetLastErrorText(); }
};

//+------------------------------------------------------------------+
//| Unified AI Manager Facade (Advisory Only, Local ONNX Only)       |
//+------------------------------------------------------------------+
class CAIManager
{
private:
   CAIFeatureExtractor m_features;
   CAIDirectionAdapter m_direction;
   CAIRegimeAdapter    m_regime;
   CAIRecoveryAdapter  m_recovery;
   AIStatusInfo        m_status_info;
   bool                m_onnx_required;
   datetime            m_last_bar_time;
   double              m_feature_drift_ema;
   double              m_confidence_ema;
   int                 m_eval_count;

   void                ResolveSpecForKey(const string model_key,
                                         const string fallback_prefix,
                                         const string explicit_sha,
                                         string &out_path,
                                         string &out_version,
                                         string &out_sha) const
   {
      out_path    = CONNXModelRunner::ResolveSymbolModelPath(fallback_prefix, _Symbol);
      out_version = "1.0.0";
      out_sha     = explicit_sha;

      string mf_file = "", mf_ver = "1.0.0", mf_sha = "";
      if(CONNXModelRunner::ResolveManifestModelSpec(model_key, _Symbol, mf_file, mf_ver, mf_sha))
      {
         if(CONNXModelRunner::ModelFileExists(mf_file))
            out_path = mf_file;
         out_version = mf_ver;
         if(StringLen(out_sha) == 0 && StringLen(mf_sha) > 0 && out_path == mf_file)
            out_sha = mf_sha;
      }
   }

public:
                       CAIManager()
   {
      m_onnx_required     = true;
      m_last_bar_time     = 0;
      m_feature_drift_ema = 0.0;
      m_confidence_ema    = 0.0;
      m_eval_count        = 0;
      m_status_info.Reset();
   }

                      ~CAIManager()
   {
      Deinit();
   }

   bool                Init(const ENUM_TIMEFRAMES tf, const bool onnx_required)
   {
      Deinit();
      m_onnx_required = onnx_required;
      m_status_info.Reset();

      bool feat_ok = m_features.Init(tf);
      string dir_path = "", dir_ver = "1.0.0", dir_sha = "";
      string reg_path = "", reg_ver = "1.0.0", reg_sha = "";
      string rec_path = "", rec_ver = "1.0.0", rec_sha = "";
      ResolveSpecForKey("direction", "Models/ob_maat_direction", "", dir_path, dir_ver, dir_sha);
      ResolveSpecForKey("regime",    "Models/ob_maat_regime",    "", reg_path, reg_ver, reg_sha);
      ResolveSpecForKey("recovery",  "Models/ob_maat_recovery",  "", rec_path, rec_ver, rec_sha);

      bool dir_ok  = m_direction.Init(dir_path, dir_sha, dir_ver, onnx_required,
                                      CONNXModelRunner::ResolveCalibrationTemperature("direction_temperature", _Symbol));
      bool reg_ok  = m_regime.Init(reg_path, reg_sha, reg_ver, false);
      bool rec_ok  = m_recovery.Init(rec_path, rec_sha, rec_ver, false);

      RefreshStatus();
      if(!feat_ok)
      {
         m_status_info.status     = STATUS_ERROR;
         m_status_info.last_error = m_features.GetLastErrorText();
         return false;
      }

      if(m_onnx_required && !dir_ok)
         return false;

      return (dir_ok || reg_ok || rec_ok || !m_onnx_required);
   }

   void                Deinit()
   {
      m_direction.Deinit();
      m_regime.Deinit();
      m_recovery.Deinit();
      m_features.Deinit();
   }

   //--- Hot-reload ONNX models (e.g., after local retraining) without dropping feature handles
   bool                ReloadModels(const string dir_sha256 = "", const string reg_sha256 = "")
   {
      m_last_bar_time = 0;
      string dir_path = "", dir_ver = "1.0.0", dir_sha = "";
      string reg_path = "", reg_ver = "1.0.0", reg_sha = "";
      string rec_path = "", rec_ver = "1.0.0", rec_sha = "";
      ResolveSpecForKey("direction", "Models/ob_maat_direction", dir_sha256, dir_path, dir_ver, dir_sha);
      ResolveSpecForKey("regime",    "Models/ob_maat_regime",    reg_sha256, reg_path, reg_ver, reg_sha);
      ResolveSpecForKey("recovery",  "Models/ob_maat_recovery",  "",         rec_path, rec_ver, rec_sha);

      bool dir_ok = m_direction.Init(dir_path, dir_sha, dir_ver, m_onnx_required,
                                     CONNXModelRunner::ResolveCalibrationTemperature("direction_temperature", _Symbol));
      bool reg_ok = m_regime.Init(reg_path, reg_sha, reg_ver, false);
      bool rec_ok = m_recovery.Init(rec_path, rec_sha, rec_ver, false);

      RefreshStatus();
      if(m_onnx_required && !dir_ok)
         return false;

      return (dir_ok || reg_ok || rec_ok || !m_onnx_required);
   }

   // Evaluate on new bar or explicit event; never runs inference every tick
   void                Update(const datetime bar_time,
                              const PositionSummary &pos,
                              const BasketSummary &basket,
                              const double equity,
                              const double margin_level,
                              const bool force_event = false)
   {
      if(!force_event && bar_time > 0 && bar_time == m_last_bar_time)
         return;

      if(!m_features.IsInitialized())
      {
         m_status_info.status     = STATUS_ERROR;
         m_status_info.last_error = m_features.GetLastErrorText();
         return;
      }

      // Only extract features if at least one ONNX model is active
      if(m_direction.GetStatus() == STATUS_ACTIVE ||
         m_regime.GetStatus() == STATUS_ACTIVE ||
         m_recovery.GetStatus() == STATUS_ACTIVE)
      {
         float mkt_feat[];
         if(m_features.ExtractMarketFeatures(mkt_feat))
         {
            const double cur_drift = m_features.GetLastDriftRatio();
            m_feature_drift_ema = (m_eval_count == 0) ? cur_drift : (0.95 * m_feature_drift_ema + 0.05 * cur_drift);
            if(m_direction.GetStatus() == STATUS_ACTIVE)
            {
               if(m_direction.Evaluate(bar_time, mkt_feat, force_event))
               {
                  const double cur_margin = m_direction.GetEdgeMargin();
                  m_confidence_ema = (m_eval_count == 0) ? cur_margin : (0.95 * m_confidence_ema + 0.05 * cur_margin);
               }
            }
            if(m_regime.GetStatus() == STATUS_ACTIVE)
               m_regime.Evaluate(bar_time, mkt_feat, force_event);
            m_eval_count++;
         }

         if(m_recovery.GetStatus() == STATUS_ACTIVE)
         {
            float rec_feat[];
            if(m_features.ExtractRecoveryFeatures(pos, basket, equity, margin_level, rec_feat))
               m_recovery.Evaluate(bar_time, pos, basket, rec_feat, force_event);
         }
      }

      if(bar_time > 0)
         m_last_bar_time = bar_time;

      RefreshStatus();
   }

   void                RefreshStatus()
   {
      ENUM_SYSTEM_STATUS dir_st = m_direction.GetStatus();
      m_status_info.status            = dir_st;
      m_status_info.model_version     = (dir_st == STATUS_ACTIVE) ? m_direction.GetModelVersion() : "N/A";
      m_status_info.direction_label   = m_direction.GetDirectionLabel();
      m_status_info.prob_buy          = m_direction.GetProbBuy();
      m_status_info.prob_sell         = m_direction.GetProbSell();
      m_status_info.prob_hold         = m_direction.GetProbHold();
      m_status_info.prob_margin       = m_direction.GetEdgeMargin();
      m_status_info.calibration_temp  = m_direction.GetTemperature();
      m_status_info.ai_regime         = m_regime.GetRegime();
      m_status_info.ai_recovery       = m_recovery.GetAction();
      m_status_info.inference_ms      = m_direction.GetLastInferenceMs() + m_regime.GetLastInferenceMs() + m_recovery.GetLastInferenceMs();
      m_status_info.last_inference_at = m_direction.GetLastInferenceAt();
      m_status_info.last_error        = m_direction.GetLastErrorText();
   }

   AIStatusInfo        GetStatusInfo() const { return m_status_info; }
   double              GetFeatureDriftEMA() const { return m_feature_drift_ema; }
   double              GetConfidenceEMA() const   { return m_confidence_ema; }
   bool                IsDriftWarning() const     { return (m_eval_count >= 20 && (m_feature_drift_ema > 0.15 || m_confidence_ema < 0.04)); }
   bool                IsMandatoryMissingOrError() const
   {
      return (m_onnx_required && m_status_info.status != STATUS_ACTIVE);
   }
};

#endif // __OB_MAAT_AI_RECOVERY_MQH__
