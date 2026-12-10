//+------------------------------------------------------------------+
//|                                               OmniBrain_MAAT.mq5 |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Single-Symbol Institutional Multi-Asset Adaptive EA      |
//+------------------------------------------------------------------+
#property copyright "OB-MAAT"
#property version   "1.00"
#property strict
#property tester_file "Models\\ob_maat_direction_v1.onnx"
#property tester_file "Models\\ob_maat_regime_v1.onnx"
#property tester_file "Models\\manifest.json"

//--- Core & Diagnostics
#include "Include/Core/Contracts.mqh"
#include "Include/Core/System.mqh"
#include "Include/Core/Identity.mqh"
#include "Include/Core/SymbolSpec.mqh"
#include "Include/Core/Validator.mqh"
#include "Include/Core/AssetProfile.mqh"
#include "Include/Core/State.mqh"
#include "Include/Diagnostics/Logger.mqh"
#include "Include/Diagnostics/Performance.mqh"

//--- AI / ONNX (Local Only, Advisory)
#include "Include/AI/Recovery.mqh"

//--- Strategy & Signal Coordinator
#include "Include/Strategy/Signal.mqh"

//--- Risk & Execution
#include "Include/Risk/RiskManager.mqh"
#include "Include/Execution/Position.mqh"
#include "Include/Execution/Basket.mqh"
#include "Include/Execution/Execution.mqh"
#include "Include/Execution/Exit.mqh"

//--- Optional Recovery (Grid & Hedge OFF by default)
#include "Include/Recovery/Recovery.mqh"

//--- Dashboard UI
#include "Include/Interface/Dashboard.mqh"

//+------------------------------------------------------------------+
//| Input Parameters (All Clamped & Validated at Init)               |
//+------------------------------------------------------------------+
input group "=== 1. Core & Instance Mode ==="
input long              InpMagicNumber          = OB_DEFAULT_MAGIC_NUMBER; // Magic Number (Unique per Symbol+Account)
input ENUM_TRADING_MODE InpTradingMode          = MODE_SCAN_ONLY;          // Trading Mode (Default: SCAN_ONLY)
input bool              InpAllowNewEntries      = false;                   // Allow New Entries (Default: false)
input ENUM_TIMEFRAMES   InpRegimeTF             = PERIOD_H1;               // Regime Timeframe
input ENUM_TIMEFRAMES   InpEntryTF              = PERIOD_M5;               // Entry & AI Feature Timeframe

input group "=== 2. Local AI / ONNX ==="
input bool              InpONNXRequired         = true;                    // Require Valid Local ONNX Model

input group "=== 3. Optional Recovery (OFF by Default) ==="
input bool              InpUseGrid              = false;                   // Enable ATR Grid (1.0x Strict, No Martingale)
input bool              InpUseHedge             = false;                   // Enable Cost-Aware Hedge (Hedging Accounts)
input int               InpMaxGridLevels        = 3;                       // Max Grid Levels
input double            InpMaxHedgeRatio        = 0.50;                    // Max Hedge Volume Ratio (0.0 - 1.0)

input group "=== 4. Risk & Drawdown Limits ==="
input double            InpRiskPerTradePct      = 0.50;                    // Risk Per Trade (% Equity)
input double            InpMaxDailyDDPct        = 3.00;                    // Max Daily Equity Drawdown (%)
input double            InpMaxTotalDDPct        = 8.00;                    // Max Total Peak-to-Trough Drawdown (%)
input double            InpMaxBasketDDPct       = 4.00;                    // Max Basket Drawdown (%)
input double            InpMaxSpreadPoints      = 50.0;                    // Max Allowed Spread (Points)

input group "=== 5. Safety, Execution & UI ==="
input int               InpMaxQuoteAgeSec       = 15;                      // Max Quote Age (Seconds)
input int               InpMaxConsecutiveErrors = 5;                       // Max Consecutive Execution Errors
input int               InpExecutionRetries     = 3;                       // Max Order Send Retries
input int               InpSlippagePoints       = 20;                      // Max Deviation (Points)
input bool              InpEnableFileLog        = true;                    // Enable Structured File Logging
input bool              InpShowDashboard        = true;                    // Show Institutional Dashboard UI

//+------------------------------------------------------------------+
//| Global Subsystem Instances                                       |
//+------------------------------------------------------------------+
CSystemManager      g_system;
CIdentityGuard      g_identity;
CSymbolSpec         g_spec;
CAssetProfile       g_profile;
CStateManager       g_state;
CLogger             g_logger;
CPerformanceMonitor g_perf;

CAIManager          g_ai;
CSignalCoordinator  g_signal;

CRiskManager        g_risk;
CPositionTracker    g_pos;
CBasketTracker      g_basket;
CExecutionEngine    g_exec;
CExitManager        g_exit;
CRecoveryManager    g_recovery;
CDashboard          g_dashboard;

//+------------------------------------------------------------------+
//| Runtime State Snapshots                                          |
//+------------------------------------------------------------------+
PositionSummary     g_pos_sum;
BasketSummary       g_basket_sum;
SignalStruct        g_last_signal;
OrderResultInfo     g_last_order;
datetime            g_last_traded_bar_time = 0;
datetime            g_last_grid_bar_time   = 0;
double              g_prev_close_ref       = 0.0;

//+------------------------------------------------------------------+
//| Helper: Build Validated Raw Config from Inputs                   |
//+------------------------------------------------------------------+
SystemInputConfig BuildRawConfig()
{
   SystemInputConfig cfg;
   cfg.Reset();
   cfg.magic_number           = InpMagicNumber;
   cfg.trading_mode           = InpTradingMode;
   cfg.allow_new_entries      = InpAllowNewEntries;
   cfg.use_grid               = InpUseGrid;
   cfg.use_hedge              = InpUseHedge;
   cfg.onnx_required          = InpONNXRequired;
   cfg.risk_per_trade_pct     = InpRiskPerTradePct;
   cfg.max_daily_dd_pct       = InpMaxDailyDDPct;
   cfg.max_total_dd_pct       = InpMaxTotalDDPct;
   cfg.max_basket_dd_pct      = InpMaxBasketDDPct;
   cfg.max_spread_points      = InpMaxSpreadPoints;
   cfg.max_grid_levels        = InpMaxGridLevels;
   cfg.max_hedge_ratio        = InpMaxHedgeRatio;
   cfg.max_quote_age_sec      = InpMaxQuoteAgeSec;
   cfg.max_consecutive_errors = InpMaxConsecutiveErrors;
   return cfg;
}

//+------------------------------------------------------------------+
//| Helper: Sync Positions & Basket from Server Truth                |
//+------------------------------------------------------------------+
void SyncServerState()
{
   const SystemInputConfig cfg  = g_system.GetConfig();
   const SymbolSpecInfo    spec = g_spec.GetSpec();
   const double            eq   = AccountInfoDouble(ACCOUNT_EQUITY);

   g_pos.Sync(cfg.magic_number, g_pos_sum);
   g_basket.Update(g_pos, g_pos_sum, spec, eq, 0.0, g_basket_sum);
}

//+------------------------------------------------------------------+
//| Helper: Execute Hedge Close or Reduce (Risk Reduction)           |
//+------------------------------------------------------------------+
bool ExecuteHedgeExitOrReduce(const RecoveryDecision &dec,
                              const SymbolSpecInfo &spec,
                              const double close_vol_target)
{
   if(g_pos_sum.total_count <= 0 || dec.direction == DIR_NONE)
      return false;

   const ENUM_POSITION_TYPE target_type = (dec.direction == DIR_BUY) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   double remaining = close_vol_target;
   bool   any_ok    = false;

   for(int i = g_pos.GetCount() - 1; i >= 0; i--)
   {
      TrackedPosition tp;
      if(!g_pos.GetAt(i, tp))
         continue;
      if(tp.type != target_type)
         continue;

      if(dec.action == REC_ACTION_HEDGE_CLOSE || remaining >= tp.volume - 1e-9)
      {
         if(g_exec.ClosePosition(tp.ticket, spec, "OB_HEDGE_CLOSE", g_risk, g_last_order))
         {
            any_ok = true;
            remaining -= tp.volume;
         }
      }
      else if(remaining >= spec.volume_min - 1e-9)
      {
         if(g_exec.PartialClosePosition(tp.ticket, remaining, spec, "OB_HEDGE_REDUCE", g_risk, g_last_order))
         {
            any_ok = true;
            remaining = 0.0;
         }
      }

      if(dec.action == REC_ACTION_HEDGE_REDUCE && remaining < spec.volume_min - 1e-9)
         break;
   }
   return any_ok;
}

//+------------------------------------------------------------------+
//| Helper: Build Backend DashboardSnapshot & Push to UI             |
//+------------------------------------------------------------------+
void UpdateDashboard(const bool force = false)
{
   if(!InpShowDashboard)
      return;

   DashboardSnapshot snap;
   snap.Reset();

   const SystemInputConfig  cfg     = g_system.GetConfig();
   const SymbolSpecInfo     spec    = g_spec.GetSpec();
   const AssetProfileConfig profile = g_profile.GetProfile();
   const AIStatusInfo       ai_info = g_ai.GetStatusInfo();

   MqlTick tick;
   const bool has_tick = g_spec.GetCurrentTick(tick);

   // 1. Header
   snap.ea_name           = OB_MAAT_NAME;
   snap.ea_version        = OB_MAAT_VERSION;
   snap.symbol            = _Symbol;
   snap.active_timeframes = "D1/H4/H1/M15/M5";
   snap.magic_number      = cfg.magic_number;
   snap.trading_mode      = cfg.trading_mode;
   snap.safe_mode         = (g_system.IsSafeMode() || g_risk.IsSafeMode());
   snap.safe_mode_reason  = (g_risk.IsSafeMode() && g_risk.GetSafeModeReason() != SAFE_NONE)
                            ? g_risk.GetSafeModeReason()
                            : g_system.GetSafeModeReason();

   if(snap.safe_mode)
      snap.instance_status = STATUS_BLOCKED;
   else if(cfg.trading_mode == MODE_SCAN_ONLY)
      snap.instance_status = STATUS_INACTIVE;
   else
      snap.instance_status = STATUS_ACTIVE;

   // 2. Status Strip
   snap.new_entries_allowed = (g_system.IsNewEntriesAllowed() && !g_risk.IsSafeMode());
   snap.market_status       = (spec.is_valid && g_spec.IsTradeAllowedOnSymbol() &&
                               g_spec.GetQuoteAgeSeconds() <= cfg.max_quote_age_sec)
                              ? STATUS_ACTIVE : STATUS_BLOCKED;
   snap.ai_status           = ai_info.status;
   snap.last_risk_gate      = g_risk.GetLastGateResult();
   snap.risk_gate_status    = snap.last_risk_gate.passed ? STATUS_ACTIVE :
                              ((snap.last_risk_gate.block_code == "INIT") ? STATUS_NOT_VALIDATED : STATUS_BLOCKED);
   snap.execution_status    = (cfg.trading_mode == MODE_SCAN_ONLY) ? STATUS_INACTIVE :
                              (snap.safe_mode ? STATUS_BLOCKED : STATUS_ACTIVE);

   // 3. Market
   snap.asset_class   = profile.asset_class;
   snap.bid           = has_tick ? tick.bid : 0.0;
   snap.ask           = has_tick ? tick.ask : 0.0;
   snap.spread_points = g_spec.GetSpreadPoints();
   snap.atr_points    = g_signal.GetATRPoints();
   snap.regime        = g_signal.GetRegimeType();
   snap.mtf_bias      = g_signal.GetMTFBiasLabel();
   snap.quote_age_sec = g_spec.GetQuoteAgeSeconds();

   // 4. AI
   snap.ai = ai_info;

   // 5. Signal
   snap.signal = g_last_signal;

   // 6. Position / Basket
   snap.positions = g_pos_sum;
   snap.basket    = g_basket_sum;

   // 7. Recovery
   g_recovery.FillDashboardSnapshot(snap);

   // 8. Risk
   snap.balance       = AccountInfoDouble(ACCOUNT_BALANCE);
   snap.equity        = AccountInfoDouble(ACCOUNT_EQUITY);
   snap.free_margin   = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   snap.margin_level  = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   snap.daily_dd_pct  = g_risk.GetDailyDDPct();
   snap.total_dd_pct  = g_risk.GetTotalDDPct();
   snap.basket_dd_pct = g_risk.GetBasketDDPct();
   snap.dd_band       = g_risk.GetDDBand();

   // 9. Footer
   snap.last_order      = g_last_order;
   snap.last_event_time = g_logger.GetLastEventTime();
   snap.last_error_text = g_logger.GetLastErrorText();
   snap.uptime_sec      = g_perf.GetUptimeSeconds();

   g_dashboard.Update(snap, force);
}

//+------------------------------------------------------------------+
//| Main Processing Cycle                                            |
//+------------------------------------------------------------------+
void RunCycle(const bool force_eval)
{
   g_perf.BeginCycle();
   g_identity.Heartbeat();

   if(g_identity.HasMagicConflict())
   {
      g_system.TriggerSafeMode(SAFE_MAGIC_CONFLICT, "Duplicate account+symbol+Magic detected");
      g_risk.SetMagicConflict(true);
   }

   g_spec.Refresh();
   const SystemInputConfig cfg = g_system.GetConfig();
   g_profile.BuildProfile(g_spec, cfg.max_spread_points);
   const SymbolSpecInfo     spec    = g_spec.GetSpec();
   const AssetProfileConfig profile = g_profile.GetProfile();

   if(!spec.is_valid)
      g_system.TriggerSafeMode(SAFE_MISSING_SPEC, "Invalid SymbolSpec");

   g_state.UpdateEquityAndRollover();
   SyncServerState();

   const double equity       = AccountInfoDouble(ACCOUNT_EQUITY);
   const double free_margin  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   const double margin_level = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   const double spread_pts   = g_spec.GetSpreadPoints();
   const int    quote_age    = g_spec.GetQuoteAgeSeconds();

   MqlTick tick;
   double bid = 0.0, ask = 0.0;
   if(g_spec.GetCurrentTick(tick))
   {
      bid = tick.bid;
      ask = tick.ask;
   }

   // 1. Local AI / ONNX update (new-bar / event cadence)
   const datetime entry_bar_time = iTime(_Symbol, InpEntryTF, 0);
   g_ai.Update(entry_bar_time, g_pos_sum, g_basket_sum, equity, margin_level, force_eval);
   const AIStatusInfo ai_info = g_ai.GetStatusInfo();

   // 2. Regime, MTF & Strategy SignalCoordinator
   g_signal.Evaluate(spec, profile, ai_info, bid, ask, spread_pts, g_last_signal);
   const ENUM_REGIME_TYPE regime  = g_signal.GetRegimeType();
   const double           atr_pts = g_signal.GetATRPoints();

   // 3. Risk Health & Safe Mode evaluation
   g_risk.UpdateHealth(cfg, spec, profile, ai_info, g_basket_sum, regime, spread_pts, quote_age, TimeCurrent());

   if(!g_perf.IsMemoryHealthy())
      g_logger.Warn("PERF", "MEM_HIGH", StringFormat("Used=%dMB", g_perf.GetUsedMemoryMB()));

   // 4. Unified ExitManager (always runs before any new exposure)
   g_exit.ManageExits(g_pos, g_pos_sum, g_basket_sum, spec, profile, ai_info,
                      cfg, g_risk, g_exec, regime, spread_pts, quote_age, atr_pts, g_last_order);
   SyncServerState();

   // 5. Optional Recovery (Hedge Exit/Reduce -> Grid Add -> Hedge Open)
   double gap_pts = 0.0;
   if(spec.point > 0.0)
   {
      const double prev_c = iClose(_Symbol, InpEntryTF, 1);
      const double cur_o  = iOpen(_Symbol, InpEntryTF, 0);
      if(prev_c > 0.0 && cur_o > 0.0)
         gap_pts = MathAbs(cur_o - prev_c) / spec.point;
   }

   const bool strong_opposing = (g_basket_sum.is_active &&
                                 ((g_basket_sum.primary_direction == DIR_BUY  && regime == REGIME_BEAR_TREND) ||
                                  (g_basket_sum.primary_direction == DIR_SELL && regime == REGIME_BULL_TREND)));
   const bool entries_ok = (g_system.IsNewEntriesAllowed() && !g_risk.IsSafeMode());

   RecoveryDecision rec = g_recovery.Evaluate(spec, profile, g_basket_sum, cfg.trading_mode,
                                              entries_ok, (g_system.IsSafeMode() || g_risk.IsSafeMode()),
                                              g_risk.GetDDBand(), regime, strong_opposing,
                                              bid, ask, atr_pts, gap_pts,
                                              quote_age, cfg.max_quote_age_sec,
                                              free_margin, margin_level);

   if(rec.action == REC_ACTION_HEDGE_CLOSE || rec.action == REC_ACTION_HEDGE_REDUCE)
   {
      if(cfg.trading_mode != MODE_SCAN_ONLY)
      {
         RiskGateResult rg_red;
         const double ref_p = (rec.direction == DIR_BUY) ? bid : ask;
         if(g_risk.ValidateRiskReduction(rec.direction, ref_p, rec.volume, cfg, spec, profile,
                                         ai_info, g_pos_sum, regime, spread_pts, quote_age, rg_red))
         {
            if(ExecuteHedgeExitOrReduce(rec, spec, rec.volume))
               SyncServerState();
         }
      }
   }
   else if(rec.action == REC_ACTION_GRID_ADD && entry_bar_time != g_last_grid_bar_time)
   {
      RiskGateResult rg_grid;
      const double entry_p = (rec.direction == DIR_BUY) ? ask : bid;
      const double sl_dist = (atr_pts > 0.0 && spec.point > 0.0) ? (atr_pts * profile.default_sl_atr_mult * spec.point) : 0.0;
      const double sl_p    = (sl_dist > 0.0) ? ((rec.direction == DIR_BUY) ? entry_p - sl_dist : entry_p + sl_dist) : 0.0;

      g_risk.ValidateGridAdd(rec.direction, entry_p, sl_p, rec.volume, cfg, spec, profile,
                             ai_info, g_pos_sum, regime, spread_pts, quote_age, rg_grid);
      g_recovery.ApplyRiskGate(rec, rg_grid);

      if(rec.action == REC_ACTION_GRID_ADD && rec.risk_gate_passed && cfg.trading_mode != MODE_SCAN_ONLY)
      {
         if(g_exec.OpenPosition(rec.direction, rec.volume, sl_p, 0.0, spec, "OB_GRID_ADD", g_risk, g_last_order))
         {
            g_last_grid_bar_time = entry_bar_time;
            SyncServerState();
         }
      }
   }
   else if(rec.action == REC_ACTION_HEDGE_OPEN)
   {
      RiskGateResult rg_hedge;
      const double entry_p = (rec.direction == DIR_BUY) ? ask : bid;

      g_risk.ValidateHedgeAdd(rec.direction, entry_p, 0.0, rec.volume, cfg, spec, profile,
                              ai_info, g_pos_sum, regime, spread_pts, quote_age, rg_hedge);
      g_recovery.ApplyRiskGate(rec, rg_hedge);

      if(rec.action == REC_ACTION_HEDGE_OPEN && rec.risk_gate_passed && cfg.trading_mode != MODE_SCAN_ONLY)
      {
         if(g_exec.OpenPosition(rec.direction, rec.volume, 0.0, 0.0, spec, "OB_HEDGE_OPEN", g_risk, g_last_order))
            SyncServerState();
      }
   }

   // 6. New Entry Execution (Strict RiskGate + One Entry per Bar + No Pending Dups)
   if(entries_ok &&
      g_last_signal.is_valid &&
      g_last_signal.direction != DIR_NONE &&
      g_last_signal.bar_time > 0 &&
      g_last_signal.bar_time != g_last_traded_bar_time &&
      g_pos.CountPendingOrders(cfg.magic_number) == 0)
   {
      string val_err = "";
      if(CValidator::ValidateSignal(g_last_signal, spec, val_err))
      {
         RiskGateResult rg_entry;
         if(g_risk.ValidateNewEntry(g_last_signal, cfg, spec, profile, ai_info,
                                    g_pos_sum, spread_pts, quote_age, rg_entry))
         {
            if(rg_entry.passed && rg_entry.allowed_volume > 0.0)
            {
               const string cmt = "OB_" + g_last_signal.strategy_name;
               if(g_exec.OpenPosition(g_last_signal.direction, rg_entry.allowed_volume,
                                      g_last_signal.stop_loss, g_last_signal.take_profit,
                                      spec, cmt, g_risk, g_last_order))
               {
                  g_last_traded_bar_time = g_last_signal.bar_time;
                  g_logger.Info("EXEC", "ENTRY_OPEN",
                                StringFormat("%s vol=%.2f ticket=%I64u",
                                             DirectionToString(g_last_signal.direction),
                                             g_last_order.filled_volume,
                                             g_last_order.order_ticket));
                  SyncServerState();
               }
               else
               {
                  g_logger.Error("EXEC", "ENTRY_FAIL",
                                 StringFormat("%s (%d)", g_last_order.retcode_desc, g_last_order.last_error));
               }
            }
         }
      }
   }

   g_perf.EndCycle();
   UpdateDashboard(false);
}

//+------------------------------------------------------------------+
//| Expert Initialization                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   g_pos_sum.Reset();
   g_basket_sum.Reset();
   g_last_signal.Reset();
   g_last_order.Reset();
   g_last_traded_bar_time = 0;
   g_last_grid_bar_time   = 0;

   const SystemInputConfig raw_cfg = BuildRawConfig();
   g_system.Init(raw_cfg);
   const SystemInputConfig cfg = g_system.GetConfig();

   g_logger.Init(_Symbol, cfg.magic_number, LOG_INFO, InpEnableFileLog);
   g_perf.Init(16, 250, 768);

   if(!g_identity.Init(_Symbol, cfg.magic_number, 60))
   {
      g_system.TriggerSafeMode(SAFE_MAGIC_CONFLICT, "Duplicate account+symbol+Magic instance");
      g_risk.SetMagicConflict(true);
      g_logger.Critical("CORE", "MAGIC_CONFLICT",
                        StringFormat("Duplicate instance on %s magic=%I64d", _Symbol, cfg.magic_number));
   }

   if(!g_spec.Refresh())
   {
      g_system.TriggerSafeMode(SAFE_MISSING_SPEC, "Failed to read MT5 SymbolSpec");
      g_logger.Error("CORE", "SPEC_FAIL", "SymbolSpec refresh failed");
   }
   g_profile.BuildProfile(g_spec, cfg.max_spread_points);

   g_state.Init(_Symbol, cfg.magic_number);
   g_risk.Init(cfg);
   g_exec.Init(cfg.magic_number, InpExecutionRetries, InpSlippagePoints);

   ExitConfig exit_cfg;
   exit_cfg.Reset();
   g_exit.Configure(exit_cfg);

   g_recovery.Init(cfg, g_profile.GetProfile());

   if(!g_ai.Init(InpEntryTF, cfg.onnx_required))
   {
      g_logger.Warn("AI", "ONNX_UNAVAILABLE", g_ai.GetStatusInfo().last_error);
   }

   if(!g_signal.Init(InpRegimeTF, InpEntryTF, 2))
   {
      g_logger.Error("STRATEGY", "INIT_FAIL", "SignalCoordinator indicator init failed");
   }

   SyncServerState();

   if(InpShowDashboard)
      g_dashboard.Init(ChartID(), cfg.magic_number);

   EventSetTimer(1);
   RunCycle(true);
   UpdateDashboard(true);

   g_logger.Info("SYSTEM", "INIT",
                 StringFormat("v%s Mode=%s Magic=%I64d ONNXReq=%s",
                              OB_MAAT_VERSION,
                              TradingModeToString(cfg.trading_mode),
                              cfg.magic_number,
                              cfg.onnx_required ? "true" : "false"));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert Deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   g_dashboard.Deinit();
   g_signal.Deinit();
   g_ai.Deinit();
   g_identity.Release();
   g_logger.Info("SYSTEM", "DEINIT", StringFormat("Reason=%d", reason));
   g_logger.Deinit();
}

//+------------------------------------------------------------------+
//| Expert Tick Handler                                              |
//+------------------------------------------------------------------+
void OnTick()
{
   RunCycle(false);
}

//+------------------------------------------------------------------+
//| Expert Timer Handler (1 Hz)                                      |
//+------------------------------------------------------------------+
void OnTimer()
{
   g_identity.Heartbeat();
   g_state.UpdateEquityAndRollover();
   SyncServerState();
   UpdateDashboard(false);
}

//+------------------------------------------------------------------+
//| Chart Event Handler (Interactive Dashboard Controls)             |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(!InpShowDashboard)
      return;

   const ENUM_UI_COMMAND cmd = g_dashboard.OnChartEvent(id, lparam, dparam, sparam);
   if(cmd == UI_CMD_NONE)
      return;

   switch(cmd)
   {
      case UI_CMD_TOGGLE_NEW_ENTRIES:
      {
         const bool next = !g_system.GetConfig().allow_new_entries;
         g_system.SetAllowNewEntries(next);
         g_logger.Info("UI", "TOGGLE_ENTRIES", next ? "ENABLED" : "DISABLED");
         break;
      }
      case UI_CMD_TOGGLE_SAFE_MODE:
      {
         const bool next = !g_risk.IsSafeMode();
         g_risk.SetManualSafeMode(next);
         if(next)
            g_system.TriggerSafeMode(SAFE_MANUAL, "UI Safe Mode toggle");
         else
            g_system.ClearSafeMode(false);
         g_logger.Info("UI", "TOGGLE_SAFE_MODE", next ? "ENGAGED" : "CLEARED");
         break;
      }
      case UI_CMD_EMERGENCY_STOP:
      {
         g_system.SetEmergencyStop(true);
         g_risk.SetManualSafeMode(true);
         g_logger.Critical("UI", "EMERGENCY_STOP", "Emergency Stop engaged via Dashboard");
         break;
      }
      case UI_CMD_TOGGLE_GRID:
      {
         const bool next = !g_recovery.IsGridEnabled();
         g_recovery.SetGridEnabled(next);
         g_system.SetUseGrid(next);
         g_logger.Info("UI", "TOGGLE_GRID", next ? "ON" : "OFF");
         break;
      }
      case UI_CMD_TOGGLE_HEDGE:
      {
         const bool next = !g_recovery.IsHedgeEnabled();
         g_recovery.SetHedgeEnabled(next);
         g_system.SetUseHedge(next);
         g_logger.Info("UI", "TOGGLE_HEDGE", next ? "ON" : "OFF");
         break;
      }
      case UI_CMD_RESET_DAILY_STATS:
      {
         g_state.ResetDailyStats();
         g_risk.ResetDailyStats();
         g_logger.Info("UI", "RESET_DAILY_STATS", "Daily stats reset confirmed");
         break;
      }
      case UI_CMD_TOGGLE_COLLAPSE:
      default:
         break;
   }

   UpdateDashboard(true);
}

//+------------------------------------------------------------------+
//| Trade Transaction Handler (Server-Truth Sync)                    |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.symbol != "" && trans.symbol != _Symbol)
      return;

   if(trans.type == TRADE_TRANSACTION_DEAL_ADD ||
      trans.type == TRADE_TRANSACTION_POSITION ||
      trans.type == TRADE_TRANSACTION_ORDER_DELETE)
   {
      SyncServerState();
      UpdateDashboard(true);
   }
}
//+------------------------------------------------------------------+
