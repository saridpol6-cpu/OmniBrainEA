//+------------------------------------------------------------------+
//|                                       Test_Recovery_And_ONNX.mq5 |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Unit Test: Grid/Hedge Defaults, Bounds & ONNX Absent Handling  |
//+------------------------------------------------------------------+
#property copyright "OB-MAAT QA"
#property version   "1.00"
#property script_show_inputs

#include "..\Include\Core\Contracts.mqh"
#include "..\Include\Recovery\Recovery.mqh"
#include "..\Include\AI\Recovery.mqh"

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

void OnStart()
{
   Print("=== OB-MAAT Test_Recovery_And_ONNX START ===");

   // 1. Recovery Defaults (Grid & Hedge OFF)
   SystemInputConfig cfg;
   cfg.Reset();
   AssetProfileConfig profile;
   profile.Reset();
   profile.asset_class = ASSET_FOREX;
   profile.validated   = true;

   CRecoveryManager rec;
   rec.Init(cfg, profile);
   AssertTrue(rec.IsGridEnabled() == false,  "Recovery: Grid OFF by default");
   AssertTrue(rec.IsHedgeEnabled() == false, "Recovery: Hedge OFF by default");

   // 2. Grid 1.0x Strict Multiplier (No Martingale)
   CGridManager grid;
   GridConfig gcfg;
   gcfg.Reset();
   gcfg.enabled    = true;
   gcfg.multiplier = 2.0; // Attempt Martingale
   grid.Init(cfg.magic_number, gcfg);
   AssertTrue(MathAbs(grid.GetConfig().multiplier - 1.0) <= 1e-9,
              "Grid: Multiplier strictly clamped to 1.0 (no Martingale)");

   // 3. Grid & Hedge Blocked in Safe Mode / DD_DEFENSE / REGIME_ABNORMAL
   SymbolSpecInfo spec;
   spec.Reset();
   spec.symbol        = _Symbol;
   spec.is_valid      = true;
   spec.digits        = 5;
   spec.point         = 0.00001;
   spec.tick_size     = 0.00001;
   spec.tick_value    = 1.0;
   spec.contract_size = 100000.0;
   spec.volume_min    = 0.01;
   spec.volume_max    = 100.0;
   spec.volume_step   = 0.01;
   spec.trade_mode    = SYMBOL_TRADE_MODE_FULL;
   spec.margin_mode   = ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;

   BasketSummary basket;
   basket.Reset();
   basket.is_active         = true;
   basket.primary_direction = DIR_BUY;
   basket.grid_levels       = 1;
   basket.total_volume      = 0.01;
   basket.basket_dd_pct     = 1.0;

   rec.SetGridEnabled(true);
   rec.SetHedgeEnabled(true);

   RecoveryDecision dec = rec.Evaluate(spec, profile, basket, MODE_DEMO, true, true,
                                       DD_NORMAL, REGIME_SIDEWAY, false,
                                       1.10000, 1.10010, 100.0, 0.0, 1, 15, 10000.0, 500.0);
   AssertTrue(dec.action == REC_ACTION_NONE, "Recovery: Blocked when safe_mode == true");

   dec = rec.Evaluate(spec, profile, basket, MODE_DEMO, true, false,
                      DD_DEFENSE, REGIME_SIDEWAY, false,
                      1.10000, 1.10010, 100.0, 0.0, 1, 15, 10000.0, 500.0);
   AssertTrue(dec.action != REC_ACTION_GRID_ADD, "Recovery: Grid blocked in DD_DEFENSE");

   dec = rec.Evaluate(spec, profile, basket, MODE_DEMO, true, false,
                      DD_NORMAL, REGIME_ABNORMAL, false,
                      1.10000, 1.10010, 100.0, 0.0, 1, 15, 10000.0, 500.0);
   AssertTrue(dec.action == REC_ACTION_NONE, "Recovery: Blocked in REGIME_ABNORMAL");

   // 4. Netting Account Blocks Hedge
   SymbolSpecInfo net_spec = spec;
   net_spec.margin_mode = ACCOUNT_MARGIN_MODE_RETAIL_NETTING;
   CHedgeManager hedge;
   HedgeConfig hcfg;
   hcfg.Reset();
   hcfg.enabled = true;
   hedge.Init(cfg.magic_number, hcfg);
   HedgeEvalResult hres = hedge.Evaluate(net_spec, basket, MODE_DEMO, false, DD_NORMAL,
                                         REGIME_SIDEWAY, 1.10000, 1.10010, 100.0, 1, 15, 10000.0, 500.0);
   AssertTrue(hres.action == HEDGE_ACTION_NONE && hres.status == STATUS_NOT_AVAILABLE,
              "Hedge: Netting account marks STATUS_NOT_AVAILABLE and blocks");

   // 5. ApplyRiskGate blocks exposure if RiskGate failed
   RecoveryDecision mock_dec;
   mock_dec.Reset();
   mock_dec.action             = REC_ACTION_GRID_ADD;
   mock_dec.direction          = DIR_BUY;
   mock_dec.volume             = 0.01;
   mock_dec.requires_risk_gate = true;
   RiskGateResult fail_rg;
   fail_rg.Reset();
   fail_rg.passed     = false;
   fail_rg.block_code = "TEST_BLOCK";
   fail_rg.reason     = "Simulated RiskGate block";
   rec.ApplyRiskGate(mock_dec, fail_rg);
   AssertTrue(mock_dec.action == REC_ACTION_NONE && mock_dec.risk_gate_passed == false,
              "Recovery: ApplyRiskGate cancels action when RiskGate fails");

   // 6. OBM2 Absent / Invalid Handling (Never ACTIVE when .obm missing or SHA-256 mismatched)
   CAIManager ai_mgr;
   bool ai_ok = ai_mgr.Init(PERIOD_M15, true);
   AIStatusInfo ai_st = ai_mgr.GetStatusInfo();
   AssertTrue(ai_ok == false, "AI: Init returns false when mandatory .obm models are absent");
   AssertTrue(ai_st.status == STATUS_NOT_AVAILABLE || ai_st.status == STATUS_ERROR,
              "AI: Status is NOT_AVAILABLE or ERROR when .obm models missing (never ACTIVE)");
   AssertTrue(ai_st.status != STATUS_ACTIVE, "AI: Status != STATUS_ACTIVE");
   AssertTrue(ai_mgr.IsMandatoryMissingOrError() == true, "AI: IsMandatoryMissingOrError == true");
   ai_mgr.Deinit();

   CONNXModelRunner obm_bad;
   ONNXModelSpec bad_spec;
   bad_spec.Reset();
   bad_spec.file_path  = "Models\\nonexistent_v2.obm";
   bad_spec.version    = "2.0.0";
   bad_spec.input_dim  = 24;
   bad_spec.output_dim = 3;
   AssertTrue(obm_bad.Init(bad_spec) == false, "OBM2: Init fails closed on missing .obm file");
   AssertTrue(obm_bad.GetStatus() != STATUS_ACTIVE, "OBM2: Missing .obm never reports STATUS_ACTIVE");
   obm_bad.Release();

   PrintFormat("=== OB-MAAT Test_Recovery_And_ONNX END: PASS=%d FAIL=%d ===", g_passed, g_failed);
}
//+------------------------------------------------------------------+
