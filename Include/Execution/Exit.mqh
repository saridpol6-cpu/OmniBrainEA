//+------------------------------------------------------------------+
//|                                                         Exit.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Unified ExitManager: Hard SL, DD Limits, Basket/BE/Trailing    |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_EXIT_MQH__
#define __OB_MAAT_EXIT_MQH__

#include "..\Core\Contracts.mqh"
#include "..\Core\AssetProfile.mqh"
#include "..\Risk\RiskManager.mqh"
#include "Position.mqh"
#include "Execution.mqh"

//+------------------------------------------------------------------+
//| ExitManager Configuration                                        |
//+------------------------------------------------------------------+
struct ExitConfig
{
   bool   enforce_hard_sl;
   double emergency_sl_atr_mult;
   bool   use_breakeven;
   double be_trigger_points;
   double be_offset_points;
   bool   use_trailing;
   bool   use_adaptive_trailing;
   double trail_start_points;
   double trail_dist_points;
   double trail_step_points;
   double basket_tp_money;
   double recovery_exit_money;
   bool   close_on_abnormal_regime;
   double critical_trim_fraction;
   int    trim_cooldown_sec;

   void Reset()
   {
      enforce_hard_sl          = true;
      emergency_sl_atr_mult    = 2.5;
      use_breakeven            = true;
      be_trigger_points        = 150.0;
      be_offset_points         = 10.0;
      use_trailing             = true;
      use_adaptive_trailing    = true;
      trail_start_points       = 250.0;
      trail_dist_points        = 150.0;
      trail_step_points        = 25.0;
      basket_tp_money          = 0.0;
      recovery_exit_money      = 5.0;
      close_on_abnormal_regime = false;
      critical_trim_fraction   = 0.50;
      trim_cooldown_sec        = 60;
   }
};

//+------------------------------------------------------------------+
//| CExitManager: Single Coordinated Exit Authority                  |
//+------------------------------------------------------------------+
class CExitManager
{
private:
   ExitConfig m_cfg;
   datetime   m_last_trim_time;

   static double NormalizeToTick(const double price, const SymbolSpecInfo &spec)
   {
      if(price <= 0.0)
         return 0.0;
      if(spec.tick_size > 0.0)
         return NormalizeDouble(MathRound(price / spec.tick_size) * spec.tick_size, spec.digits);
      return NormalizeDouble(price, spec.digits);
   }

   static double ComputeEffectiveATRPoints(const double atr_points, const AssetProfileConfig &profile)
   {
      double eff = (atr_points > 0.0) ? atr_points : (profile.validated ? MathMax(profile.min_atr_points, 100.0) : 100.0);
      if(profile.validated && profile.min_atr_points > 0.0 && profile.max_atr_points > profile.min_atr_points)
      {
         if(eff < profile.min_atr_points) eff = profile.min_atr_points;
         if(eff > profile.max_atr_points) eff = profile.max_atr_points;
      }
      return MathMax(eff, 1.0);
   }

   static double ComputeReferenceRiskPoints(const TrackedPosition &p,
                                            const SymbolSpecInfo &spec,
                                            const AssetProfileConfig &profile,
                                            const double eff_atr_pts)
   {
      double risk_pts = 0.0;
      if(p.sl > 0.0 && spec.point > 0.0)
      {
         if(p.type == POSITION_TYPE_BUY && p.sl < p.open_price)
            risk_pts = (p.open_price - p.sl) / spec.point;
         else if(p.type == POSITION_TYPE_SELL && p.sl > p.open_price)
            risk_pts = (p.sl - p.open_price) / spec.point;
      }

      if(risk_pts <= 0.0)
      {
         const double sl_mult = (profile.validated && profile.default_sl_atr_mult > 0.5) ? profile.default_sl_atr_mult : 1.5;
         risk_pts = eff_atr_pts * sl_mult;
      }
      return MathMax(risk_pts, 1.0);
   }

   static bool IsBeyondStopsAndFreeze(const ENUM_POSITION_TYPE ptype,
                                      const double candidate_sl,
                                      const double current_price,
                                      const SymbolSpecInfo &spec)
   {
      if(candidate_sl <= 0.0 || current_price <= 0.0 || spec.point <= 0.0)
         return false;

      const double tick_pad = (spec.tick_size > 0.0) ? spec.tick_size : spec.point;
      const double min_dist = MathMax(spec.stops_level, spec.freeze_level) * spec.point;
      if(ptype == POSITION_TYPE_BUY)
         return (candidate_sl < current_price - min_dist - tick_pad);
      return (candidate_sl > current_price + min_dist + tick_pad);
   }

public:
   CExitManager()
   {
      m_cfg.Reset();
      m_last_trim_time = 0;
   }

   void Configure(const ExitConfig &cfg)
   {
      m_cfg = cfg;
   }

   ExitConfig GetConfig() const { return m_cfg; }

   //--- Main exit coordination loop (called on tick after Position/Basket sync)
   //--- Returns true if any position was closed or modified (caller should re-sync)
   bool ManageExits(const CPositionTracker &tracker,
                    const PositionSummary &pos,
                    const BasketSummary &basket,
                    const SymbolSpecInfo &spec,
                    const AssetProfileConfig &profile,
                    const AIStatusInfo &ai_status,
                    const SystemInputConfig &sys_cfg,
                    CRiskManager &risk_mgr,
                    CExecutionEngine &exec,
                    const ENUM_REGIME_TYPE regime,
                    const double spread_points,
                    const int quote_age_sec,
                    const double atr_points,
                    OrderResultInfo &last_order)
   {
      if(pos.total_count <= 0 || !spec.is_valid)
         return false;

      if(sys_cfg.trading_mode == MODE_SCAN_ONLY)
         return false;

      // 1. Account/Basket DD Emergency -> Close all _Symbol + Magic positions
      if(risk_mgr.GetDDBand() == DD_EMERGENCY ||
         (basket.is_active && basket.basket_dd_pct >= sys_cfg.max_basket_dd_pct))
      {
         exec.CloseAllPositions(spec, "OB_DD_EMERGENCY", risk_mgr, last_order);
         return true;
      }

      // 2. Abnormal-market protection (if configured)
      if(m_cfg.close_on_abnormal_regime && regime == REGIME_ABNORMAL)
      {
         exec.CloseAllPositions(spec, "OB_ABNORMAL_EXIT", risk_mgr, last_order);
         return true;
      }

      // 3. Recovery exit (when hedged or gridded basket reaches target recovery PnL)
      if(basket.is_active && (basket.hedge_active || basket.grid_levels > 0) &&
         m_cfg.recovery_exit_money > 0.0 && basket.basket_pnl >= m_cfg.recovery_exit_money)
      {
         exec.CloseAllPositions(spec, "OB_RECOVERY_EXIT", risk_mgr, last_order);
         return true;
      }

      // 4. Basket Take Profit
      if(basket.is_active && m_cfg.basket_tp_money > 0.0 && basket.basket_pnl >= m_cfg.basket_tp_money)
      {
         exec.CloseAllPositions(spec, "OB_BASKET_TP", risk_mgr, last_order);
         return true;
      }

      // 5. Risk Reduction in DD_CRITICAL or Safe Mode Margin Breach (throttled)
      const datetime now = TimeTradeServer();
      if((risk_mgr.GetDDBand() == DD_CRITICAL || risk_mgr.GetSafeModeReason() == SAFE_MARGIN_BREACH) &&
         (now - m_last_trim_time >= m_cfg.trim_cooldown_sec))
      {
         TrackedPosition target;
         if(pos.oldest_ticket != 0 && tracker.GetByTicket(pos.oldest_ticket, target))
         {
            const ENUM_SIGNAL_DIRECTION reduce_dir = (target.type == POSITION_TYPE_BUY) ? DIR_SELL : DIR_BUY;
            const double trim_vol = target.volume * m_cfg.critical_trim_fraction;
            RiskGateResult rg;
            if(risk_mgr.ValidateRiskReduction(reduce_dir, target.current_price, trim_vol,
                                              sys_cfg, spec, profile, ai_status, pos,
                                              regime, spread_points, quote_age_sec, rg))
            {
               if(exec.PartialClosePosition(target.ticket, rg.allowed_volume, spec,
                                            "OB_RISK_REDUCE", risk_mgr, last_order))
               {
                  m_last_trim_time = now;
                  return true;
               }
            }
         }
      }

      // 6. Per-position Hard SL enforcement, Breakeven, and Auto-Adaptive Trailing Stop
      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick))
         return false;

      const AdaptiveTrailingConfig tr_cfg = CAssetProfile::ResolveTrailingConfig(profile, spec, _Symbol);
      const bool   adaptive_active      = (m_cfg.use_adaptive_trailing && profile.validated && tr_cfg.validated);
      const double eff_atr_pts          = ComputeEffectiveATRPoints(atr_points, profile);
      const double min_broker_dist_pts  = (double)(MathMax(spec.stops_level, spec.freeze_level) + 2);
      const double tick_pts             = (spec.tick_size > 0.0 && spec.point > 0.0)
                                          ? MathMax(1.0, spec.tick_size / spec.point)
                                          : 1.0;

      bool any_modified = false;
      const int count = tracker.GetCount();
      for(int i = 0; i < count; i++)
      {
         TrackedPosition p;
         if(!tracker.GetAt(i, p))
            continue;

         const double ref_price = (p.type == POSITION_TYPE_BUY) ? tick.bid : tick.ask;
         if(ref_price <= 0.0 || spec.point <= 0.0)
            continue;

         double desired_sl = p.sl;

         // 6a. Hard SL enforcement if missing
         if(m_cfg.enforce_hard_sl && p.sl <= 0.0)
         {
            const double sl_dist = MathMax(eff_atr_pts * m_cfg.emergency_sl_atr_mult,
                                           (double)(spec.stops_level + 10)) * spec.point;
            desired_sl = NormalizeToTick((p.type == POSITION_TYPE_BUY) ? (p.open_price - sl_dist) : (p.open_price + sl_dist), spec);
         }

         const double profit_points = (p.type == POSITION_TYPE_BUY)
                                      ? (ref_price - p.open_price) / spec.point
                                      : (p.open_price - ref_price) / spec.point;
         const double ref_risk_pts  = ComputeReferenceRiskPoints(p, spec, profile, eff_atr_pts);

         // 6b. Breakeven (adaptive R/ATR when enabled & profile validated, else fixed ExitConfig)
         const double eff_be_trigger_pts = adaptive_active
                                           ? MathMax(tr_cfg.be_trigger_r * ref_risk_pts, tr_cfg.min_trail_dist_points * 0.5)
                                           : m_cfg.be_trigger_points;
         const double eff_be_offset_pts  = adaptive_active
                                           ? MathMax(tr_cfg.be_offset_atr_mult * eff_atr_pts, tick_pts)
                                           : m_cfg.be_offset_points;

         if(m_cfg.use_breakeven && profit_points >= eff_be_trigger_pts)
         {
            const double be_sl = NormalizeToTick((p.type == POSITION_TYPE_BUY)
                                                 ? (p.open_price + eff_be_offset_pts * spec.point)
                                                 : (p.open_price - eff_be_offset_pts * spec.point), spec);

            if(p.type == POSITION_TYPE_BUY && (desired_sl <= 0.0 || be_sl > desired_sl))
               desired_sl = be_sl;
            else if(p.type == POSITION_TYPE_SELL && (desired_sl <= 0.0 || be_sl < desired_sl))
               desired_sl = be_sl;
         }

         // 6c. Auto-Adaptive Trailing Start / Trailing Stop (R-multiple + ATR + AssetProfile)
         const double eff_trail_start_pts = adaptive_active
                                              ? MathMax(tr_cfg.trail_start_r * ref_risk_pts, tr_cfg.trail_start_atr_mult * eff_atr_pts)
                                              : m_cfg.trail_start_points;
         const double eff_trail_dist_pts  = adaptive_active
                                              ? MathMax(tr_cfg.trail_dist_atr_mult * eff_atr_pts, MathMax(tr_cfg.min_trail_dist_points, min_broker_dist_pts))
                                              : MathMax(m_cfg.trail_dist_points, min_broker_dist_pts);
         const double eff_trail_step_pts  = adaptive_active
                                              ? MathMax(tr_cfg.trail_step_atr_mult * eff_atr_pts, MathMax(tr_cfg.min_trail_step_points, tick_pts))
                                              : MathMax(m_cfg.trail_step_points, tick_pts);

         if(m_cfg.use_trailing && profit_points >= eff_trail_start_pts)
         {
            const double tr_sl = NormalizeToTick((p.type == POSITION_TYPE_BUY)
                                                 ? (ref_price - eff_trail_dist_pts * spec.point)
                                                 : (ref_price + eff_trail_dist_pts * spec.point), spec);

            if(p.type == POSITION_TYPE_BUY)
            {
               if(tr_sl > p.open_price &&
                  (desired_sl <= 0.0 || (tr_sl - desired_sl) >= eff_trail_step_pts * spec.point))
                  desired_sl = tr_sl;
            }
            else
            {
               if(tr_sl < p.open_price &&
                  (desired_sl <= 0.0 || (desired_sl - tr_sl) >= eff_trail_step_pts * spec.point))
                  desired_sl = tr_sl;
            }
         }

         // Apply SL update if strictly improved & valid against stops/freeze levels & tick_size
         desired_sl = NormalizeToTick(desired_sl, spec);
         const double min_sl_delta = MathMax(spec.point, spec.tick_size) * 0.5;
         if(desired_sl > 0.0 && MathAbs(desired_sl - p.sl) >= min_sl_delta)
         {
            const bool improved = (p.sl <= 0.0) ||
                                  (p.type == POSITION_TYPE_BUY  && desired_sl > p.sl + min_sl_delta) ||
                                  (p.type == POSITION_TYPE_SELL && desired_sl < p.sl - min_sl_delta);
            if(improved && IsBeyondStopsAndFreeze(p.type, desired_sl, ref_price, spec))
            {
               OrderResultInfo mod_res;
               if(exec.ModifyPositionSLTP(p.ticket, desired_sl, p.tp, spec, risk_mgr, mod_res))
                  any_modified = true;
               last_order = mod_res;
            }
         }
      }
      return any_modified;
   }
};

#endif // __OB_MAAT_EXIT_MQH__
