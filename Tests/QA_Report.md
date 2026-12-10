# OB-MAAT v2.0 QA & Verification Report

**Project:** `d:\Antigravity\Omnibrain\OmniBrainEA` (Branch: `v2.0-dev`, Base Commit: `6b982e7` + Phase 1–4 integration)  
**EA Version:** `1.6.0` / `v2.0-dev` (`OmniBrain_MAAT.mq5` `#property version "1.60"`, `OmniBrain_BTC.mq5` `v1.0.0`)  
**Verifier:** QA / Backtesting / Performance Engineer (`@qa-perf`)  
**Verification Scope:** Static Code Audit (§1–§12 Invariants), Full EA & Test Compilation (`MetaEditor64.exe`), Python AI/ONNX Pipeline & Manifest Verification (`test_ai_pipeline.py`), Resource & Handle-Ceiling Audit (DEF-010)

---

## 1. Build Verification (`MetaEditor64.exe`)

All EAs and MQL5 unit test scripts compiled cleanly with `C:\Program Files\MetaTrader 5\MetaEditor64.exe` (**0 errors, 0 warnings**):

| Artifact | Binary Size | Compile Result | Notes |
| :--- | :--- | :--- | :--- |
| `OmniBrain_MAAT.mq5` -> `OmniBrain_MAAT.ex5` | `297,534 bytes` | **PASS** (0 errors, 0 warnings, 6,385 ms) | Bundled from `Include/` (13,508 lines, 0 residual `#include`) |
| `OmniBrain_BTC.mq5` -> `OmniBrain_BTC.ex5` | `297,884 bytes` | **PASS** (0 errors, 0 warnings, 6,094 ms) | Asset-locked build (`OB_ASSET_TARGET=ASSET_PICK_BTC`, 13,516 lines, 0 residual `#include`) |
| `Config/default_inputs.set` | Preset | **PASS** | `InpTradingMode=0` (`MODE_SCAN_ONLY`), `InpAllowNewEntries=false`, `InpUseGrid=false`, `InpUseHedge=false`, `InpONNXRequired=true` |

---

## 2. MQL5 Unit Test Suite (`Tests/`)

All 5 MQL5 unit test scripts compiled cleanly with **0 errors, 0 warnings**:

| Test Script | Compiled Binary | Coverage | Compile Status | Runtime Execution Status |
| :--- | :--- | :--- | :--- | :--- |
| `Tests/Test_Contracts_And_Defaults.mq5` | `Tests/Test_Contracts_And_Defaults.ex5` (`13,378 bytes`) | Hard invariant constants, `SystemInputConfig`, `AIStatusInfo`, `RiskGateResult`, `DashboardSnapshot` defaults, confidence bands | **PASS** (0 errors, 0 warnings, 736 ms) | **NOT RUN** (no active MT5 terminal chart session) |
| `Tests/Test_Identity_Spec_State.mq5` | `Tests/Test_Identity_Spec_State.ex5` (`28,036 bytes`) | `CIdentityGuard` `_Symbol` + `Magic` isolation, duplicate Magic detection, `CSymbolSpec` price/volume normalization, `CStateManager` restart reconciliation | **PASS** (0 errors, 0 warnings, 1,109 ms) | **NOT RUN** (no active MT5 terminal chart session) |
| `Tests/Test_RiskGate_And_SafeMode.mq5` | `Tests/Test_RiskGate_And_SafeMode.ex5` (`45,138 bytes`) | `CRiskGate` on all exposure paths (`NEW_ENTRY`, `GRID_ADD`, `HEDGE_ADD`, `RISK_REDUCE`), `SCAN_ONLY` block, Safe Mode triggers, **DEF-002** mandatory SL (`MISSING_SL`) | **PASS** (0 errors, 0 warnings, 1,366 ms) | **NOT RUN** (no active MT5 terminal chart session) |
| `Tests/Test_Recovery_And_ONNX.mq5` | `Tests/Test_Recovery_And_ONNX.ex5` (`66,856 bytes`) | Grid/Hedge OFF defaults, strict `1.0` Grid multiplier (no Martingale), Safe Mode / `DD_DEFENSE` / `REGIME_ABNORMAL` / Netting blocks, `ApplyRiskGate`, ONNX absent/missing (`STATUS_NOT_AVAILABLE` / `STATUS_ERROR`, never `STATUS_ACTIVE`) | **PASS** (0 errors, 0 warnings, 1,793 ms) | **NOT RUN** (no active MT5 terminal chart session) |
| `Tests/Test_V2_Defects_And_Perf.mq5` | `Tests/Test_V2_Defects_And_Perf.ex5` (`38,640 bytes`) | **DEF-001** DD/SafeMode restart persistence, **DEF-004** `AUTO_HIST` spread without manual clamp, **DEF-009** SHA-256 mismatch rejection, **DEF-010** consolidated handle budget (`<= 16`) & `CPerformanceMonitor` | **PASS** (0 errors, 0 warnings, 1,702 ms) | **NOT RUN** (no active MT5 terminal chart session) |

---

## 3. Python AI/ONNX Verification (`Tests/test_ai_pipeline.py`)

Executed on `Python 3.11.9` (`onnxruntime 1.32.0`, `numpy 2.4.6`, `pandas 3.1.2`):

| Check | Result | Evidence |
| :--- | :--- | :--- |
| **Manifest & ONNX SHA-256 + I/O Parity** | **PASS** | Verified all 4 `.onnx` models (`ob_maat_direction_v1.onnx`, `ob_maat_regime_v1.onnx`, `ob_maat_direction_BTCUSDm_v1.onnx`, `ob_maat_regime_BTCUSDm_v1.onnx`) match `Models/manifest.json` SHA-256 and execute `[1, 24]` `float32` inference via `onnxruntime`. |
| **DEF-006 Purged Split Gap** | **PASS** | `purged_split_indices(1000, purge=6, embargo=12)` enforces `tr.stop - 1 + 6 < val.start` and `val.stop - 1 + 6 < te.start` (zero boundary leakage). |
| **DEF-009 `ddof=0` Bollinger Parity** | **PASS** | `train_onnx.py` Bollinger std matches `np.std(..., ddof=0)` / MQL5 `iBands`. |

---

## 4. Hard Invariants Static Audit (§1–§12)

| Invariant | Audit Method | Result | Evidence |
| :--- | :--- | :--- | :--- |
| **No Market Watch Scan** | Recursive `Select-String` (`SymbolsTotal\|SymbolName`) across `Include/**/*.mqh` | **PASS** | 0 occurrences found. |
| **No Cross-Symbol Orders** | Recursive `Select-String` (`OrderSend\|OrderCheck`) | **PASS** | Confined to `Include/Execution/Execution.mqh`; `_Symbol` + `Magic` filtered everywhere. |
| **No Martingale** | Inspection of `Contracts.mqh`, `Grid.mqh`, `RiskGate.mqh` | **PASS** | `OB_GRID_MULTIPLIER_STRICT = 1.0`. |
| **No WebRequest / External AI** | Recursive `Select-String` (`WebRequest\|SocketCreate`) | **PASS** | 0 code calls (1 comment match in `ONNX.mqh:41`). Local MT5 ONNX only. |
| **Single-File Bundle Parity** | `Select-String "^#include"` on `OmniBrain_MAAT.mq5` & `OmniBrain_BTC.mq5` | **PASS** | 0 residual `#include` directives in either EA. |
| **VPS 1 GB RAM Static Bounds (DEF-010)** | Inspection of `Signal.mqh`, `Features.mqh`, `Performance.mqh`, `Contracts.mqh` | **PASS** | Indicator handles consolidated from 36 -> **15** (`CSignalCoordinator`: 5 + `CAIFeatureExtractor`: 10 <= `m_max_handles=16`), `g_perf.RegisterHandle()` wired, 60s-throttled `MEM_HIGH` + dashboard shedding, `OB_MAX_LOG_RING_BUFFER=64`, `OB_MAX_INDICATOR_BARS=500`, `OB_DASHBOARD_MAX_HZ=1`. |

---

## 5. Runtime, Strategy Tester & VPS Benchmarks

| Check | Status | Notes |
| :--- | :--- | :--- |
| **Unit Test `OnStart()` Execution in MT5** | **NOT RUN** | No active MT5 terminal / broker session in sandbox (`IPC initialize failed (-10003)`). |
| **Strategy Tester Backtest (`BTCUSDm` M5)** | **NOT RUN** | Requires live MT5 terminal + broker tick history; see `docs/TEST_PLAN.md` §5 for execution procedure. |
| **1 GB RAM VPS Live Runtime Profiling** | **NOT RUN** | Static bounds (`15 <= 16` handles, `768 MB` ceiling, `MEM_HIGH` shedding) verified in code; live `terminal64.exe` WorkingSet soak pending on target VPS. |

---

## 6. Defect Resolution Summary (DEF-001 – DEF-010)

All 10 critical defects identified in Phase 0 (`docs/DEFECT_REGISTER.md`) have been implemented and verified at the code/compile/static/Python-pipeline level:
- **DEF-001..004** (Execution idempotency, DD persistence, Hedge/Grid SL, Auto-Hist spread): Fixed in Phase 1 (`Execution.mqh`, `State.mqh`, `Drawdown.mqh`, `RiskGate.mqh`, `RiskManager.mqh`, `Hedge.mqh`, `Grid.mqh`).
- **DEF-005** (Strategy starvation & handle bloat): Fixed in Phase 3 (`Signal.mqh`, `MTF.mqh`, `Trend.mqh`, `MeanReversion.mqh`, `Breakout.mqh`, `Structure.mqh`, `Regime.mqh`).
- **DEF-006, DEF-007, DEF-009** (Data leakage, Triple-Barrier costs, `ddof=0` & manifest SHA-256): Fixed in Phase 2 (`train_onnx.py`, `Features.mqh`, `ONNX.mqh`, `Recovery.mqh`, `ModelTrainer.mqh`).
- **DEF-008, DEF-010** (Stale QA Report & `.ex5`, 36 -> 15 handle consolidation, memory shedding): Fixed & verified in Phase 4 (`Tests/QA_Report.md`, `Tests/Test_V2_Defects_And_Perf.mq5`, `Tests/test_ai_pipeline.py`, `OmniBrain_MAAT.ex5`, `OmniBrain_BTC.ex5`).
