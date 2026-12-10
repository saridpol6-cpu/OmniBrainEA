//+------------------------------------------------------------------+
//|                                                  RiskManager.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Top-Level Risk Coordinator, Safe Mode & Gate Facade         |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_RISK_MANAGER_MQH__
#define __OB_MAAT_RISK_MANAGER_MQH__

#include "..\Core\Contracts.mqh"
#include "..\Core\State.mqh"
#include "Margin.mqh"
#include "Exposure.mqh"
#include "Drawdown.mqh"
#include "RiskGate.mqh"

//+------------------------------------------------------------------+
//| CRiskManager: Coordinates Margin, Exposure, DD, SafeMode & Gate  |
//+------------------------------------------------------------------+
class CRiskManager
{
private:
   CMarginManager    m_margin;
   CExposureManager  m_exposure;
   CDrawdownControl  m_drawdown;
   CStateManager     m_state_mgr;
   RiskGateResult    m_last_gate;

   bool                  m_safe_mode;
   ENUM_SAFE_MODE_REASON m_safe_reason;
   bool                  m_manual_safe_mode;
   bool                  m_magic_conflict;
   bool                  m_state_uncertain;
   int                   m_consecutive_errors;
   int                   m_max_consecutive_errors;
   datetime              m_transient_safe_until;
   int                   m_transient_cooldown_sec;

   void PersistLatchedState()
   {
      const bool latch_sm = (m_manual_safe_mode ||
                             m_drawdown.IsEmergency() ||
                             m_consecutive_errors >= m_max_consecutive_errors);
      const int latch_reason = (m_manual_safe_mode ? (int)SAFE_MANUAL :
                               (m_drawdown.IsEmergency() ? (int)SAFE_DD_EMERGENCY :
                               (m_consecutive_errors >= m_max_consecutive_errors ? (int)SAFE_REPEATED_ERRORS : 0)));
      m_state_mgr.SetLatchedSafeAndErrors(latch_sm, latch_reason, m_consecutive_errors);
   }

public:
   CRiskManager()
   {
      m_safe_mode              = false;
      m_safe_reason            = SAFE_NONE;
      m_manual_safe_mode       = false;
      m_magic_conflict         = false;
      m_state_uncertain        = false;
      m_consecutive_errors     = 0;
      m_max_consecutive_errors = 5;
      m_transient_safe_until   = 0;
      m_transient_cooldown_sec = 30;
      m_last_gate.Reset();
   }

   void Init(const SystemInputConfig &cfg)
   {
      m_max_consecutive_errors = MathMax(1, cfg.max_consecutive_errors);
      m_state_mgr.Init(_Symbol, cfg.magic_number);
      m_drawdown.Init(cfg.max_daily_dd_pct, cfg.max_total_dd_pct, cfg.max_basket_dd_pct);
      m_drawdown.RestorePersisted(m_state_mgr.GetDailyStartEquity(),
                                  m_state_mgr.GetDailyPeakEquity(),
                                  m_state_mgr.GetEquityHWM(),
                                  m_state_mgr.GetServerDay(),
                                  m_state_mgr.IsDDEmergencyLatched());
      m_margin.Configure(200.0, 120.0, 0.10);
      m_exposure.Configure(6, 5.0, 3.0, 5.0);
      m_exposure.ConfigureAccount(12, 10.0, 4);
      m_safe_mode              = false;
      m_safe_reason            = SAFE_NONE;
      m_manual_safe_mode       = false;
      m_magic_conflict         = false;
      m_state_uncertain        = false;
      m_consecutive_errors     = m_state_mgr.GetConsecutiveErrors();
      m_transient_safe_until   = 0;
      m_last_gate.Reset();

      if(m_state_mgr.IsSafeModeLatched())
      {
         const int sr = m_state_mgr.GetSafeReasonLatched();
         if(sr == (int)SAFE_MANUAL)
         {
            m_manual_safe_mode = true;
            m_safe_mode        = true;
            m_safe_reason      = SAFE_MANUAL;
         }
         else if(sr == (int)SAFE_DD_EMERGENCY || m_drawdown.IsEmergency())
         {
            m_safe_mode   = true;
            m_safe_reason = SAFE_DD_EMERGENCY;
         }
         else if(m_consecutive_errors >= m_max_consecutive_errors)
         {
            m_safe_mode   = true;
            m_safe_reason = SAFE_REPEATED_ERRORS;
         }
      }
      else if(m_drawdown.IsEmergency())
      {
         m_safe_mode   = true;
         m_safe_reason = SAFE_DD_EMERGENCY;
      }
   }

   void ConfigureExposure(const int max_positions,
                          const double max_gross_vol,
                          const double max_net_vol,
                          const double max_open_risk_pct)
   {
      m_exposure.Configure(max_positions, max_gross_vol, max_net_vol, max_open_risk_pct);
   }

   void ConfigureAccountExposure(const int acct_max_positions,
                                 const double acct_max_open_risk_pct,
                                 const int acct_max_corr_positions)
   {
      m_exposure.ConfigureAccount(acct_max_positions, acct_max_open_risk_pct, acct_max_corr_positions);
   }

   void ConfigureMargin(const double min_margin_level_pct,
                        const double breach_margin_level_pct,
                        const double free_margin_buffer_pct)
   {
      m_margin.Configure(min_margin_level_pct, breach_margin_level_pct, free_margin_buffer_pct);
   }

   //--- Manual / external state flags
   void SetManualSafeMode(const bool active)
   {
      m_manual_safe_mode = active;
      if(!active && m_safe_reason == SAFE_MANUAL)
      {
         m_safe_mode   = false;
         m_safe_reason = SAFE_NONE;
      }
      else if(active)
      {
         m_safe_mode   = true;
         m_safe_reason = SAFE_MANUAL;
      }
      PersistLatchedState();
   }

   void SetMagicConflict(const bool conflict)  { m_magic_conflict = conflict; }
   void SetStateUncertain(const bool uncertain){ m_state_uncertain = uncertain; }
   void ResetDailyStats()
   {
      m_drawdown.ResetDailyStats();
      m_state_mgr.ResetDailyStats();
   }

   void RecordExecutionSuccess()
   {
      if(m_consecutive_errors != 0)
      {
         m_consecutive_errors = 0;
         PersistLatchedState();
      }
   }

   void RecordExecutionError()
   {
      m_consecutive_errors++;
      PersistLatchedState();
   }

   void ClearLatchedErrors()
   {
      m_consecutive_errors   = 0;
      m_state_uncertain      = false;
      m_transient_safe_until = 0;
      m_drawdown.ClearEmergency();
      if(!m_manual_safe_mode && !m_magic_conflict)
      {
         m_safe_mode   = false;
         m_safe_reason = SAFE_NONE;
      }
      const DrawdownState dds = m_drawdown.GetState();
      m_state_mgr.SetDrawdownSnapshot(dds.daily_start_equity, dds.daily_peak_equity,
                                      dds.account_peak_equity, dds.last_server_day_key,
                                      dds.emergency_triggered);
      PersistLatchedState();
   }

   //--- Periodic health evaluation (updates Drawdown and Safe Mode)
   void UpdateHealth(const SystemInputConfig &cfg,
                     const SymbolSpecInfo &spec,
                     const AssetProfileConfig &profile,
                     const AIStatusInfo &ai_status,
                     const BasketSummary &basket,
                     const ENUM_REGIME_TYPE regime,
                     const double spread_points,
                     const int quote_age_sec,
                     const datetime server_time)
   {
      m_drawdown.ConfigureLimits(cfg.max_daily_dd_pct, cfg.max_total_dd_pct, cfg.max_basket_dd_pct);
      m_drawdown.Update(basket, server_time);
      const DrawdownState dds = m_drawdown.GetState();
      m_state_mgr.SetDrawdownSnapshot(dds.daily_start_equity, dds.daily_peak_equity,
                                      dds.account_peak_equity, dds.last_server_day_key,
                                      dds.emergency_triggered);

      const datetime now = (server_time > 0) ? server_time : TimeTradeServer();

      // Evaluate Safe Mode triggers in priority order
      if(m_manual_safe_mode)
      {
         m_safe_mode = true; m_safe_reason = SAFE_MANUAL; return;
      }
      if(m_magic_conflict)
      {
         m_safe_mode = true; m_safe_reason = SAFE_MAGIC_CONFLICT; return;
      }
      if(m_state_uncertain)
      {
         m_safe_mode = true; m_safe_reason = SAFE_STATE_UNCERTAIN; return;
      }
      if(m_drawdown.IsEmergency())
      {
         m_safe_mode = true; m_safe_reason = SAFE_DD_EMERGENCY; PersistLatchedState(); return;
      }
      string margin_reason = "";
      if(m_margin.IsAccountMarginBreached(margin_reason))
      {
         m_safe_mode = true; m_safe_reason = SAFE_MARGIN_BREACH;
         m_transient_safe_until = now + m_transient_cooldown_sec;
         return;
      }
      if(m_consecutive_errors >= m_max_consecutive_errors)
      {
         m_safe_mode = true; m_safe_reason = SAFE_REPEATED_ERRORS; PersistLatchedState(); return;
      }
      if(!spec.is_valid || spec.symbol != _Symbol)
      {
         m_safe_mode = true; m_safe_reason = SAFE_MISSING_SPEC; return;
      }
      if(spec.trade_mode != SYMBOL_TRADE_MODE_FULL)
      {
         m_safe_mode = true; m_safe_reason = SAFE_MARKET_CLOSED; return;
      }
      if(quote_age_sec > cfg.max_quote_age_sec)
      {
         m_safe_mode = true; m_safe_reason = SAFE_STALE_QUOTE;
         m_transient_safe_until = now + m_transient_cooldown_sec;
         return;
      }
      if(cfg.onnx_required && ai_status.status != STATUS_ACTIVE)
      {
         m_safe_mode = true; m_safe_reason = SAFE_ONNX_MANDATORY_FAIL; return;
      }

      const double eff_max_spread = CRiskGate::ResolveEffectiveMaxSpread(cfg, profile);
      if(spread_points > eff_max_spread)
      {
         m_safe_mode = true; m_safe_reason = SAFE_ABNORMAL_SPREAD;
         m_transient_safe_until = now + m_transient_cooldown_sec;
         return;
      }
      if(regime == REGIME_ABNORMAL)
      {
         m_safe_mode = true; m_safe_reason = SAFE_ABNORMAL_VOL;
         m_transient_safe_until = now + m_transient_cooldown_sec;
         return;
      }

      // Hysteresis: keep transient Safe Mode active until cooldown expires
      if(m_safe_mode && m_transient_safe_until > 0 && now < m_transient_safe_until)
         return;

      // All transient & latched checks passed
      m_transient_safe_until = 0;
      m_safe_mode            = false;
      m_safe_reason          = SAFE_NONE;
   }

   //--- Gate entry points
   bool ValidateNewEntry(const SignalStruct &sig,
                         const SystemInputConfig &cfg,
                         const SymbolSpecInfo &spec,
                         const AssetProfileConfig &profile,
                         const AIStatusInfo &ai_status,
                         const PositionSummary &pos,
                         const double spread_points,
                         const int quote_age_sec,
                         RiskGateResult &out)
   {
      const bool ok = CRiskGate::Evaluate(EXP_OP_NEW_ENTRY,
                                          sig.direction,
                                          sig.entry_price,
                                          sig.stop_loss,
                                          0.0,
                                          cfg, spec, profile, ai_status, pos,
                                          m_drawdown, m_exposure, m_margin,
                                          m_safe_mode, m_safe_reason, m_magic_conflict,
                                          sig.regime, spread_points, quote_age_sec, out);
      m_last_gate = out;
      return ok;
   }

   bool ValidateGridAdd(const ENUM_SIGNAL_DIRECTION direction,
                        const double entry_price,
                        const double stop_loss,
                        const double volume,
                        const SystemInputConfig &cfg,
                        const SymbolSpecInfo &spec,
                        const AssetProfileConfig &profile,
                        const AIStatusInfo &ai_status,
                        const PositionSummary &pos,
                        const ENUM_REGIME_TYPE regime,
                        const double spread_points,
                        const int quote_age_sec,
                        RiskGateResult &out)
   {
      const bool ok = CRiskGate::Evaluate(EXP_OP_GRID_ADD,
                                          direction,
                                          entry_price,
                                          stop_loss,
                                          volume,
                                          cfg, spec, profile, ai_status, pos,
                                          m_drawdown, m_exposure, m_margin,
                                          m_safe_mode, m_safe_reason, m_magic_conflict,
                                          regime, spread_points, quote_age_sec, out);
      m_last_gate = out;
      return ok;
   }

   bool ValidateHedgeAdd(const ENUM_SIGNAL_DIRECTION direction,
                         const double entry_price,
                         const double stop_loss,
                         const double volume,
                         const SystemInputConfig &cfg,
                         const SymbolSpecInfo &spec,
                         const AssetProfileConfig &profile,
                         const AIStatusInfo &ai_status,
                         const PositionSummary &pos,
                         const ENUM_REGIME_TYPE regime,
                         const double spread_points,
                         const int quote_age_sec,
                         RiskGateResult &out)
   {
      const bool ok = CRiskGate::Evaluate(EXP_OP_HEDGE_ADD,
                                          direction,
                                          entry_price,
                                          stop_loss,
                                          volume,
                                          cfg, spec, profile, ai_status, pos,
                                          m_drawdown, m_exposure, m_margin,
                                          m_safe_mode, m_safe_reason, m_magic_conflict,
                                          regime, spread_points, quote_age_sec, out);
      m_last_gate = out;
      return ok;
   }

   bool ValidateRiskReduction(const ENUM_SIGNAL_DIRECTION direction,
                              const double price,
                              const double volume,
                              const SystemInputConfig &cfg,
                              const SymbolSpecInfo &spec,
                              const AssetProfileConfig &profile,
                              const AIStatusInfo &ai_status,
                              const PositionSummary &pos,
                              const ENUM_REGIME_TYPE regime,
                              const double spread_points,
                              const int quote_age_sec,
                              RiskGateResult &out)
   {
      const bool ok = CRiskGate::Evaluate(EXP_OP_RISK_REDUCE,
                                          direction,
                                          price,
                                          0.0,
                                          volume,
                                          cfg, spec, profile, ai_status, pos,
                                          m_drawdown, m_exposure, m_margin,
                                          m_safe_mode, m_safe_reason, m_magic_conflict,
                                          regime, spread_points, quote_age_sec, out);
      m_last_gate = out;
      return ok;
   }

   bool VerifyPostFillMargin(MarginCheckResult &out)
   {
      const bool ok = m_margin.VerifyPostFill(out);
      if(!ok && out.margin_breach)
      {
         m_safe_mode   = true;
         m_safe_reason = SAFE_MARGIN_BREACH;
      }
      return ok;
   }

   //--- Accessors
   bool                  IsSafeMode() const          { return m_safe_mode; }
   ENUM_SAFE_MODE_REASON GetSafeModeReason() const   { return m_safe_reason; }
   ENUM_DD_BAND          GetDDBand() const           { return m_drawdown.GetBand(); }
   double                GetDailyDDPct() const       { return m_drawdown.GetDailyDDPct(); }
   double                GetTotalDDPct() const       { return m_drawdown.GetTotalDDPct(); }
   double                GetBasketDDPct() const      { return m_drawdown.GetBasketDDPct(); }
   RiskGateResult        GetLastGateResult() const   { return m_last_gate; }
   int                   GetConsecutiveErrors() const{ return m_consecutive_errors; }
   bool                  HasMagicConflict() const    { return m_magic_conflict; }
};

#endif // __OB_MAAT_RISK_MANAGER_MQH__
