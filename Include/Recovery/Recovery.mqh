//+------------------------------------------------------------------+
//|                                                     Recovery.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Coordinator for Optional Grid & Hedge Recovery           |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_RECOVERY_MQH__
#define __OB_MAAT_RECOVERY_MQH__

#include "Grid.mqh"
#include "Hedge.mqh"

//+------------------------------------------------------------------+
//| Unified Recovery Action                                          |
//+------------------------------------------------------------------+
enum ENUM_RECOVERY_ACTION
{
   REC_ACTION_NONE = 0,
   REC_ACTION_GRID_ADD,
   REC_ACTION_HEDGE_OPEN,
   REC_ACTION_HEDGE_REDUCE,
   REC_ACTION_HEDGE_CLOSE
};

//+------------------------------------------------------------------+
//| Unified Recovery Decision                                        |
//+------------------------------------------------------------------+
struct RecoveryDecision
{
   ENUM_RECOVERY_ACTION  action;
   ENUM_SIGNAL_DIRECTION direction;
   double                volume;
   bool                  requires_risk_gate;
   bool                  risk_gate_passed;
   string                block_code;
   string                reason;
   GridEvalResult        grid_eval;
   HedgeEvalResult       hedge_eval;
   datetime              evaluated_at;

   void Reset()
   {
      action             = REC_ACTION_NONE;
      direction          = DIR_NONE;
      volume             = 0.0;
      requires_risk_gate = false;
      risk_gate_passed   = false;
      block_code         = "NONE";
      reason             = "";
      grid_eval.Reset();
      hedge_eval.Reset();
      evaluated_at       = 0;
   }
};

//+------------------------------------------------------------------+
//| CRecoveryManager: Coordinates Optional Grid & Hedge Modules      |
//+------------------------------------------------------------------+
class CRecoveryManager
{
private:
   long             m_magic_number;
   CGridManager     m_grid;
   CHedgeManager    m_hedge;
   RecoveryDecision m_last_decision;

public:
   CRecoveryManager()
   {
      m_magic_number = OB_DEFAULT_MAGIC_NUMBER;
      m_last_decision.Reset();
   }

   void Init(const SystemInputConfig &sys_cfg, const AssetProfileConfig &profile)
   {
      m_magic_number = sys_cfg.magic_number;

      GridConfig g_cfg;
      g_cfg.Reset();
      g_cfg.enabled              = sys_cfg.use_grid;
      g_cfg.multiplier           = OB_GRID_MULTIPLIER_STRICT; // 1.0 strictly
      g_cfg.max_levels           = sys_cfg.max_grid_levels;
      g_cfg.max_basket_dd_pct    = sys_cfg.max_basket_dd_pct;
      g_cfg.max_spread_points    = sys_cfg.max_spread_points;
      if(profile.validated)
      {
         g_cfg.spacing_atr_mult     = profile.grid_spacing_atr_mult;
         g_cfg.max_spread_atr_ratio = profile.max_spread_atr_ratio;
      }
      m_grid.Init(m_magic_number, g_cfg);

      HedgeConfig h_cfg;
      h_cfg.Reset();
      h_cfg.enabled         = sys_cfg.use_hedge;
      h_cfg.max_hedge_ratio = sys_cfg.max_hedge_ratio;
      m_hedge.Init(m_magic_number, h_cfg);

      m_last_decision.Reset();
   }

   void InitCustom(const long magic_number, const GridConfig &g_cfg, const HedgeConfig &h_cfg)
   {
      m_magic_number = magic_number;
      m_grid.Init(magic_number, g_cfg);
      m_hedge.Init(magic_number, h_cfg);
      m_last_decision.Reset();
   }

   void SetGridEnabled(const bool enabled)  { m_grid.SetEnabled(enabled); }
   void SetHedgeEnabled(const bool enabled) { m_hedge.SetEnabled(enabled); }

   bool IsGridEnabled()  const { return m_grid.IsEnabled(); }
   bool IsHedgeEnabled() const { return m_hedge.IsEnabled(); }

   GridEvalResult   GetLastGridEval()  const { return m_grid.GetLastEval(); }
   HedgeEvalResult  GetLastHedgeEval() const { return m_hedge.GetLastEval(); }
   RecoveryDecision GetLastDecision()  const { return m_last_decision; }

   //+------------------------------------------------------------------+
   //| Evaluate Recovery State (Priority: Hedge Exit -> Grid -> Hedge)  |
   //| Any exposure-increasing action requires RiskGate approval.       |
   //+------------------------------------------------------------------+
   RecoveryDecision Evaluate(const SymbolSpecInfo &spec,
                             const AssetProfileConfig &profile,
                             const BasketSummary &basket,
                             const ENUM_TRADING_MODE trading_mode,
                             const bool new_entries_allowed,
                             const bool safe_mode,
                             const ENUM_DD_BAND dd_band,
                             const ENUM_REGIME_TYPE regime,
                             const bool strong_opposing_trend,
                             const double bid,
                             const double ask,
                             const double atr_points,
                             const double gap_points,
                             const int quote_age_sec,
                             const int max_quote_age_sec,
                             const double free_margin,
                             const double margin_level)
   {
      RecoveryDecision dec;
      dec.Reset();
      dec.evaluated_at = TimeCurrent();

      // 1. Evaluate Hedge first (handles exit/reduction even if hedge toggle is OFF)
      dec.hedge_eval = m_hedge.Evaluate(spec, basket, trading_mode, safe_mode,
                                        dd_band, regime, bid, ask, atr_points,
                                        quote_age_sec, max_quote_age_sec,
                                        free_margin, margin_level);

      // 2. Evaluate Grid
      dec.grid_eval = m_grid.Evaluate(spec, profile, basket, trading_mode,
                                      new_entries_allowed, safe_mode, dd_band,
                                      regime, strong_opposing_trend, bid, ask,
                                      atr_points, gap_points, quote_age_sec,
                                      max_quote_age_sec, free_margin, margin_level);

      // Priority 1: Hedge Close / Reduce (risk reduction)
      if(dec.hedge_eval.action == HEDGE_ACTION_CLOSE)
      {
         dec.action             = REC_ACTION_HEDGE_CLOSE;
         dec.direction          = dec.hedge_eval.hedge_direction;
         dec.volume             = dec.hedge_eval.target_volume;
         dec.requires_risk_gate = false;
         dec.risk_gate_passed   = true;
         dec.block_code         = "NONE";
         dec.reason             = dec.hedge_eval.reason;
         m_last_decision        = dec;
         return dec;
      }

      if(dec.hedge_eval.action == HEDGE_ACTION_REDUCE)
      {
         dec.action             = REC_ACTION_HEDGE_REDUCE;
         dec.direction          = dec.hedge_eval.hedge_direction;
         dec.volume             = dec.hedge_eval.target_volume;
         dec.requires_risk_gate = false;
         dec.risk_gate_passed   = true;
         dec.block_code         = "NONE";
         dec.reason             = dec.hedge_eval.reason;
         m_last_decision        = dec;
         return dec;
      }

      // Priority 2: Grid Addition (1.0x ATR-spaced, requires RiskGate)
      if(dec.grid_eval.should_add && dec.grid_eval.target_volume > 0.0)
      {
         dec.action             = REC_ACTION_GRID_ADD;
         dec.direction          = dec.grid_eval.direction;
         dec.volume             = dec.grid_eval.target_volume;
         dec.requires_risk_gate = true;
         dec.risk_gate_passed   = false;
         dec.block_code         = "NONE";
         dec.reason             = dec.grid_eval.reason;
         m_last_decision        = dec;
         return dec;
      }

      // Priority 3: Hedge Open (only if cost-aware net risk reduction > 0, requires RiskGate)
      if(dec.hedge_eval.action == HEDGE_ACTION_OPEN && dec.hedge_eval.target_volume > 0.0)
      {
         dec.action             = REC_ACTION_HEDGE_OPEN;
         dec.direction          = dec.hedge_eval.hedge_direction;
         dec.volume             = dec.hedge_eval.target_volume;
         dec.requires_risk_gate = true;
         dec.risk_gate_passed   = false;
         dec.block_code         = "NONE";
         dec.reason             = dec.hedge_eval.reason;
         m_last_decision        = dec;
         return dec;
      }

      dec.action     = REC_ACTION_NONE;
      dec.block_code = (dec.grid_eval.should_add ? "NONE" : dec.grid_eval.block_code);
      dec.reason     = "No recovery action required";
      m_last_decision = dec;
      return dec;
   }

   //+------------------------------------------------------------------+
   //| Enforce RiskGate approval on exposure-increasing recovery action |
   //+------------------------------------------------------------------+
   void ApplyRiskGate(RecoveryDecision &dec, const RiskGateResult &rg)
   {
      if(!dec.requires_risk_gate)
         return;

      if(dec.action == REC_ACTION_GRID_ADD)
      {
         m_grid.ApplyRiskGate(dec.grid_eval, rg);
         if(!dec.grid_eval.should_add || !dec.grid_eval.risk_gate_passed)
         {
            dec.action           = REC_ACTION_NONE;
            dec.volume           = 0.0;
            dec.risk_gate_passed = false;
            dec.block_code       = dec.grid_eval.block_code;
            dec.reason           = dec.grid_eval.reason;
         }
         else
         {
            dec.volume           = dec.grid_eval.target_volume;
            dec.risk_gate_passed = true;
            dec.reason           = dec.grid_eval.reason;
         }
         m_last_decision = dec;
         return;
      }

      if(dec.action == REC_ACTION_HEDGE_OPEN)
      {
         m_hedge.ApplyRiskGate(dec.hedge_eval, rg);
         if(dec.hedge_eval.action != HEDGE_ACTION_OPEN || !dec.hedge_eval.risk_gate_passed)
         {
            dec.action           = REC_ACTION_NONE;
            dec.volume           = 0.0;
            dec.risk_gate_passed = false;
            dec.block_code       = dec.hedge_eval.block_code;
            dec.reason           = dec.hedge_eval.reason;
         }
         else
         {
            dec.volume           = dec.hedge_eval.target_volume;
            dec.risk_gate_passed = true;
            dec.reason           = dec.hedge_eval.reason;
         }
         m_last_decision = dec;
         return;
      }
   }

   //+------------------------------------------------------------------+
   //| Populate DashboardSnapshot Section 7 (Recovery)                  |
   //+------------------------------------------------------------------+
   void FillDashboardSnapshot(DashboardSnapshot &snap) const
   {
      GridEvalResult  g = m_grid.GetLastEval();
      HedgeEvalResult h = m_hedge.GetLastEval();
      GridConfig      gc = m_grid.GetConfig();

      snap.grid_enabled    = gc.enabled;
      snap.grid_status     = (gc.enabled ? g.status : STATUS_INACTIVE);
      snap.grid_levels     = g.current_levels;
      snap.grid_max_levels = gc.max_levels;

      snap.hedge_enabled   = m_hedge.IsEnabled();
      snap.hedge_status    = (m_hedge.IsEnabled() ? h.status : (h.status == STATUS_NOT_AVAILABLE ? STATUS_NOT_AVAILABLE : STATUS_INACTIVE));
      snap.hedge_volume    = h.current_hedge_volume;
      snap.hedge_ratio     = h.current_hedge_ratio;
   }
};

#endif // __OB_MAAT_RECOVERY_MQH__
