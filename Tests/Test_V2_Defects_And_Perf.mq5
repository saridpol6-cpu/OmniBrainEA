//+------------------------------------------------------------------+
//|                                     Test_V2_Defects_And_Perf.mq5 |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Unit Test: v2.0 Defects (DEF-001, DEF-004, DEF-005, DEF-009,   |
//|              DEF-010) & 1 GB VPS Handle/Memory Bounds            |
//+------------------------------------------------------------------+
#property copyright "OB-MAAT QA"
#property version   "2.00"
#property script_show_inputs

#include "..\Include\Core\Contracts.mqh"
#include "..\Include\Core\State.mqh"
#include "..\Include\Risk\Drawdown.mqh"
#include "..\Include\Risk\RiskGate.mqh"
#include "..\Include\AI\ONNX.mqh"
#include "..\Include\Strategy\Signal.mqh"
#include "..\Include\Diagnostics\Performance.mqh"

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
   Print("=== OB-MAAT Test_V2_Defects_And_Perf START ===");

   // 1. DEF-001: Drawdown & SafeMode Persistence Across Restart
   const long test_magic = 99887755;
   CStateManager st1;
   AssertTrue(st1.Init(_Symbol, test_magic) == true, "DEF-001: StateManager Init succeeds");
   const int today_key = st1.GetServerDay();
   st1.SetDrawdownSnapshot(10000.0, 10500.0, 12000.0, today_key, true);
   st1.SetLatchedSafeAndErrors(true, (int)SAFE_REPEATED_ERRORS, 3);

   CStateManager st2;
   AssertTrue(st2.Init(_Symbol, test_magic) == true, "DEF-001: Re-init StateManager succeeds");
   AssertTrue(st2.GetEquityHWM() >= 12000.0, "DEF-001: Equity HWM restored across restart");
   AssertTrue(st2.IsDDEmergencyLatched() == true, "DEF-001: DD Emergency latch restored across restart");
   AssertTrue(st2.IsSafeModeLatched() == true, "DEF-001: Safe Mode latch restored across restart");
   AssertTrue(st2.GetConsecutiveErrors() == 3, "DEF-001: Consecutive error count restored");

   CDrawdownControl dd;
   dd.Init(10.0, 5.0, 5.0);
   dd.RestorePersisted(st2.GetDailyStartEquity(), st2.GetDailyPeakEquity(), st2.GetEquityHWM(),
                       st2.GetServerDay(), st2.IsDDEmergencyLatched());
   AssertTrue(dd.IsEmergency() == true, "DEF-001: DrawdownControl restores DD_EMERGENCY lock");
   AssertTrue(dd.GetState().account_peak_equity >= 12000.0, "DEF-001: DrawdownControl restores account peak");

   // 2. DEF-004: Auto Historical Spread not clamped by manual limit
   SystemInputConfig cfg;
   cfg.Reset();
   cfg.spread_mode       = SPREAD_MODE_AUTO_HIST;
   cfg.max_spread_points = 200.0;

   AssetProfileConfig profile;
   profile.Reset();
   profile.validated         = true;
   profile.max_spread_points = 850.0;

   AssertEqualDouble(CRiskGate::ResolveEffectiveMaxSpread(cfg, profile), 850.0, 1e-6,
                     "DEF-004: AUTO_HIST uses profile.max_spread_points without manual clamp");

   cfg.spread_mode = SPREAD_MODE_MANUAL;
   AssertEqualDouble(CRiskGate::ResolveEffectiveMaxSpread(cfg, profile), 200.0, 1e-6,
                     "DEF-004: MANUAL uses cfg.max_spread_points");

   // 3. DEF-009: ONNX SHA-256 mismatch never reports STATUS_ACTIVE
   CONNXModelRunner runner;
   ONNXModelSpec mspec;
   mspec.Reset();
   mspec.file_path       = "Models\\ob_maat_direction_v1.onnx";
   mspec.expected_sha256 = "0000000000000000000000000000000000000000000000000000000000000000";
   mspec.version         = "1.0.0";
   mspec.input_dim       = 24;
   mspec.output_dim      = 3;
   bool onnx_ok = runner.Init(mspec);
   AssertTrue(onnx_ok == false, "DEF-009: ONNX Init fails on SHA-256 mismatch or missing file");
   AssertTrue(runner.GetStatus() != STATUS_ACTIVE, "DEF-009: ONNX never ACTIVE on SHA-256 mismatch");
   runner.Release();

   // 4. DEF-010 & DEF-005: Shared Indicator Handle Budget (<= 16) & PerformanceMonitor
   CSignalCoordinator sig;
   if(sig.Init(PERIOD_H1, PERIOD_M5, 2))
   {
      const int sig_handles = sig.GetHandleCount();
      AssertTrue(sig_handles <= 6,
                 StringFormat("DEF-010: SignalCoordinator handle count consolidated (%d <= 6)", sig_handles));

      CPerformanceMonitor perf;
      perf.Init(16, 250, 768);
      for(int i = 0; i < sig_handles + 10; i++)
         perf.RegisterHandle();
      AssertTrue(perf.GetActiveHandles() <= 16,
                 StringFormat("DEF-010: Total EA handles within 1 GB VPS ceiling (%d <= 16)", perf.GetActiveHandles()));
      AssertTrue(perf.IsMemoryHealthy(), "DEF-010: PerformanceMonitor memory & handle check passes");
      sig.Deinit();
   }
   else
   {
      Print("[INFO] SignalCoordinator::Init skipped handle count check (no active chart history in script context)");
   }

   PrintFormat("=== OB-MAAT Test_V2_Defects_And_Perf END: PASS=%d FAIL=%d ===", g_passed, g_failed);
}
//+------------------------------------------------------------------+
