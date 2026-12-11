# OmniBrainEA v1.6.0 — Phase 0 Comprehensive Audit Report

**Audit Date:** `2026-12-10T20:04+07:00`  
**Baseline Commit:** `f423868` (`main`) → **Development Branch:** `v2.0-dev`  
**Scope:** Full read-only architecture, execution, risk, AI/ML, strategy, and QA/performance audit of `OmniBrain_MAAT.mq5` (`v1.6.0`), `OmniBrain_BTC.mq5` (`v1.0.0`), `Include/` (35 headers), `Training/`, `Models/`, `Config/`, and `Tests/`.

---

## 1. Executive Summary

OmniBrainEA (`v1.6.0`) has a well-structured modular architecture (`Include/` bundled into self-contained `.mq5` EAs via `Training/bundle_mq5.py` and `Training/make_asset_ea.py`) with strong foundational invariants (1 chart = 1 symbol = 1 magic, deterministic `RiskGate`, advisory-only AI, no martingale).

However, the Phase 0 multi-agent audit uncovered **10 Critical Defects** (plus 16 High/Medium/Low defects) that prevent safe live deployment and explain zero-order/starvation behavior, state loss on restart, unprotected hedges, AI training-serving skew, and VPS resource bloat:

| Domain | Critical Defects | Key Findings |
| :--- | :---: | :--- |
| **Risk Management** | **#1, #2** | Drawdown state & emergency locks reset in memory on every restart/reboot (`CDrawdownControl::Init()`); hedges open with `sl = 0.0` and bypass `MAX_OPEN_RISK_EXCEEDED`. |
| **Core & Execution** | **#3, #4** | `SendWithRetries()` blindly retries `TRADE_RETCODE_TIMEOUT`/`CONNECTION` causing up to 4x duplicate orders; `SPREAD_MODE_AUTO_HIST` is clamped by `MathMin(50.0, auto_max_spread)`. |
| **Quant Strategy** | **#5** | `ConsiderCandidate()` multiplies scores by `weight_*` before the `65.0` threshold, `CMTFAnalyzer` hard-blocks on `<55` D1/H4 bars, and `-12.0` conflict penalty starves entries. |
| **AI / Machine Learning** | **#6, #7, #9** | 60/20/20 split has zero purge/embargo gap & circular `y_reg` target; `y_dir` ignores intrabar SL/TP & spread/slippage; `CAIManager::Init()` passes `expected_sha256=""` bypassing `manifest.json`, plus BB `ddof` & spread feature skew. |
| **QA & Performance** | **#8, #10** | `Tests/QA_Report.md` is stuck at `v1.0.0`, `OmniBrain_MAAT.ex5` is stale `v1.4.0`, and MQL5 tests are `NOT RUN`; 36 redundant indicator handles per chart (`m_max_handles=16` unwired) + unthrottled `MEM_HIGH` log flushes threaten 1 GB RAM VPS. |

---

## 2. Local Build & Test Environment

Verified on Windows by `qa-perf`:
- **MQL5 Compiler:** `C:\Program Files\MetaTrader 5\MetaEditor64.exe` (and `terminal64.exe` available)
- **Python Environment:** `Python 3.11.9` with `numpy 2.4.6`, `pandas 3.1.2`, `scikit-learn 1.9.1`, `onnx 1.23.2`, `onnxruntime 1.32.0`, `skl2onnx 1.20.0`

---

## 3. Domain-by-Domain Audit Summary

### 3.1 MQL5 Core & Execution (`mql5-exec`)
- **Duplicate Order Risk (Critical #3):** `Include/Execution/Execution.mqh` (`IsRetryableRetcode`, `SendWithRetries`) retries `TRADE_RETCODE_TIMEOUT` and `TRADE_RETCODE_CONNECTION` up to 3 times without idempotency tags or server-state reconciliation.
- **Spread Filter Ceiling Bug (Critical #4):** `SystemInputConfig` omits `spread_mode`; `CRiskGate::Evaluate` and `CRiskManager::UpdateHealth` apply `MathMin(cfg.max_spread_points, profile.max_spread_points)`, capping `SPREAD_MODE_AUTO_HIST` at `50.0` points and blocking BTC/XAU/US30.
- **Other Execution Gaps:** Non-power-of-10 `volume_step` rounding bug (`0.25 -> 0.3`), `TRADE_RETCODE_DONE_PARTIAL` treated as full fill in `ExecuteHedgeExitOrReduce()`, stale SL/TP stops-level after retry price refresh, missing execution quality telemetry (slippage/latency), and `commission = 0.0` in `CPositionTracker::Sync()`.

### 3.2 Risk Management (`risk-eng`)
- **Drawdown State Reset (Critical #1):** `CDrawdownControl::Init()` resets peak equity, daily start equity, and `emergency_triggered` in memory. `CStateManager` (`Include/Core/State.mqh`) is never wired into `CDrawdownControl`, lacks `daily_peak_equity` and lock persistence, uses `TimeCurrent()`, and never calls `GlobalVariablesFlush()` or atomic disk backup.
- **Unprotected Hedge & Zero Open Risk (Critical #2):** `RunCycle()` opens hedges with `stop_loss = 0.0`. `CRiskGate::Evaluate()` only enforces SL on `EXP_OP_NEW_ENTRY`, and `CPositionTracker::CalcPositionRiskMoney()` returns `0.0` when `sl <= 0.0`, bypassing `MAX_OPEN_RISK_EXCEEDED`.
- **Other Risk Gaps:** No account-level gross/net/correlation exposure caps across charts/magics; hardcoded margin/exposure limits in `CRiskManager::Init()`; split-brain Safe Mode between `CSystemManager` and `CRiskManager` with no hysteresis; `Grid.mqh` unvalidated profile spread bug; `Basket.mqh` primary direction flip under 1.0x hedge.

### 3.3 AI / Machine Learning (`ai-ml`)
- **Data Leakage & Circularity (Critical #6):** `Training/train_onnx.py` splits 60/20/20 without purge/embargo (`horizon=6` leaks future bars across boundaries); `y_reg` is a deterministic function of 3 contemporaneous features; `merge_asof` assumes sorted `df`.
- **Unrealistic Labels (Critical #7):** `y_dir` uses raw `close.shift(-horizon)` return vs `±0.75 ATR`, ignoring intrabar `high`/`low` SL hits, spread, slippage, and commission. `recovery_32` ONNX model is defined in `manifest.json` but missing.
- **Manifest/SHA-256 Bypass & Feature Skew (Critical #9):** `CAIManager::Init()` passes `expected_sha256=""` to `CONNXModelRunner::Init()`, skipping SHA-256 verification. Python uses `ddof=1` for Bollinger Band std vs MQL5 `iBands` `ddof=0` (~2.6% skew), and `Features.mqh` uses live `SYMBOL_SPREAD` vs historical `rates.spread`. `calibration_BTCUSDm.json` is missing and `OmniBrain_BTC.mq5` `#property tester_file` omits per-symbol models.
- **Other AI Gaps:** No walk-forward CV or hard deployment quality gate when `cal_acc < baseline_acc`; no runtime drift/staleness detection; `ModelTrainer.mqh` hardcodes `PERIOD_M5` regardless of `InpEntryTF`.

### 3.4 Quant Strategy (`quant-strat`)
- **Filter Stacking & Order Starvation (Critical #5):** `CSignalCoordinator::ConsiderCandidate()` multiplies raw scores by `profile.weight_*` (`0.65–1.25`) before checking the `65.0` candidate threshold, permanently disqualifying MR on XAU/US30 and starving Trend/Breakout on USOIL/BTC. `CMTFAnalyzer::Evaluate()` hard-blocks all signals if D1/H4 have `<55` bars, and `-12.0` conflict penalty penalizes MR vs Breakout.
- **Other Strategy Gaps:** `MeanReversion` TP at `bb_mid` vs ATR-SL cannot meet `expected_r >= 1.8–2.0`; `RegimeEngine` AI tie-breaker ignores `prob_margin` and produces negative ADX penalty in `Trend`; zero block-reason logging in `RunCycle()`; `HIGH_VOLATILITY` regime gap and static TP in `Exit.mqh`.

### 3.5 QA, Build & VPS Performance (`qa-perf`)
- **Stale QA & Binaries (Critical #8):** `Tests/QA_Report.md` is at `v1.0.0`, `OmniBrain_MAAT.ex5` is `v1.4.0`, `OmniBrain_BTC.ex5` is missing, and all 4 unit test scripts have `NOT RUN` status with no coverage for `v1.1.0–v1.6.0` features.
- **VPS 1 GB RAM Resource Risks (Critical #10):** 36 redundant indicator handles created per chart vs `m_max_handles=16` (with `RegisterHandle()`/`UnregisterHandle()` never called); `MEM_HIGH` flushes log files every tick without shedding UI/training work; synchronous `ExportRatesCSV()` on UI thread; unconditional 1 Hz `SyncServerState()` and duplicate `ChartRedraw()`.

---

## 4. Recommended v2.0 Remediation Order

1. **Phase 1 — Core, Risk & Execution Safety (Critical #1, #2, #3, #4 + Risk/Exec Highs):**
   - Implement persistent atomic state (`CStateManager` + `CDrawdownControl` + Safe Mode hysteresis + account-level exposure).
   - Enforce pre-trade SL and open-risk accounting on all hedges/grids.
   - Implement idempotent order submission + server-state reconciliation on `TIMEOUT`/`CONNECTION` + fix `SPREAD_MODE_AUTO_HIST` + `volume_step` + partial fills.
2. **Phase 2 — Shared Handles, Strategy Unblocking & Telemetry (Critical #5, #10 + Strat/Perf Highs):**
   - Add shared indicator handle cache (`m_max_handles` enforcement + memory shedding).
   - Fix `ConsiderCandidate()` weight/threshold ordering, MTF short-history fallback, MR R:R, and structured block-reason logging.
3. **Phase 3 — AI Pipeline Integrity (Critical #6, #7, #9 + AI Highs):**
   - Implement purged walk-forward validation, Triple-Barrier cost-aware labeling, non-circular regime target, `ddof=0`/spread feature parity, `manifest.json` SHA-256 enforcement in MQL5, and `calibration_BTCUSDm.json`.
4. **Phase 4 — Re-Bundling, Compilation, Testing & VPS Benchmark (Critical #8, #10):**
   - Run `bundle_mq5.py` and `make_asset_ea.py`, compile all EAs and `Tests/*.mq5` with `MetaEditor64.exe`, execute automated MQL5 + Python tests and VPS resource benchmark, and regenerate `Tests/QA_Report.md`.

---
*See [DEFECT_REGISTER.md](file:///d:/Antigravity/Omnibrain/OmniBrainEA/docs/DEFECT_REGISTER.md) for the complete line-level defect tracking table.*

---

## 5. V2.0 AI Architecture Mandate Update (`2026-12-11T13:55+07:00`)

Following `v2.0.0-rc2` (`6ac1a6a`), a new architectural mandate is active for V2.0:
- **Offline Model Training + Native MQL5 Inference:** Production EAs must have **NO ONNX Runtime dependency** (`OnnxCreate`/`OnnxRun` removed) and **NO Python service dependency** at runtime.
- **Defect #9 (`DEF-009`) Re-Opened for Native MQL5 Parity:** Beyond `manifest.json` SHA-256 enforcement and `ddof=0` / spread feature parity, `DEF-009` now governs:
  1. Central Feature Contract (`docs/MODEL_FEATURE_CONTRACT.md`) with exact 24-feature parity between Python and MQL5.
  2. Native MQL5 exported model format & interpreter (`docs/AI_DEPLOYMENT_ADR.md`), eliminating `OnnxCreate` memory overhead (e.g., `2.42 MB` `US30m` ONNX binary) on 1 GB RAM Windows Server 2016 VPS.
  3. End-to-end Python-vs-MQL5 **prediction parity** verification, schema-version enforcement, and deterministic Safe Mode / `STATUS_NOT_AVAILABLE` fallback on corrupt/mismatched artifacts.
