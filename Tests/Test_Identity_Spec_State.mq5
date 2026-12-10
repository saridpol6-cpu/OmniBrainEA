//+------------------------------------------------------------------+
//|                                     Test_Identity_Spec_State.mq5 |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Unit Test: Identity, Duplicate Magic, Spec Norm, State Recon   |
//+------------------------------------------------------------------+
#property copyright "OB-MAAT QA"
#property version   "1.00"
#property script_show_inputs

#include "..\Include\Core\Contracts.mqh"
#include "..\Include\Core\Identity.mqh"
#include "..\Include\Core\SymbolSpec.mqh"
#include "..\Include\Core\State.mqh"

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
   Print("=== OB-MAAT Test_Identity_Spec_State START ===");

   const long test_magic = 99887766;
   const long acc_login  = AccountInfoInteger(ACCOUNT_LOGIN);
   const string prefix   = StringFormat("OBMAAT_%I64d_%s_%I64d", acc_login, _Symbol, test_magic);

   // Ensure clean GlobalVariables before test
   GlobalVariableDel(prefix + "_TS");
   GlobalVariableDel(prefix + "_CID");

   // 1. Identity & Symbol+Magic Isolation
   CIdentityGuard id1;
   AssertTrue(id1.Init(_Symbol, test_magic, 60) == true,  "Identity Init succeeds when unlocked");
   AssertTrue(id1.HasMagicConflict() == false,            "Identity HasMagicConflict == false");
   AssertTrue(id1.OwnsLock() == true,                     "Identity OwnsLock == true");

   AssertTrue(id1.MatchesOrderFilter(_Symbol, test_magic) == true,      "Filter matches _Symbol + Magic");
   AssertTrue(id1.MatchesOrderFilter("EURUSD_FAKE", test_magic) == false, "Filter rejects other symbol");
   AssertTrue(id1.MatchesOrderFilter(_Symbol, test_magic + 1) == false, "Filter rejects other Magic");
   AssertTrue(id1.MatchesOrderFilter(_Symbol, 0) == false,              "Filter rejects Magic 0 (manual)");

   // 2. Duplicate Magic Detection (simulate another chart holding active lock)
   GlobalVariableSet(prefix + "_TS", (double)TimeLocal());
   GlobalVariableSet(prefix + "_CID", (double)((ChartID() % 1000000000LL) + 12345.0));

   CIdentityGuard id2;
   AssertTrue(id2.Init(_Symbol, test_magic, 60) == false, "Duplicate Magic Init returns false");
   AssertTrue(id2.HasMagicConflict() == true,             "Duplicate Magic sets HasMagicConflict == true");
   AssertTrue(id2.OwnsLock() == false,                    "Duplicate Magic does not own lock");

   // Clean up identity GVs
   GlobalVariableDel(prefix + "_TS");
   GlobalVariableDel(prefix + "_CID");

   // 3. SymbolSpec Normalization
   CSymbolSpec spec_mgr;
   if(spec_mgr.Refresh())
   {
      SymbolSpecInfo s = spec_mgr.GetSpec();
      AssertTrue(s.is_valid, "SymbolSpec Refresh valid on current chart");
      AssertTrue(spec_mgr.NormalizeVolume(s.volume_min * 0.5) == 0.0,
                 "NormalizeVolume below volume_min returns 0.0");
      double norm_min = spec_mgr.NormalizeVolume(s.volume_min);
      AssertTrue(MathAbs(norm_min - s.volume_min) <= 1e-9,
                 "NormalizeVolume(volume_min) == volume_min");
      double norm_over = spec_mgr.NormalizeVolume(s.volume_max * 2.0);
      AssertTrue(norm_over <= s.volume_max + 1e-9,
                 "NormalizeVolume above volume_max clips to <= volume_max");

      double p = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(p > 0.0)
      {
         double np = spec_mgr.NormalizePrice(p + s.tick_size * 0.123);
         AssertTrue(np > 0.0, "NormalizePrice produces positive price");
      }
   }
   else
   {
      Print("[INFO] SymbolSpec Refresh returned false (no active terminal quote/spec in this context)");
   }

   // 4. State Manager Restart Reconciliation
   CStateManager st;
   AssertTrue(st.Init(_Symbol, test_magic) == true, "StateManager Init succeeds");
   st.UpdateEquityAndRollover();
   st.ResetDailyStats();

   PositionSummary pos;
   BasketSummary   basket;
   pos.Reset();
   basket.Reset();
   st.ReconcileWithServer(pos, basket);
   AssertTrue(pos.total_count >= 0, "StateManager ReconcileWithServer completes with valid count");

   // Clean up state GVs
   const string st_prefix = StringFormat("OBMAAT_ST_%I64d_%s_%I64d", acc_login, _Symbol, test_magic);
   GlobalVariableDel(st_prefix + "_HWM");
   GlobalVariableDel(st_prefix + "_DEQ");
   GlobalVariableDel(st_prefix + "_DAY");

   PrintFormat("=== OB-MAAT Test_Identity_Spec_State END: PASS=%d FAIL=%d ===", g_passed, g_failed);
}
//+------------------------------------------------------------------+
