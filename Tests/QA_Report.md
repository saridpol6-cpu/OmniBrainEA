# OB-MAAT v2.0 QA & Verification Report

**Project:** `d:\Antigravity\Omnibrain\OmniBrainEA` (Branch: `v2.0-dev`)  
**EA Version:** `1.6.0` / `v2.0-dev` (`OmniBrain_MAAT.mq5` `#property version "1.60"`, `OmniBrain_BTC.mq5` `v1.0.0`)  
**AI Architecture:** Native MQL5 `OBM2` (`.obm`) Flat-Array Interpreter (Zero ONNX Runtime / Zero Python Service in Production EA)  
**Verifier:** QA / Backtesting / Performance Engineer (`@qa-perf`)  
**Verification Scope:** Static Code Audit (§1–§12 Invariants + Zero ONNX Runtime), Full EA & Test Compilation (`MetaEditor64.exe`), Python AI/OBM2 Pipeline & Manifest Verification (`Tests/test_ai_pipeline.py`), Resource & Handle-Ceiling Audit (DEF-010)

---

## 1. Build Verification (`MetaEditor64.exe`)

All EAs and MQL5 unit test scripts compiled cleanly with `C:\Program Files\MetaTrader 5\MetaEditor64.exe` (**0 errors, 0 warnings**):

| Artifact | Binary Size | Compile Result | Notes |
| :--- | :--- | :--- | :--- |
| `OmniBrain_MAAT.mq5` -> `OmniBrain_MAAT.ex5` | `301,946 bytes` | **PASS** (0 errors, 0 warnings, 13,258 ms) | Bundled from `Include/` (`13,621` lines, 0 residual `#include`, 0 ONNX calls, `_v2.obm` `tester_file`) |
| `OmniBrain_BTC.mq5` -> `OmniBrain_BTC.ex5` | `301,988 bytes` | **PASS** (0 errors, 0 warnings, 12,960 ms) | Asset-locked build (`13,630` lines, 0 residual `#include`, 0 ONNX calls, `_v2.obm` `tester_file`) |
| `Config/default_inputs.set` | Preset | **PASS** | `InpTradingMode=0` (`MODE_SCAN_ONLY`), `InpAllowNewEntries=false`, `InpUseGrid=false`, `InpUseHedge=false`, `InpONNXRequired=true` |

---

## 2. MQL5 Unit Test Suite (`Tests/`)

All 5 MQL5 unit test scripts compiled cleanly with **0 errors, 0 warnings**:

| Test Script | Compiled Binary | Coverage | Compile Status | Runtime Execution Status |
| :--- | :--- | :--- | :--- | :--- |
| `Tests/Test_Contracts_And_Defaults.mq5` | `Tests/Test_Contracts_And_Defaults.ex5` (`14,074 bytes`) | Hard invariant constants, `SystemInputConfig`, `AIStatusInfo`, `RiskGateResult`, `DashboardSnapshot` defaults, confidence bands | **PASS** (0 errors, 0 warnings, 1,505 ms) | **NOT RUN** (no active MT5 terminal chart session) |
| `Tests/Test_Identity_Spec_State.mq5` | `Tests/Test_Identity_Spec_State.ex5` (`27,774 bytes`) | `CIdentityGuard` `_Symbol` + `Magic` isolation, duplicate Magic detection, `CSymbolSpec` price/volume normalization, `CStateManager` restart reconciliation | **PASS** (0 errors, 0 warnings, 1,878 ms) | **NOT RUN** (no active MT5 terminal chart session) |
| `Tests/Test_RiskGate_And_SafeMode.mq5` | `Tests/Test_RiskGate_And_SafeMode.ex5` (`44,744 bytes`) | `CRiskGate` on all exposure paths (`NEW_ENTRY`, `GRID_ADD`, `HEDGE_ADD`, `RISK_REDUCE`), `SCAN_ONLY` block, Safe Mode triggers, **DEF-002** mandatory SL (`MISSING_SL`) | **PASS** (0 errors, 0 warnings, 2,137 ms) | **NOT RUN** (no active MT5 terminal chart session) |
| `Tests/Test_Recovery_And_ONNX.mq5` | `Tests/Test_Recovery_And_ONNX.ex5` (`70,628 bytes`) | Grid/Hedge OFF defaults, strict `1.0` Grid multiplier, Safe Mode / `DD_DEFENSE` / `REGIME_ABNORMAL` / Netting blocks, `ApplyRiskGate`, `OBM2` `.obm` missing/invalid handling (never `STATUS_ACTIVE`) | **PASS** (0 errors, 0 warnings, 3,678 ms) | **NOT RUN** (no active MT5 terminal chart session) |
| `Tests/Test_V2_Defects_And_Perf.mq5` | `Tests/Test_V2_Defects_And_Perf.ex5` (`39,820 bytes`) | **DEF-001** DD/SafeMode restart persistence, **DEF-004** `AUTO_HIST` spread without manual clamp, **DEF-009** `OBM2` SHA-256 mismatch rejection, **DEF-010** consolidated handle budget (`<= 16`) & `CPerformanceMonitor` | **PASS** (0 errors, 0 warnings, 6,071 ms) | **NOT RUN** (no active MT5 terminal chart session) |

---

## 3. Python AI/`OBM2` Verification (`Tests/test_ai_pipeline.py`)

Executed on `Python 3.11.9` (`numpy 2.4.6`, `pandas 3.1.2`, zero `onnxruntime` imports):

| Check | Result | Evidence |
| :--- | :--- | :--- |
| **Manifest & `OBM2` SHA-256 + Evaluator Parity** | **PASS** | Verified `manifest_version == "2.0.0"`, `format == "OBM2"`, and both base `.obm` models (`ob_maat_direction_v2.obm`, `ob_maat_regime_v2.obm`) match `Models/manifest.json` SHA-256 and pass `eval_obm_bytes()` inference (`[2, 24]` -> finite probabilities summing to `1.0`). |
| **DEF-006 Purged Split Gap** | **PASS** | `purged_split_indices(1000, purge=6, embargo=12)` enforces `(tr.stop - 1) + 6 < val.start` and `(val.stop - 1) + 6 < te.start` (zero boundary leakage). |
| **DEF-009 `ddof=0` Bollinger Parity** | **PASS** | `train_onnx.py` Bollinger std matches `np.std(..., ddof=0)` / MQL5 `iBands`. |

---

## 4. Hard Invariants Static Audit (§1–§12 + Zero ONNX)

| Invariant | Audit Method | Result | Evidence |
| :--- | :--- | :--- | :--- |
| **Zero ONNX Runtime Calls** | `Select-String "\bOnnx(Create\|Run\|Release\|Get\|Set)"` across `Include/**/*.mqh`, `OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5` | **PASS** | 0 occurrences found. Pure MQL5 `OBM2` flat-array interpreter only. |
| **No Market Watch Scan** | Recursive `Select-String` (`SymbolsTotal\|SymbolName`) across `Include/**/*.mqh` | **PASS** | 0 occurrences found. |
| **No Cross-Symbol Orders** | Recursive `Select-String` (`OrderSend\|OrderCheck`) | **PASS** | Confined to `Include/Execution/Execution.mqh`; `_Symbol` + `Magic` filtered everywhere. |
| **No Martingale** | Inspection of `Contracts.mqh`, `Grid.mqh`, `RiskGate.mqh` | **PASS** | `OB_GRID_MULTIPLIER_STRICT = 1.0`. |
| **No WebRequest / External AI** | Recursive `Select-String` (`WebRequest\|SocketCreate`) | **PASS** | 0 code calls (1 comment match in `ONNX.mqh`). |
| **Single-File Bundle Parity** | `Select-String "^#include"` on `OmniBrain_MAAT.mq5` & `OmniBrain_BTC.mq5` | **PASS** | 0 residual `#include` directives in either EA. |
| **VPS 1 GB RAM Static Bounds (DEF-010)** | Inspection of `Signal.mqh`, `Features.mqh`, `Performance.mqh`, `Contracts.mqh` | **PASS** | Indicator handles consolidated from 36 -> **15** (`<= 16`), `g_perf.RegisterHandle()` wired, 60s-throttled `MEM_HIGH` + dashboard shedding, `OB_MAX_LOG_RING_BUFFER=64`, `OB_MAX_INDICATOR_BARS=500`, `OB_DASHBOARD_MAX_HZ=1`. |

---

## 5. Runtime, Strategy Tester & VPS Benchmarks

| Check | Status | Notes |
| :--- | :--- | :--- |
| **Unit Test `OnStart()` Execution in MT5** | **NOT RUN** | No active MT5 terminal / broker session in sandbox (`IPC initialize failed (-10003)`). |
| **Strategy Tester Backtest (`BTCUSDm` M5)** | **NOT RUN** | Requires live MT5 terminal + broker tick history; see `docs/TEST_PLAN.md` §5 for execution procedure. |
| **1 GB RAM VPS Live Runtime Profiling** | **NOT RUN** | Static bounds (`15 <= 16` handles, `768 MB` ceiling, `OBM2` zero-string-heap loader) verified in code; live `terminal64.exe` WorkingSet soak pending on target VPS. |
