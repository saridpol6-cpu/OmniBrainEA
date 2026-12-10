# OmniBrainEA v1.6.0 — Defect Register

**Baseline:** `f423868` (`main`) | **Target Branch:** `v2.0-dev` | **Audit Date:** `2026-12-10T20:04+07:00`  
**Note:** `OmniBrain_MAAT.mq5` and `OmniBrain_BTC.mq5` are single-file bundles of `Include/**/*.mqh`. Fixing defects in `Include/` and re-running `Training/bundle_mq5.py` + `Training/make_asset_ea.py` resolves both EAs.

---

## 1. Critical Defects (#1 – #10)

| ID | Domain | Severity | Title | Primary File(s) & Function(s) | Line(s) | Owner | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **DEF-001** | Risk | **CRITICAL** | Drawdown protection & emergency locks reset after EA/terminal restart or VPS reboot | `Include/Risk/Drawdown.mqh` `CDrawdownControl::Init()`, `Update()`; `Include/Core/State.mqh` `CStateManager::Init()`, `PersistState()`, `GetServerDayYYYYMMDD()`; `OmniBrain_MAAT.mq5` `OnInit()` | `Drawdown.mqh` L69-88, L117-191; `State.mqh` L28-42, L60-98; `MAAT` L12041-12042; `BTC` L12049-12050 | `risk-eng` | FIXED (v2.0-dev) |
| **DEF-002** | Risk | **CRITICAL** | Hedge opens with `stop_loss = 0.0` and is excluded from `MAX_OPEN_RISK_EXCEEDED` | `OmniBrain_MAAT.mq5` `RunCycle()`; `Include/Risk/RiskGate.mqh` `CRiskGate::Evaluate()`; `Include/Risk/Exposure.mqh` `CheckNewExposure()`; `Include/Execution/Position.mqh` `CalcPositionRiskMoney()` | `MAAT` L11945-11959; `BTC` L11953-11967; `RiskGate.mqh` L184-230; `Exposure.mqh` L127-136; `Position.mqh` L64-84 | `risk-eng` | FIXED (v2.0-dev) |
| **DEF-003** | Execution | **CRITICAL** | Execution retry creates duplicate orders on `TIMEOUT` / `CONNECTION` | `Include/Execution/Execution.mqh` `IsRetryableRetcode()`, `SendWithRetries()` | `Execution.mqh` L53-67, L69-135 | `mql5-exec` | FIXED (v2.0-dev) |
| **DEF-004** | Execution | **CRITICAL** | Spread filter clamps `SPREAD_MODE_AUTO_HIST` with manual `InpMaxSpreadPoints` (`50.0`) | `Include/Core/Contracts.mqh` `SystemInputConfig`; `Include/Risk/RiskGate.mqh` `Evaluate()`; `Include/Risk/RiskManager.mqh` `UpdateHealth()`; `OmniBrain_MAAT.mq5` `BuildRawConfig()` | `Contracts.mqh` L575-611; `RiskGate.mqh` L156-161; `RiskManager.mqh` L171-177; `MAAT`/`BTC` L11652-11666 | `mql5-exec` | FIXED (v2.0-dev) |
| **DEF-005** | Strategy | **CRITICAL** | MTF + `weight_*` + confidence + `-12.0` conflict stacking starves all orders | `Include/Strategy/Signal.mqh` `ConsiderCandidate()`, `Evaluate()`; `Include/Strategy/MTF.mqh` `EvaluateOne()`, `Evaluate()`; `Include/Core/AssetProfile.mqh` `BuildProfile()` | `Signal.mqh` L44-56, L156-267; `MTF.mqh` L136-146, L175-180, L236-281; `AssetProfile.mqh` L435-518 | `quant-strat` | FIXED (v2.0-dev) |
| **DEF-006** | AI/ML | **CRITICAL** | Data leakage at split boundaries (no purge/embargo) & circular `y_reg` target | `Training/train_onnx.py` `train_and_evaluate()`, `run_training()`, `build_market_24_features()` | `train_onnx.py` L233-241, L265, L306-313, L407-420 | `ai-ml` | FIXED (v2.0-dev) |
| **DEF-007** | AI/ML | **CRITICAL** | Direction labels ignore intrabar SL/TP (Triple Barrier) & spread/slippage/commission | `Training/train_onnx.py` `run_training()`; `Models/manifest.json` | `train_onnx.py` L407-410; `manifest.json` L237-261 | `ai-ml` | FIXED (v2.0-dev) |
| **DEF-008** | QA | **CRITICAL** | `Tests/QA_Report.md` stuck at `v1.0.0`, `OmniBrain_MAAT.ex5` stale `v1.4.0`, tests `NOT RUN` | `Tests/QA_Report.md`, `README.md`, `Tests/Test_*.mq5` | `QA_Report.md` L1-61; `README.md` L11-14, L34 | `qa-perf` | FIXED (v2.0-dev) |
| **DEF-009** | AI/ML | **CRITICAL** | `CAIManager` bypasses `manifest.json` SHA-256 check; BB `ddof` & spread feature skew; missing `calibration_BTCUSDm.json` | `Include/AI/Recovery.mqh` `Init()`, `ReloadModels()`; `Include/AI/ONNX.mqh` `Init()`; `Include/AI/Features.mqh` `ExtractMarketFeatures()`; `Training/train_onnx.py` `build_market_24_features()`; `Models/manifest.json`; `OmniBrain_BTC.mq5` | `Recovery.mqh` L210-213, L238-247; `ONNX.mqh` L252-262; `Features.mqh` L187-189, L217-218, L239-245; `train_onnx.py` L228, L263; `manifest.json` L6, L237-276; `BTC` L27-30 | `ai-ml` | FIXED (v2.0-dev) |
| **DEF-010** | Perf/VPS | **CRITICAL** | 36 redundant indicator handles per chart (`m_max_handles=16` unwired) & missing 1 GB VPS benchmark | `Include/AI/Features.mqh`, `Include/Strategy/{Regime,Trend,MeanReversion,Breakout,Structure,MTF}.mqh`, `Include/Diagnostics/Performance.mqh`, `OmniBrain_MAAT.mq5` `OnInit()` | `Features.mqh` L112-122; `Regime.mqh` L157-160; `Trend.mqh` L54-56; `MeanReversion.mqh` L52-53; `Breakout.mqh` L45; `Structure.mqh` L45; `MTF.mqh` L216-218; `Performance.mqh` L79-88; `MAAT` L12022 | `qa-perf` | FIXED (v2.0-dev) |

---

## 2. Secondary Defects (High / Medium / Low)

### 2.1 Execution (`mql5-exec`)
| ID | Severity | Title | File(s) & Function(s) | Line(s) | Root Cause / Proposed Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **EXEC-03** | **HIGH** | Volume normalization fails for non-power-of-10 `volume_step` (e.g. `0.25`) | `Include/Execution/Execution.mqh` `NormalizeVolume()`; `Include/Risk/RiskGate.mqh` `NormalizeVolumeFloor()` | `Execution.mqh` L49; `RiskGate.mqh` L43 | `MathCeil(-MathLog10(0.25))` yields 1 decimal (`0.25 -> 0.3`). Fix: use step decimal precision up to 8 digits (`NormalizeDouble(vol, 8)`). | FIXED (v2.0-dev) |
| **EXEC-04** | **HIGH** | Partial fill (`TRADE_RETCODE_DONE_PARTIAL`) treated as full fill | `Include/Execution/Execution.mqh` `SendWithRetries()`; `OmniBrain_MAAT.mq5` `ExecuteHedgeExitOrReduce()` | `Execution.mqh` L122-126; `MAAT` L11701-11707 | Subtracts `tp.volume` instead of `g_last_order.filled_volume`. Fix: track `is_partial` and subtract `filled_volume`. | FIXED (v2.0-dev) |
| **EXEC-05** | **MEDIUM** | Stale SL/TP stops-level on retry & missing `stops_level` check on Grid SL | `Include/Execution/Execution.mqh` `SendWithRetries()`, `OpenPosition()`; `OmniBrain_MAAT.mq5` `RunCycle()` | `Execution.mqh` L89-97, L219-227; `MAAT` L11927-11938 | Price refreshed on retry without re-validating SL/TP against `stops_level`/`freeze_level`. | FIXED (v2.0-dev) |
| **EXEC-06** | **MEDIUM** | No execution quality monitoring (slippage, latency, reject/fill stats) | `Include/Core/Contracts.mqh` `OrderResultInfo`; `Include/Execution/Execution.mqh` `SendWithRetries()` | `Contracts.mqh` L499-533; `Execution.mqh` L111-126 | Record `exec_ms`, signed slippage points, and rolling fill/reject counters. | FIXED (v2.0-dev) |
| **EXEC-07** | **MEDIUM** | Position commission hardcoded to `0.0` & unfiltered `OnTradeTransaction` | `Include/Execution/Position.mqh` `Sync()`; `OmniBrain_MAAT.mq5` `OnTradeTransaction()` | `Position.mqh` L159; `MAAT` L12229-12243 | Aggregate `DEAL_COMMISSION` in `Sync()` and filter `OnTradeTransaction` by `m_magic`. | FIXED (v2.0-dev) |

### 2.2 Risk Management (`risk-eng`)
| ID | Severity | Title | File(s) & Function(s) | Line(s) | Root Cause / Proposed Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **RISK-003** | **HIGH** | No account-level gross/net/correlation exposure caps | `Include/Risk/Exposure.mqh` `CheckNewExposure()`; `Include/Execution/Position.mqh` `Sync()` | `Exposure.mqh` L91-140; `Position.mqh` L131-145 | Scans only `_Symbol + m_magic`. Add account-wide symbol/currency-group exposure scan in `CRiskGate`. | FIXED (v2.0-dev) |
| **RISK-004** | **HIGH** | Exposure & margin thresholds hardcoded in `CRiskManager::Init()` | `Include/Risk/RiskManager.mqh` `Init()` | `RiskManager.mqh` L51-52 | Hardcodes `(200.0, 120.0, 0.10)` and `(6, 5.0, 3.0, 5.0)`. Expose via config/profile and wire in `OnInit()`. | FIXED (v2.0-dev) |
| **RISK-005** | **HIGH** | Split-brain Safe Mode, no hysteresis, volatile error counter | `Include/Risk/RiskManager.mqh` `UpdateHealth()`; `Include/Core/System.mqh`; `OmniBrain_MAAT.mq5` `RunCycle()` | `RiskManager.mqh` L128-186; `System.mqh` L11-180; `MAAT` L11828-11847 | Unify Safe Mode, add cooldown hysteresis for transient triggers, persist latched Safe Mode & errors. | FIXED (v2.0-dev) |
| **RISK-006** | **MEDIUM** | `Grid.mqh` missing `profile.validated` guard & uses `TimeCurrent()` | `Include/Recovery/Grid.mqh` `Evaluate()` | `Grid.mqh` L434-435, L505 | Guard `profile.validated && profile.max_spread_points > 0.0` and use `TimeTradeServer()`. | FIXED (v2.0-dev) |
| **RISK-007** | **MEDIUM** | Basket `primary_direction` flips under 1.0x hedge / partial close | `Include/Execution/Basket.mqh` `Update()`; `Include/Recovery/Hedge.mqh` `Evaluate()` | `Basket.mqh` L66-79; `Hedge.mqh` L447-469 | Determine primary vs hedge leg by oldest open time / `OB_HEDGE_OPEN` comment. | FIXED (v2.0-dev) |
| **RISK-008** | **LOW** | Dead/duplicate code in `CStateManager::ReconcileWithServer()` | `Include/Core/State.mqh` `ReconcileWithServer()` | `State.mqh` L157-258 | Unused in EAs and omits `open_risk_money`. Remove or delegate. | FIXED (v2.0-dev) |

### 2.3 AI / Machine Learning (`ai-ml`)
| ID | Severity | Title | File(s) & Function(s) | Line(s) | Root Cause / Proposed Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **AI-010** | **HIGH** | No walk-forward validation & no deployment quality gate | `Training/train_onnx.py` `train_and_evaluate()` | `train_onnx.py` L306-365 | Static 60/20/20 split; only warns when `cal_acc < baseline_acc`. Add purged walk-forward CV & hard-fail export gate. | FIXED (v2.0-dev) |
| **AI-011** | **MEDIUM** | Zero drift/staleness detection & uncalibrated regime head | `Include/AI/Regime.mqh`, `Include/AI/Recovery.mqh`, `Training/train_onnx.py` | `Regime.mqh` L15-148; `Recovery.mqh` L200-318; `train_onnx.py` L119-124, L459 | Add rolling feature clipping/confidence drift & staleness tracking; apply or remove `reg_temperature`. | FIXED (v2.0-dev) |
| **AI-012** | **MEDIUM** | `ModelTrainer` hardcodes `PERIOD_M5` regardless of `InpEntryTF` | `Include/AI/ModelTrainer.mqh` `StartTraining()`, `ExportRatesCSV()` | `ModelTrainer.mqh` L131, L299 | Pass `InpEntryTF` into `CModelTrainer::Configure()`. | FIXED (v2.0-dev) |

### 2.4 Quant Strategy (`quant-strat`)
| ID | Severity | Title | File(s) & Function(s) | Line(s) | Root Cause / Proposed Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **QS-02** | **HIGH** | `MeanReversion` TP at `bb_mid` vs ATR-SL rarely meets `min_expected_r` | `Include/Strategy/MeanReversion.mqh` `Evaluate()` | `MeanReversion.mqh` L122-194 | Adjust MR `min_expected_r` (`1.15-1.25`) or tighten swing SL / extend TP target. | FIXED (v2.0-dev) |
| **QS-03** | **MEDIUM** | `RegimeEngine` AI tie-breaker ignores `prob_margin` & causes negative ADX score in `Trend` | `Include/Strategy/Regime.mqh` `Evaluate()`; `Include/Strategy/Trend.mqh` `Evaluate()` | `Regime.mqh` L366-378; `Trend.mqh` L168, L211 | Check `ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN`; clamp `MathMax(0.0, adx - 22.0)`. | FIXED (v2.0-dev) |
| **QS-04** | **MEDIUM** | Silent block reason logging in strategies, `CONF_OBSERVE`, and `RunCycle()` | `Include/Strategy/Signal.mqh`, `OmniBrain_MAAT.mq5` `RunCycle()` | `Signal.mqh` L187-193, L258-263; `MAAT` L11872, L11970-11998 | Record per-strategy block reasons and log throttled `CValidator`/`RiskGate` block codes. | FIXED (v2.0-dev) |
| **QS-05** | **LOW-MED** | `HIGH_VOLATILITY` regime gap & static entry TP in `Exit.mqh` | `Include/Strategy/{Regime,Trend,Breakout}.mqh`; `Include/Execution/Exit.mqh` `ManageExits()` | `Exit.mqh` L214-322; `MAAT` L12045-12047 | Allow `Trend` in `HIGH_VOLATILITY` with vol-adjusted SL; wire configurable `ExitConfig` / partial TP. | FIXED (v2.0-dev) |

### 2.5 QA & Performance (`qa-perf`)
| ID | Severity | Title | File(s) & Function(s) | Line(s) | Root Cause / Proposed Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **PERF-10b** | **HIGH** | `IsMemoryHealthy()` failure takes no shedding action & causes `MEM_HIGH` log flush churn | `OmniBrain_MAAT.mq5` `RunCycle()`; `Include/Diagnostics/{Logger,Performance}.mqh` | `MAAT` L11879-11880; `Logger.mqh` L171-172; `Performance.mqh` L100-104 | Throttle `MEM_HIGH` warnings (60s), auto-shed UI/training, and check `IsChartObjectCountHealthy()`. | FIXED (v2.0-dev) |
| **PERF-10c** | **MEDIUM** | Synchronous large CSV export on UI thread (`OnChartEvent`) | `Include/AI/ModelTrainer.mqh` `ExportRatesCSV()`; `OmniBrain_MAAT.mq5` `OnChartEvent()` | `ModelTrainer.mqh` L131-182; `MAAT` L12201 | Cap/chunk CSV export and guard against low `TERMINAL_MEMORY_AVAILABLE`. | FIXED (v2.0-dev) |
| **PERF-10d** | **MEDIUM** | Unconditional 1 Hz `SyncServerState()` & redundant `ChartRedraw()` | `OmniBrain_MAAT.mq5` `OnTimer()`, `OnChartEvent()`; `Include/Interface/Dashboard.mqh` | `MAAT` L12111-12135, L12223; `Dashboard.mqh` L1009-1062 | Skip `HistorySelect` when 0 positions/orders & clean; deduplicate `ChartRedraw()`. | FIXED (v2.0-dev) |
