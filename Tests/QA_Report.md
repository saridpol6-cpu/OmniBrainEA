# OB-MAAT QA & Verification Report

**Project:** `C:\Users\offrdp\.gemini\antigravity\scratch\OmniBrain_MAAT`  
**EA Version:** `1.0.0` (`OB-MAAT`)  
**Verifier:** QA & Verification Agent (`@verifier`)  
**Verification Scope:** Static Code Audit (§1–§12 Invariants), Main EA Build Verification, MQL5 Unit Test Suite Compilation

---

## 1. Build Verification

| Artifact | Compiler | Result | Evidence |
| :--- | :--- | :--- | :--- |
| `OmniBrain_MAAT.mq5` -> `OmniBrain_MAAT.ex5` | `MetaEditor64.exe` | **PASS** (0 errors, 0 warnings, 215,242 bytes) | `compile.log` |
| `Config/default_inputs.set` | N/A (Preset) | **PASS** (`InpTradingMode=0`, `InpAllowNewEntries=false`, `InpUseGrid=false`, `InpUseHedge=false`, `InpONNXRequired=true`) | `Config/default_inputs.set` |

---

## 2. MQL5 Unit Test Suite (`Tests/`)

All 4 MQL5 test scripts were written and compiled cleanly with `MetaEditor64.exe` (**0 errors, 0 warnings**):

| Test Script | Compiled Binary | Coverage | Compile Status | Runtime Execution Status |
| :--- | :--- | :--- | :--- | :--- |
| `Tests/Test_Contracts_And_Defaults.mq5` | `Tests/Test_Contracts_And_Defaults.ex5` | Hard invariant constants, `SystemInputConfig`, `AIStatusInfo`, `RiskGateResult`, `DashboardSnapshot` defaults, confidence bands | **PASS** (0 errors, 0 warnings, 784 ms) | **NOT RUN** (requires MT5 terminal chart session) |
| `Tests/Test_Identity_Spec_State.mq5` | `Tests/Test_Identity_Spec_State.ex5` | `CIdentityGuard` `_Symbol` + `Magic` isolation, duplicate Magic detection, `CSymbolSpec` price/volume normalization, `CStateManager` restart reconciliation | **PASS** (0 errors, 0 warnings, 934 ms) | **NOT RUN** (requires MT5 terminal chart session) |
| `Tests/Test_RiskGate_And_SafeMode.mq5` | `Tests/Test_RiskGate_And_SafeMode.ex5` | `CRiskGate` on all exposure paths (`NEW_ENTRY`, `GRID_ADD`, `HEDGE_ADD`, `RISK_REDUCE`), `SCAN_ONLY` block, Safe Mode triggers (`SAFE_STALE_QUOTE`, `SAFE_MISSING_SPEC`, `SAFE_ONNX_MANDATORY_FAIL`, `SAFE_ABNORMAL_SPREAD`, `SAFE_ABNORMAL_VOL`, `SAFE_MAGIC_CONFLICT`, `SAFE_STATE_UNCERTAIN`, `SAFE_REPEATED_ERRORS`) | **PASS** (0 errors, 0 warnings, 990 ms) | **NOT RUN** (requires MT5 terminal chart session) |
| `Tests/Test_Recovery_And_ONNX.mq5` | `Tests/Test_Recovery_And_ONNX.ex5` | Grid/Hedge OFF defaults, strict `1.0` Grid multiplier (no Martingale), Safe Mode / `DD_DEFENSE` / `REGIME_ABNORMAL` / Netting blocks, `ApplyRiskGate`, ONNX absent/missing (`STATUS_NOT_AVAILABLE` / `STATUS_ERROR`, never `STATUS_ACTIVE`) | **PASS** (0 errors, 0 warnings, 1404 ms) | **NOT RUN** (requires MT5 terminal chart session) |

---

## 3. Hard Invariants Static Audit (§1–§12)

| Invariant | Audit Method | Result | Evidence |
| :--- | :--- | :--- | :--- |
| **No Market Watch Scan** | Recursive `Select-String` for `SymbolsTotal`, `SymbolName` across `*.mq5, *.mqh` | **PASS** | 0 occurrences found. All market data uses `_Symbol`. |
| **No Cross-Symbol Orders** | Recursive `Select-String` for `OrderSend`, `OrderCheck` + inspection of `OmniBrain_MAAT.mq5` & `Execution.mqh` | **PASS** | `OrderCheck`/`OrderSend` only in `Execution.mqh`; `OnTradeTransaction` & `PositionTracker` filter `_Symbol` + `Magic`. |
| **No Martingale** | Inspection of `Contracts.mqh`, `Grid.mqh`, `RiskGate.mqh` | **PASS** | `OB_GRID_MULTIPLIER_STRICT = 1.0`; `CGridManager::Init` clamps multiplier strictly to `1.0`. |
| **No WebRequest / External AI** | Recursive `Select-String` for `WebRequest`, `SocketCreate` | **PASS** | 0 occurrences found. Local MT5 ONNX only (`Include/AI/ONNX.mqh`). |
| **`SCAN_ONLY` & Safe Defaults** | Inspection of `Contracts.mqh`, `OmniBrain_MAAT.mq5`, `Config/default_inputs.set` | **PASS** | `InpTradingMode = MODE_SCAN_ONLY (0)`, `InpAllowNewEntries = false`, `InpUseGrid = false`, `InpUseHedge = false`, `InpONNXRequired = true`. |
| **RiskGate on Every Exposure Path** | Inspection of `OmniBrain_MAAT.mq5` & `Recovery.mqh` | **PASS** | `ValidateNewEntry`, `ValidateGridAdd`, `ValidateHedgeAdd` called immediately before every `g_exec.OpenPosition(...)`. |
| **Dashboard Uses Backend Snapshot** | Inspection of `OmniBrain_MAAT.mq5` (`UpdateDashboard`) & `Dashboard.mqh` | **PASS** | UI renders solely from `DashboardSnapshot`; interactive controls emit `ENUM_UI_COMMAND` to backend and cannot bypass `RiskGate`. |
| **ONNX Absent / Invalid Handling** | Inspection of `Include/AI/ONNX.mqh` & `Recovery.mqh` | **PASS** | Missing `.onnx` files report `STATUS_NOT_AVAILABLE` / `STATUS_ERROR` (never `STATUS_ACTIVE`). |

---

## 4. Runtime, Strategy Tester & VPS Benchmarks

| Check | Status | Notes |
| :--- | :--- | :--- |
| **Unit Test Script Execution in MT5 Terminal** | **NOT RUN** | Compiled `.ex5` scripts are ready in `Tests/`, but no live MT5 terminal session was launched to execute `OnStart()`. |
| **Strategy Tester Backtest (Multi-Asset)** | **NOT RUN / NOT AVAILABLE** | No Strategy Tester run was executed in this environment; no backtest metrics are claimed. |
| **Live-Tick / Demo Execution & Slippage Test** | **NOT RUN / NOT AVAILABLE** | No live broker connection or demo account execution was performed. |
| **1 GB RAM VPS Memory & 1 Hz UI Benchmark** | **NOT RUN / NOT AVAILABLE** | Memory bounds (`OB_MAX_LOG_RING_BUFFER=64`, `OB_MAX_INDICATOR_BARS=500`, `OB_DASHBOARD_MAX_HZ=1`) are enforced in code, but live VPS profiling was not executed. |

---

## 5. Defect Log

- **#1 (Resolved prior to final sign-off):** `Include/Recovery/Hedge.mqh(257,44)` used deprecated `POSITION_COMMISSION` (1 compiler warning). Fixed by `@recovery` using `HistorySelectByPosition` + `DEAL_COMMISSION`; verified 0 errors, 0 warnings in `compile.log`.
- **Open Defects:** None in static audit or compilation.
