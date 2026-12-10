//+------------------------------------------------------------------+
//|                                   Test_RiskGate_And_SafeMode.mq5 |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Unit Test: RiskGate All Exposure Paths & Safe Mode Triggers    |
//+------------------------------------------------------------------+
#property copyright "OB-MAAT QA"
#property version   "1.00"
#property script_show_inputs

#include "..\Include\Core\Contracts.mqh"
#include "..\Include\Risk\RiskManager.mqh"

int g_passed = 0;
int g_failed = 0;

void AssertTrue(const bool cond, const string name)
{
   if(cond)
   {
      g_passed++;
      PrintFormat("[PASS] %s", name);
   }
   else
   {
      g_failed++;
      PrintFormat("[FAIL] %s", name);
   }
}

SymbolSpecInfo MakeMockSpec()
{
   SymbolSpecInfo s;
   s.Reset();
   s.symbol           = _Symbol;
   s.is_valid         = true;
   s.digits           = 5;
   s.point            = 0.00001;
   s.tick_size        = 0.00001;
   s.tick_value       = 1.0;
   s.contract_size    = 100000.0;
   s.volume_min       = 0.01;
   s.volume_max       = 100.0;
   s.volume_step      = 0.01;
   s.stops_level      = 10;
   s.freeze_level     = 0;
   s.trade_mode       = SYMBOL_TRADE_MODE_FULL;
   s.calc_mode        = SYMBOL_CALC_MODE_FOREX;
   s.margin_mode      = ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   s.account_currency = "USD";
   s.account_leverage = 100;
   s.last_refresh     = TimeCurrent();
   return s;
}

void OnStart()
{
   Print("=== OB-MAAT Test_RiskGate_And_SafeMode START ===");

   SystemInputConfig cfg;
   cfg.Reset();
   cfg.trading_mode      = MODE_DEMO;
   cfg.allow_new_entries = true;
   cfg.onnx_required     = false;

   SymbolSpecInfo spec = MakeMockSpec();

   AssetProfileConfig profile;
   profile.Reset();
   profile.asset_class = ASSET_FOREX;
   profile.validated   = true;

   AIStatusInfo ai;
   ai.Reset();
   ai.status = STATUS_ACTIVE;

   PositionSummary pos;
   pos.Reset();

   BasketSummary basket;
   basket.Reset();

   CRiskManager rm;
   rm.Init(cfg);

   // 1. Safe Mode Triggers via UpdateHealth
   // 1a. Stale Quote
   rm.UpdateHealth(cfg, spec, profile, ai, basket, REGIME_BULL_TREND, 10.0, cfg.max_quote_age_sec + 5, TimeCurrent());
   AssertTrue(rm.IsSafeMode() && rm.GetSafeModeReason() == SAFE_STALE_QUOTE, "SafeMode triggers on SAFE_STALE_QUOTE");

   // 1b. Missing Spec
   SymbolSpecInfo bad_spec = spec;
   bad_spec.is_valid = false;
   rm.UpdateHealth(cfg, bad_spec, profile, ai, basket, REGIME_BULL_TREND, 10.0, 1, TimeCurrent());
   AssertTrue(rm.IsSafeMode() && rm.GetSafeModeReason() == SAFE_MISSING_SPEC, "SafeMode triggers on SAFE_MISSING_SPEC");

   // 1c. Mandatory ONNX fail
   SystemInputConfig cfg_onnx = cfg;
   cfg_onnx.onnx_required = true;
   AIStatusInfo ai_missing;
   ai_missing.Reset();
   ai_missing.status = STATUS_NOT_AVAILABLE;
   rm.UpdateHealth(cfg_onnx, spec, profile, ai_missing, basket, REGIME_BULL_TREND, 10.0, 1, TimeCurrent());
   AssertTrue(rm.IsSafeMode() && rm.GetSafeModeReason() == SAFE_ONNX_MANDATORY_FAIL, "SafeMode triggers on SAFE_ONNX_MANDATORY_FAIL");

   // 1d. Abnormal Spread
   rm.UpdateHealth(cfg, spec, profile, ai, basket, REGIME_BULL_TREND, cfg.max_spread_points + 25.0, 1, TimeCurrent());
   AssertTrue(rm.IsSafeMode() && rm.GetSafeModeReason() == SAFE_ABNORMAL_SPREAD, "SafeMode triggers on SAFE_ABNORMAL_SPREAD");

   // 1e. Abnormal Regime / Volatility
   rm.UpdateHealth(cfg, spec, profile, ai, basket, REGIME_ABNORMAL, 10.0, 1, TimeCurrent());
   AssertTrue(rm.IsSafeMode() && rm.GetSafeModeReason() == SAFE_ABNORMAL_VOL, "SafeMode triggers on SAFE_ABNORMAL_VOL");

   // 1f. Magic Conflict
   rm.SetMagicConflict(true);
   rm.UpdateHealth(cfg, spec, profile, ai, basket, REGIME_BULL_TREND, 10.0, 1, TimeCurrent());
   AssertTrue(rm.IsSafeMode() && rm.GetSafeModeReason() == SAFE_MAGIC_CONFLICT, "SafeMode triggers on SAFE_MAGIC_CONFLICT");
   rm.SetMagicConflict(false);

   // 1g. State Uncertain
   rm.SetStateUncertain(true);
   rm.UpdateHealth(cfg, spec, profile, ai, basket, REGIME_BULL_TREND, 10.0, 1, TimeCurrent());
   AssertTrue(rm.IsSafeMode() && rm.GetSafeModeReason() == SAFE_STATE_UNCERTAIN, "SafeMode triggers on SAFE_STATE_UNCERTAIN");
   rm.ClearLatchedErrors();

   // 1h. Repeated Execution Errors
   for(int i = 0; i < cfg.max_consecutive_errors; i++)
      rm.RecordExecutionError();
   rm.UpdateHealth(cfg, spec, profile, ai, basket, REGIME_BULL_TREND, 10.0, 1, TimeCurrent());
   AssertTrue(rm.IsSafeMode() && rm.GetSafeModeReason() == SAFE_REPEATED_ERRORS, "SafeMode triggers on SAFE_REPEATED_ERRORS");
   rm.ClearLatchedErrors();

   // 2. RiskGate on Every Exposure Path
   SignalStruct sig;
   sig.Reset();
   sig.direction   = DIR_BUY;
   sig.entry_price = 1.10000;
   sig.stop_loss   = 1.09500;
   sig.take_profit = 1.11000;
   sig.regime      = REGIME_BULL_TREND;
   sig.is_valid    = true;

   RiskGateResult rg;

   // 2a. SCAN_ONLY blocks all new exposure
   SystemInputConfig cfg_scan = cfg;
   cfg_scan.trading_mode = MODE_SCAN_ONLY;
   AssertTrue(rm.ValidateNewEntry(sig, cfg_scan, spec, profile, ai, pos, 10.0, 1, rg) == false && rg.block_code == "SCAN_ONLY",
              "RiskGate blocks NewEntry in SCAN_ONLY");
   AssertTrue(rm.ValidateGridAdd(DIR_BUY, 1.10000, 1.09500, 0.01, cfg_scan, spec, profile, ai, pos, REGIME_SIDEWAY, 10.0, 1, rg) == false && rg.block_code == "SCAN_ONLY",
              "RiskGate blocks GridAdd in SCAN_ONLY");
   AssertTrue(rm.ValidateHedgeAdd(DIR_SELL, 1.10000, 1.10500, 0.01, cfg_scan, spec, profile, ai, pos, REGIME_SIDEWAY, 10.0, 1, rg) == false && rg.block_code == "SCAN_ONLY",
              "RiskGate blocks HedgeAdd in SCAN_ONLY");

   // 2b. Safe Mode blocks NewEntry/GridAdd/HedgeAdd, but permits RiskReduction
   rm.SetManualSafeMode(true);
   rm.UpdateHealth(cfg, spec, profile, ai, basket, REGIME_BULL_TREND, 10.0, 1, TimeCurrent());
   AssertTrue(rm.IsSafeMode(), "Manual SafeMode active");
   AssertTrue(rm.ValidateNewEntry(sig, cfg, spec, profile, ai, pos, 10.0, 1, rg) == false,
              "RiskGate blocks NewEntry in SafeMode");
   AssertTrue(rm.ValidateGridAdd(DIR_BUY, 1.10000, 1.09500, 0.01, cfg, spec, profile, ai, pos, REGIME_SIDEWAY, 10.0, 1, rg) == false,
              "RiskGate blocks GridAdd in SafeMode");
   AssertTrue(rm.ValidateHedgeAdd(DIR_SELL, 1.10000, 1.10500, 0.01, cfg, spec, profile, ai, pos, REGIME_SIDEWAY, 10.0, 1, rg) == false,
              "RiskGate blocks HedgeAdd in SafeMode");
   AssertTrue(rm.ValidateRiskReduction(DIR_BUY, 1.10000, 0.01, cfg, spec, profile, ai, pos, REGIME_BULL_TREND, 10.0, 1, rg) == true && rg.block_code == "PASS_REDUCE",
              "RiskGate permits RiskReduction during SafeMode");

   // 2c. DEF-002: HedgeAdd and GridAdd require valid hard Stop Loss (MISSING_SL)
   CRiskManager rm_sl;
   rm_sl.Init(cfg);
   AssertTrue(rm_sl.ValidateGridAdd(DIR_BUY, 1.10000, 0.0, 0.01, cfg, spec, profile, ai, pos, REGIME_SIDEWAY, 10.0, 1, rg) == false && rg.block_code == "MISSING_SL",
              "DEF-002: RiskGate blocks GridAdd without Stop Loss (MISSING_SL)");
   AssertTrue(rm_sl.ValidateHedgeAdd(DIR_SELL, 1.10000, 0.0, 0.01, cfg, spec, profile, ai, pos, REGIME_SIDEWAY, 10.0, 1, rg) == false && rg.block_code == "MISSING_SL",
              "DEF-002: RiskGate blocks HedgeAdd without Stop Loss (MISSING_SL)");

   PrintFormat("=== OB-MAAT Test_RiskGate_And_SafeMode END: PASS=%d FAIL=%d ===", g_passed, g_failed);
}
//+------------------------------------------------------------------+
