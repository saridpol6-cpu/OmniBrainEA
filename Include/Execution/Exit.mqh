//+------------------------------------------------------------------+
//|                                                         Exit.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Unified ExitManager: Hard SL, DD Limits, Basket/BE/Trailing    |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_EXIT_MQH__
#define __OB_MAAT_EXIT_MQH__

#include "..\Core\Contracts.mqh"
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

   static bool IsBeyondStopsAndFreeze(const ENUM_POSITION_TYPE ptype,
                                      const double candidate_sl,
                                      const double current_price,
                                      const SymbolSpecInfo &spec)
   {
      if(candidate_sl <= 0.0 || current_price <= 0.0 || spec.point <= 0.0)
         return false;

      const double min_dist = MathMax(spec.stops_level, spec.freeze_level) * spec.point;
      if(ptype == POSITION_TYPE_BUY)
         return (candidate_sl < current_price - min_dist - spec.point);
      return (candidate_sl > current_price + min_dist + spec.point);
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
   void ManageExits(const CPositionTracker &tracker,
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
         return;

      if(sys_cfg.trading_mode == MODE_SCAN_ONLY)
         return;

      // 1. Account/Basket DD Emergency -> Close all _Symbol + Magic positions
      if(risk_mgr.GetDDBand() == DD_EMERGENCY ||
         (basket.is_active && basket.basket_dd_pct >= sys_cfg.max_basket_dd_pct))
      {
         exec.CloseAllPositions(spec, "OB_DD_EMERGENCY", risk_mgr, last_order);
         return;
      }

      // 2. Abnormal-market protection (if configured)
      if(m_cfg.close_on_abnormal_regime && regime == REGIME_ABNORMAL)
      {
         exec.CloseAllPositions(spec, "OB_ABNORMAL_EXIT", risk_mgr, last_order);
         return;
      }

      // 3. Recovery exit (when hedged or gridded basket reaches target recovery PnL)
      if(basket.is_active && (basket.hedge_active || basket.grid_levels > 0) &&
         m_cfg.recovery_exit_money > 0.0 && basket.basket_pnl >= m_cfg.recovery_exit_money)
      {
         exec.CloseAllPositions(spec, "OB_RECOVERY_EXIT", risk_mgr, last_order);
         return;
      }

      // 4. Basket Take Profit
      if(basket.is_active && m_cfg.basket_tp_money > 0.0 && basket.basket_pnl >= m_cfg.basket_tp_money)
      {
         exec.CloseAllPositions(spec, "OB_BASKET_TP", risk_mgr, last_order);
         return;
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
                  return;
               }
            }
         }
      }

      // 6. Per-position Hard SL enforcement, Breakeven, and Trailing Stop
      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick))
         return;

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
            const double eff_atr = (atr_points > 10.0) ? atr_points : 100.0;
            const double sl_dist = MathMax(eff_atr * m_cfg.emergency_sl_atr_mult,
                                           (double)(spec.stops_level + 10)) * spec.point;
            desired_sl = (p.type == POSITION_TYPE_BUY) ? (p.open_price - sl_dist) : (p.open_price + sl_dist);
         }

         const double profit_points = (p.type == POSITION_TYPE_BUY)
                                      ? (ref_price - p.open_price) / spec.point
                                      : (p.open_price - ref_price) / spec.point;

         // 6b. Breakeven
         if(m_cfg.use_breakeven && profit_points >= m_cfg.be_trigger_points)
         {
            const double be_sl = (p.type == POSITION_TYPE_BUY)
                                 ? (p.open_price + m_cfg.be_offset_points * spec.point)
                                 : (p.open_price - m_cfg.be_offset_points * spec.point);

            if(p.type == POSITION_TYPE_BUY && (desired_sl <= 0.0 || be_sl > desired_sl))
               desired_sl = be_sl;
            else if(p.type == POSITION_TYPE_SELL && (desired_sl <= 0.0 || be_sl < desired_sl))
               desired_sl = be_sl;
         }

         // 6c. Trailing Stop
         if(m_cfg.use_trailing && profit_points >= m_cfg.trail_start_points)
         {
            const double tr_sl = (p.type == POSITION_TYPE_BUY)
                                 ? (ref_price - m_cfg.trail_dist_points * spec.point)
                                 : (ref_price + m_cfg.trail_dist_points * spec.point);

            if(p.type == POSITION_TYPE_BUY)
            {
               if(desired_sl <= 0.0 || (tr_sl - desired_sl) >= m_cfg.trail_step_points * spec.point)
                  desired_sl = tr_sl;
            }
            else
            {
               if(desired_sl <= 0.0 || (desired_sl - tr_sl) >= m_cfg.trail_step_points * spec.point)
                  desired_sl = tr_sl;
            }
         }

         // Apply SL update if strictly improved & valid against stops/freeze levels
         if(desired_sl > 0.0 && MathAbs(desired_sl - p.sl) >= spec.point)
         {
            const bool improved = (p.sl <= 0.0) ||
                                  (p.type == POSITION_TYPE_BUY  && desired_sl > p.sl) ||
                                  (p.type == POSITION_TYPE_SELL && desired_sl < p.sl);
            if(improved && IsBeyondStopsAndFreeze(p.type, desired_sl, ref_price, spec))
            {
               OrderResultInfo mod_res;
               exec.ModifyPositionSLTP(p.ticket, desired_sl, p.tp, spec, risk_mgr, mod_res);
               last_order = mod_res;
            }
         }
      }
   }
};

#endif // __OB_MAAT_EXIT_MQH__
