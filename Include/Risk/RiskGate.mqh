//+------------------------------------------------------------------+
//|                                                     RiskGate.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Deterministic Pre-Trade RiskGate (Independent of AI/UI)     |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_RISK_GATE_MQH__
#define __OB_MAAT_RISK_GATE_MQH__

#include "..\Core\Contracts.mqh"
#include "Margin.mqh"
#include "Exposure.mqh"
#include "Drawdown.mqh"

//+------------------------------------------------------------------+
//| Exposure Operation Type                                          |
//+------------------------------------------------------------------+
enum ENUM_EXPOSURE_OP
{
   EXP_OP_NEW_ENTRY = 0,
   EXP_OP_GRID_ADD,
   EXP_OP_HEDGE_ADD,
   EXP_OP_RISK_REDUCE
};

//+------------------------------------------------------------------+
//| CRiskGate: Hard Deterministic Gate Before Every Order Submission |
//+------------------------------------------------------------------+
class CRiskGate
{
private:
   static double NormalizeVolumeFloor(const double raw_vol, const SymbolSpecInfo &spec)
   {
      if(spec.volume_step <= 0.0 || spec.volume_min <= 0.0 || spec.volume_max <= 0.0)
         return 0.0;
      if(raw_vol < spec.volume_min)
         return 0.0;

      const double steps = MathFloor((raw_vol + 1e-12) / spec.volume_step);
      double vol = steps * spec.volume_step;
      if(vol > spec.volume_max)
         vol = spec.volume_max;

      const int vol_digits = (int)MathMax(0, MathCeil(-MathLog10(spec.volume_step) - 1e-9));
      vol = NormalizeDouble(vol, vol_digits);
      if(vol < spec.volume_min)
         return 0.0;
      return vol;
   }

   static bool Reject(RiskGateResult &out,
                      const ENUM_DD_BAND band,
                      const string code,
                      const string reason)
   {
      out.passed       = false;
      out.dd_band      = band;
      out.block_code   = code;
      out.reason       = reason;
      out.evaluated_at = TimeTradeServer();
      return false;
   }

public:
   //--- Resolve effective max spread without clamping AUTO_HIST by manual limit
   static double ResolveEffectiveMaxSpread(const SystemInputConfig &cfg,
                                           const AssetProfileConfig &profile)
   {
      if(cfg.spread_mode == SPREAD_MODE_AUTO_HIST &&
         profile.validated &&
         profile.max_spread_points > 0.0)
         return profile.max_spread_points;

      return cfg.max_spread_points;
   }

   //--- Deterministic evaluation for any exposure-changing operation
   static bool Evaluate(const ENUM_EXPOSURE_OP op,
                        const ENUM_SIGNAL_DIRECTION direction,
                        const double entry_price,
                        const double stop_loss,
                        const double requested_volume,
                        const SystemInputConfig &cfg,
                        const SymbolSpecInfo &spec,
                        const AssetProfileConfig &profile,
                        const AIStatusInfo &ai_status,
                        const PositionSummary &pos,
                        const CDrawdownControl &dd,
                        const CExposureManager &exposure,
                        const CMarginManager &margin,
                        const bool safe_mode,
                        const ENUM_SAFE_MODE_REASON safe_reason,
                        const bool magic_conflict,
                        const ENUM_REGIME_TYPE regime,
                        const double spread_points,
                        const int quote_age_sec,
                        RiskGateResult &out)
   {
      out.Reset();
      const ENUM_DD_BAND band = dd.GetBand();
      out.dd_band = band;

      // 1. Trading mode check: SCAN_ONLY never submits live/demo orders
      if(cfg.trading_mode == MODE_SCAN_ONLY)
         return Reject(out, band, "SCAN_ONLY", "Trading mode is SCAN_ONLY");

      // 2. Magic conflict check
      if(magic_conflict)
         return Reject(out, band, "MAGIC_CONFLICT", "Duplicate Magic Number conflict detected");

      // 3. Symbol spec validation
      if(!spec.is_valid || spec.symbol != _Symbol)
         return Reject(out, band, "MISSING_SPEC", "SymbolSpecInfo invalid or mismatched");

      if(spec.trade_mode != SYMBOL_TRADE_MODE_FULL)
         return Reject(out, band, "MARKET_CLOSED", "Symbol trade mode is not FULL");

      // 4. Quote freshness & price sanity
      if(quote_age_sec > cfg.max_quote_age_sec)
         return Reject(out, band, "STALE_QUOTE",
                       StringFormat("Quote age %ds > max %ds", quote_age_sec, cfg.max_quote_age_sec));

      if(entry_price <= 0.0 || !MathIsValidNumber(entry_price))
         return Reject(out, band, "INVALID_PRICE", "Entry price invalid");

      // 5. Risk reduction path is permitted even in Safe Mode (if volume & spec valid)
      if(op == EXP_OP_RISK_REDUCE)
      {
         const double norm_vol = NormalizeVolumeFloor(requested_volume, spec);
         if(norm_vol <= 0.0)
            return Reject(out, band, "INVALID_REDUCE_VOL", "Risk reduction volume below minimum");
         out.passed         = true;
         out.block_code     = "PASS_REDUCE";
         out.reason         = "Risk reduction permitted";
         out.allowed_volume = norm_vol;
         out.evaluated_at   = TimeTradeServer();
         return true;
      }

      // 6. Safe Mode blocks ALL new exposure (entry / grid / hedge)
      if(safe_mode)
         return Reject(out, band, "SAFE_MODE",
                       StringFormat("Safe Mode active: %s", SafeModeReasonToString(safe_reason)));

      // 7. Operation-specific enablement flags
      if(op == EXP_OP_NEW_ENTRY && !cfg.allow_new_entries)
         return Reject(out, band, "ENTRIES_DISABLED", "New entries disabled by config/UI");

      if(op == EXP_OP_GRID_ADD && !cfg.use_grid)
         return Reject(out, band, "GRID_DISABLED", "Grid recovery is OFF");

      if(op == EXP_OP_HEDGE_ADD)
      {
         if(!cfg.use_hedge)
            return Reject(out, band, "HEDGE_DISABLED", "Hedge recovery is OFF");
         if(spec.margin_mode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
            return Reject(out, band, "NETTING_ACCOUNT", "Hedge requires RETAIL_HEDGING mode");
      }

      // 8. Mandatory ONNX check (AI cannot override RiskGate, but missing required AI blocks entries)
      if(cfg.onnx_required && ai_status.status != STATUS_ACTIVE)
         return Reject(out, band, "ONNX_UNAVAILABLE",
                       StringFormat("Mandatory ONNX status=%s", StatusToString(ai_status.status)));

      // 9. Regime & Spread checks
      if(regime == REGIME_ABNORMAL)
         return Reject(out, band, "ABNORMAL_REGIME", "Market regime is ABNORMAL");

      const double eff_max_spread = ResolveEffectiveMaxSpread(cfg, profile);
      if(spread_points > eff_max_spread)
         return Reject(out, band, "ABNORMAL_SPREAD",
                       StringFormat("Spread %.1f > max %.1f", spread_points, eff_max_spread));

      // 10. Drawdown band checks
      if(band == DD_EMERGENCY)
         return Reject(out, band, "DD_EMERGENCY", "Drawdown band is EMERGENCY");

      if(band == DD_CRITICAL && (op == EXP_OP_NEW_ENTRY || op == EXP_OP_GRID_ADD))
         return Reject(out, band, "DD_CRITICAL", "Drawdown band is CRITICAL");

      if(band == DD_DEFENSE && op == EXP_OP_GRID_ADD)
         return Reject(out, band, "DD_DEFENSE_NO_GRID", "Grid blocked in DD_DEFENSE");

      // 11. Direction & SL validation
      if(direction == DIR_NONE)
         return Reject(out, band, "NO_DIRECTION", "Signal direction is NONE");

      const double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      if(equity <= 0.0)
         return Reject(out, band, "ZERO_EQUITY", "Account equity <= 0");

      double final_vol = 0.0;
      double risk_money = 0.0;

      if(op == EXP_OP_NEW_ENTRY && requested_volume <= 0.0)
      {
         // Deterministic monetary sizing via OrderCalcProfit(); never widen SL to fit min lot
         if(stop_loss <= 0.0 || !MathIsValidNumber(stop_loss))
            return Reject(out, band, "MISSING_SL", "New entry requires valid hard Stop Loss");

         const double min_stop_dist = spec.stops_level * spec.point;
         if(MathAbs(entry_price - stop_loss) <= min_stop_dist)
            return Reject(out, band, "INVALID_SL_DIST", "Stop Loss within broker stops_level");

         double risk_per_1lot = 0.0;
         if(!CExposureManager::CalcMonetaryRisk(direction, 1.0, entry_price, stop_loss, risk_per_1lot))
            return Reject(out, band, "RISK_CALC_FAIL", "OrderCalcProfit failed for SL distance");

         const double dd_scale   = dd.GetRiskScaleFactor();
         const double risk_budget = equity * (cfg.risk_per_trade_pct / 100.0) * dd_scale;
         if(risk_budget <= 0.0)
            return Reject(out, band, "ZERO_RISK_BUDGET", "Risk budget is zero");

         // Check if even minimum lot exceeds monetary risk budget
         double min_lot_risk = 0.0;
         if(!CExposureManager::CalcMonetaryRisk(direction, spec.volume_min, entry_price, stop_loss, min_lot_risk))
            return Reject(out, band, "MIN_LOT_RISK_FAIL", "OrderCalcProfit failed for volume_min");

         if(min_lot_risk > risk_budget * 1.0001)
            return Reject(out, band, "MIN_LOT_EXCEEDS_BUDGET",
                          StringFormat("Min lot risk %.2f > budget %.2f", min_lot_risk, risk_budget));

         const double raw_vol = risk_budget / risk_per_1lot;
         final_vol = NormalizeVolumeFloor(raw_vol, spec);
         if(final_vol <= 0.0)
            return Reject(out, band, "VOLUME_BELOW_MIN", "Computed volume below SYMBOL_VOLUME_MIN");

         if(!CExposureManager::CalcMonetaryRisk(direction, final_vol, entry_price, stop_loss, risk_money))
            return Reject(out, band, "FINAL_RISK_CALC_FAIL", "Final OrderCalcProfit failed");
      }
      else
      {
         // Explicit volume (Grid / Hedge / pre-sized entry)
         final_vol = NormalizeVolumeFloor(requested_volume, spec);
         if(final_vol <= 0.0)
            return Reject(out, band, "INVALID_VOLUME", "Requested volume invalid or below SYMBOL_VOLUME_MIN");

         if(op == EXP_OP_HEDGE_ADD || op == EXP_OP_GRID_ADD || stop_loss > 0.0)
         {
            if(stop_loss <= 0.0 || !MathIsValidNumber(stop_loss))
               return Reject(out, band, "MISSING_SL", "Hedge/Grid operation requires valid hard Stop Loss");

            const double min_stop_dist = spec.stops_level * spec.point;
            if(MathAbs(entry_price - stop_loss) <= min_stop_dist)
               return Reject(out, band, "INVALID_SL_DIST", "Stop Loss within broker stops_level");

            if(!CExposureManager::CalcMonetaryRisk(direction, final_vol, entry_price, stop_loss, risk_money))
               return Reject(out, band, "RISK_CALC_FAIL", "OrderCalcProfit failed for Hedge/Grid SL distance");
         }
      }

      // 12. Exposure caps check
      string exp_reason = "";
      if(!exposure.CheckNewExposure(pos, direction, final_vol, risk_money, equity, spec, exp_reason))
         return Reject(out, band, "EXPOSURE_CAP", exp_reason);

      // 13. Pre-order margin check via OrderCalcMargin()
      MarginCheckResult mres;
      if(!margin.CheckPreOrder(direction, final_vol, entry_price, mres))
         return Reject(out, band, "MARGIN_BLOCK", mres.reason);

      // Passed all deterministic RiskGate checks
      out.passed               = true;
      out.block_code           = "PASS";
      out.reason               = "All RiskGate checks passed";
      out.allowed_volume       = final_vol;
      out.estimated_margin     = mres.required_margin;
      out.estimated_risk_money = risk_money;
      out.estimated_risk_pct   = (equity > 0.0) ? (risk_money / equity) * 100.0 : 0.0;
      out.evaluated_at         = TimeTradeServer();
      return true;
   }
};

#endif // __OB_MAAT_RISK_GATE_MQH__
