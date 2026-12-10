//+------------------------------------------------------------------+
//|                                   Test_Contracts_And_Defaults.mq5 |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Unit Test: Contracts, Hard Invariants, Defaults & Helpers |
//+------------------------------------------------------------------+
#property copyright "OB-MAAT QA"
#property version   "1.00"
#property script_show_inputs

#include "..\Include\Core\Contracts.mqh"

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

void AssertEqualDouble(const double actual, const double expected, const double eps, const string name)
{
   if(MathAbs(actual - expected) <= eps)
   {
      g_passed++;
      PrintFormat("[PASS] %s (%.6f)", name, actual);
   }
   else
   {
      g_failed++;
      PrintFormat("[FAIL] %s (actual=%.6f, expected=%.6f)", name, actual, expected);
   }
}

void OnStart()
{
   Print("=== OB-MAAT Test_Contracts_And_Defaults START ===");

   // 1. Hard Architectural Invariant Constants
   AssertTrue(OB_INVARIANT_SINGLE_SYMBOL == true,  "Invariant: SINGLE_SYMBOL == true");
   AssertTrue(OB_INVARIANT_NO_MARTINGALE == true,  "Invariant: NO_MARTINGALE == true");
   AssertEqualDouble(OB_GRID_MULTIPLIER_STRICT, 1.0, 1e-9, "Invariant: GRID_MULTIPLIER_STRICT == 1.0");
   AssertTrue(OB_DEFAULT_GRID_ENABLED == false,    "Default: GRID_ENABLED == false");
   AssertTrue(OB_DEFAULT_HEDGE_ENABLED == false,   "Default: HEDGE_ENABLED == false");
   AssertTrue(OB_INVARIANT_AI_ADVISORY == true,    "Invariant: AI_ADVISORY == true");

   // 2. SystemInputConfig Safe Defaults
   SystemInputConfig cfg;
   cfg.Reset();
   AssertTrue(cfg.trading_mode == MODE_SCAN_ONLY,  "Default trading_mode == MODE_SCAN_ONLY");
   AssertTrue(cfg.allow_new_entries == false,      "Default allow_new_entries == false");
   AssertTrue(cfg.use_grid == false,               "Default use_grid == false");
   AssertTrue(cfg.use_hedge == false,              "Default use_hedge == false");
   AssertTrue(cfg.onnx_required == true,           "Default onnx_required == true");
   AssertTrue(cfg.magic_number == OB_DEFAULT_MAGIC_NUMBER, "Default magic_number matches constant");

   // 3. AIStatusInfo Default (Never ACTIVE when uninitialized)
   AIStatusInfo ai;
   ai.Reset();
   AssertTrue(ai.status == STATUS_NOT_AVAILABLE,   "Default AI status == STATUS_NOT_AVAILABLE");
   AssertTrue(ai.status != STATUS_ACTIVE,          "Default AI status != STATUS_ACTIVE");
   AssertEqualDouble(ai.prob_margin, 0.0, 1e-9,    "Default AI prob_margin == 0.0 (Ambiguous)");
   AssertEqualDouble(ai.prob_confidence, 0.0, 1e-9,"Default AI prob_confidence == 0.0");
   AssertEqualDouble(ai.calibration_temp, 1.0, 1e-9,"Default AI calibration_temp == 1.0 (Raw)");
   AssertTrue(OB_AI_MIN_EDGE_MARGIN > 0.0 && OB_AI_MIN_EDGE_MARGIN < 0.50,
              "AI gate: OB_AI_MIN_EDGE_MARGIN is a sane fraction");
   AssertTrue(OB_AI_AGREE_PROB_MIN < OB_AI_OPPOSE_PROB_MIN,
              "AI gate: agree threshold below oppose threshold");

   // 4. RiskGateResult Default (Fail-closed)
   RiskGateResult rg;
   rg.Reset();
   AssertTrue(rg.passed == false,                  "Default RiskGateResult.passed == false");
   AssertEqualDouble(rg.allowed_volume, 0.0, 1e-9, "Default RiskGateResult.allowed_volume == 0.0");

   // 5. DashboardSnapshot Default
   DashboardSnapshot snap;
   snap.Reset();
   AssertTrue(snap.symbol == _Symbol,              "Default DashboardSnapshot.symbol == _Symbol");
   AssertTrue(snap.trading_mode == MODE_SCAN_ONLY, "Default DashboardSnapshot.trading_mode == MODE_SCAN_ONLY");
   AssertTrue(snap.new_entries_allowed == false,   "Default DashboardSnapshot.new_entries_allowed == false");
   AssertTrue(snap.grid_enabled == false,          "Default DashboardSnapshot.grid_enabled == false");
   AssertTrue(snap.hedge_enabled == false,         "Default DashboardSnapshot.hedge_enabled == false");
   AssertTrue(snap.ai_status == STATUS_NOT_AVAILABLE, "Default DashboardSnapshot.ai_status == STATUS_NOT_AVAILABLE");

   // 6. Confidence Bands
   AssertTrue(ConfidenceToBand(40.0) == CONF_HOLD,      "Confidence 40 -> CONF_HOLD");
   AssertTrue(ConfidenceToBand(55.0) == CONF_OBSERVE,   "Confidence 55 -> CONF_OBSERVE");
   AssertTrue(ConfidenceToBand(65.0) == CONF_CANDIDATE, "Confidence 65 -> CONF_CANDIDATE");
   AssertTrue(ConfidenceToBand(75.0) == CONF_HIGH,      "Confidence 75 -> CONF_HIGH");

   PrintFormat("=== OB-MAAT Test_Contracts_And_Defaults END: PASS=%d FAIL=%d ===", g_passed, g_failed);
}
//+------------------------------------------------------------------+
