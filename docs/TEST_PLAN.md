# OB-MAAT v2.0 Test & Performance Verification Plan

**Scope:** `OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5`, `Include/**/*.mqh`, `Training/*.py`, `Models/*`, `Tests/*`  
**Owner:** QA / Backtesting / Performance Engineer (`@qa-perf`)  
**Target Baseline:** `v2.0-dev` (from `v1.6.0`, commit `f423868`)

---

## 1. Local Verification Toolchain

| Component | Path / Version | Role |
| :--- | :--- | :--- |
| **MQL5 Compiler** | `C:\Program Files\MetaTrader 5\MetaEditor64.exe` | CLI compile (`/compile:"..." /log`) for EAs and `Tests/Test_*.mq5` |
| **MT5 Terminal** | `C:\Program Files\MetaTrader 5\terminal64.exe` | Unit test script execution, Strategy Tester, VPS RAM/CPU profiling |
| **Python Runtime** | `Python 3.11.9` | `bundle_mq5.py`, `make_asset_ea.py`, `train_onnx.py`, `pytest`/pipeline checks |
| **Python Packages** | `numpy 2.4.6`, `pandas 3.1.2`, `scikit-learn 1.9.1`, `onnx 1.23.2`, `onnxruntime 1.32.0`, `skl2onnx 1.20.0` | ONNX training, triple-barrier validation, parity & inference tests |

---

## 2. Static Audit (§1–§12 Hard Invariants)

Every release candidate must pass automated `Select-String` / regex checks across `Include/**/*.mqh`, `OmniBrain_MAAT.mq5`, and `OmniBrain_BTC.mq5`:

1. **No Market Watch Scan:** 0 occurrences of `SymbolsTotal` or `SymbolName`.
2. **No Cross-Symbol Orders:** `OrderSend` / `OrderCheck` confined to `Include/Execution/Execution.mqh`; all position/order/deal loops filter `_Symbol` and `InpMagicNumber`.
3. **No Martingale:** `OB_GRID_MULTIPLIER_STRICT == 1.0`; `CGridManager::Init` clamps multiplier to `1.0`.
4. **No WebRequest / External AI:** 0 occurrences of `WebRequest` or `SocketCreate`.
5. **Safe Defaults (`Config/default_inputs.set` & `Contracts.mqh`):** `InpTradingMode = MODE_SCAN_ONLY (0)`, `InpAllowNewEntries = false`, `InpUseGrid = false`, `InpUseHedge = false`, `InpONNXRequired = true`.
6. **RiskGate on Every Exposure Path:** `ValidateNewEntry`, `ValidateGridAdd`, `ValidateHedgeAdd` invoked immediately prior to every `OpenPosition()`.
7. **Dashboard Snapshot Isolation:** UI renders solely from `DashboardSnapshot` and emits `ENUM_UI_COMMAND` to backend.
8. **ONNX Absent / Tampered Handling:** Missing or SHA-256-mismatched `.onnx` files report `STATUS_NOT_AVAILABLE` / `STATUS_ERROR` (never `STATUS_ACTIVE`).
9. **Single-File Bundle Parity:** `bundle_mq5.py` and `make_asset_ea.py` leave 0 unresolved `#include` directives in `OmniBrain_MAAT.mq5` and `OmniBrain_BTC.mq5`.

---

## 3. Build & Compilation Verification Matrix

All builds must succeed via `MetaEditor64.exe /compile:"..." /log` with **0 errors, 0 warnings**:

| Target | Output | Notes |
| :--- | :--- | :--- |
| `OmniBrain_MAAT.mq5` | `OmniBrain_MAAT.ex5` | Must be re-bundled from `Include/` before compile |
| `OmniBrain_BTC.mq5` | `OmniBrain_BTC.ex5` | Must be regenerated via `make_asset_ea.py --asset BTC` |
| `Tests/Test_Contracts_And_Defaults.mq5` | `Tests/Test_Contracts_And_Defaults.ex5` | Verified CLI compile: 0 errors, 0 warnings (939 ms) |
| `Tests/Test_Identity_Spec_State.mq5` | `Tests/Test_Identity_Spec_State.ex5` | Recompile against updated `State.mqh` / `SymbolSpec.mqh` |
| `Tests/Test_RiskGate_And_SafeMode.mq5` | `Tests/Test_RiskGate_And_SafeMode.ex5` | Update & recompile for DEF-002 / DEF-004 |
| `Tests/Test_Recovery_And_ONNX.mq5` | `Tests/Test_Recovery_And_ONNX.ex5` | Update & recompile for DEF-009 SHA-256 enforcement |
| `Tests/Test_V2_Defects_And_Perf.mq5` *(New)* | `Tests/Test_V2_Defects_And_Perf.ex5` | Covers DEF-001–DEF-010 & `CPerformanceMonitor` |

---

## 4. Defect-by-Defect Unit & Integration Test Matrix

| Defect ID | Test Target | Verification Scenario & Pass Criteria |
| :--- | :--- | :--- |
| **DEF-001** | `CStateManager` + `CDrawdownControl` | Simulate equity HWM, daily start/peak equity, `DD_EMERGENCY` lock, and Safe Mode latch; re-instantiate both objects (simulating EA reload/VPS reboot); assert restored HWM, daily peak, `emergency_triggered == true`, and server-day rollover via `TimeTradeServer()`. |
| **DEF-002** | `CRiskGate` + `CPositionTracker` | Call `ValidateHedgeAdd` and `ValidateGridAdd` with `stop_loss = 0.0` -> must **FAIL** RiskGate; call with valid `stop_loss > 0.0` -> open risk includes hedge/grid exposure; test `CalcPositionRiskMoney()` fallback when SL is absent. *(Note: update `Test_RiskGate_And_SafeMode.mq5` L151/L162 to pass valid SL or assert `SL_REQUIRED` block.)* |
| **DEF-003** | `CExecutionEngine` | Simulate `TRADE_RETCODE_TIMEOUT` / ambiguous result with client order tag/comment; verify server-truth reconciliation prevents duplicate order submission on retry. |
| **DEF-004** | `ResolveEffectiveMaxSpread` + `CRiskGate` | Configure `SPREAD_MODE_AUTO_HIST` with `profile.max_spread_points = 800` and `cfg.max_spread_points = 200`; assert effective spread ceiling is `800` (not clamped to `200`). |
| **DEF-005** | `CSignalCoordinator` + `CMTFAnalyzer` + Strategies | Feed valid M5 trend/breakout/MR bar series with neutral/missing D1/H4; assert `Evaluate()` produces valid `SignalStruct` (no total order starvation) and logs exact block reason codes when filtered. |
| **DEF-006** | `Training/train_onnx.py` (`Tests/test_ai_pipeline.py`) | Assert `max(train_idx) + horizon < min(val_idx)` and `max(val_idx) + horizon < min(test_idx)` (zero boundary leakage); assert `y_reg` is forward-looking (not deterministic function of `X[t]`). |
| **DEF-007** | `Training/train_onnx.py` (`Tests/test_ai_pipeline.py`) | Assert Triple-Barrier labels check intrabar `high`/`low` hit order and deduct spread + slippage + commission before assigning `BUY`/`SELL`/`HOLD`. |
| **DEF-008** | `Tests/QA_Report.md` + `README.md` | Automated check that `QA_Report.md` version, commit hash, `.ex5` file sizes/timestamps, and test execution statuses match the actual repo state. |
| **DEF-009** | `Training/train_onnx.py` + `Features.mqh` + `CAIManager` | Python `ddof=0` BB std matches MQL5 `iBands`; `spread_atr_ratio` parity; `CAIManager::Init()` / `ReloadModels()` rejects `.onnx` whose SHA-256 mismatches `Models/manifest.json`. |
| **DEF-010** | Shared Indicator Registry + `CPerformanceMonitor` | Assert active indicator handles per EA instance `<= 16` (`RegisterHandle`/`UnregisterHandle` wired); `IsMemoryHealthy()` throttles `MEM_HIGH` logs (`>= 60s`) and sheds non-essential UI/exports; `OnTimer` skips `HistorySelect` when idle; `ChartRedraw` deduplicated. |

---

## 5. Strategy Tester Real-Tick Backtest Plan

- **Primary Symbol / TF:** `BTCUSDm` / `M5` (and `XAUUSDm` / `M5` regression).
- **Modeling:** `Every tick based on real ticks` (if broker history lacks real ticks, `1 minute OHLC` with explicit note in `QA_Report.md`).
- **Window:** Minimum 90-day OOS window (strictly after ONNX training split end date).
- **Configurations:**
  1. **Full System (`InpTradingMode=MODE_DEMO`, `InpAllowNewEntries=true`, `InpONNXRequired=true`):** Verify non-zero trade count, RiskGate enforcement, zero `SAFE_MAGIC_CONFLICT` / duplicate orders, Net Profit, Profit Factor, Expectancy, Max DD %, Recovery Factor.
  2. **Strategy-Only Ablation (`InpONNXRequired=false`):** Isolate strategy signal flow vs AI advisory gating.

---

## 6. VPS Windows Server 2016 (1 GB RAM) Benchmark Methodology

To validate safe operation on a 1 GB RAM Windows Server 2016 VPS:

1. **Compile-Time & Runtime Bounds Check:**
   - Indicator handles per EA instance: `<= 16` (`CPerformanceMonitor::m_max_handles = 16`).
   - Chart objects per chart: `<= 250` (`CPerformanceMonitor::m_max_chart_objects = 250`).
   - Log ring buffer: `OB_MAX_LOG_RING_BUFFER = 64`; Error history: `OB_MAX_ERROR_HISTORY = 32`.
   - Indicator bar history: `OB_MAX_INDICATOR_BARS = 500`.
   - Dashboard refresh: `<= 1 Hz` (`OB_DASHBOARD_MAX_HZ = 1`).
2. **Memory & Latency Profiling:**
   - Measure `TERMINAL_MEMORY_USED` and `TERMINAL_MEMORY_AVAILABLE` via `CPerformanceMonitor` during Strategy Tester / live chart soak (target `< 450 MB` single-chart, hard ceiling `< 768 MB`).
   - Measure `terminal64.exe` `WorkingSet64` / `PrivateMemorySize64` via PowerShell `Get-Process terminal64` at 0m, 15m, 30m to confirm zero memory leak.
   - Measure `CPerformanceMonitor::GetLastCycleMs()` and `GetPeakCycleMs()` (target steady-state `< 5 ms`, peak `< 25 ms`).
3. **I/O & UI Thread Safety:**
   - Confirm zero per-tick `FileFlush()` in steady state (`Logger.mqh`).
   - Confirm `ModelTrainer::ExportRatesCSV()` guards against low `TERMINAL_MEMORY_AVAILABLE` and caps/chunks large exports without freezing `OnChartEvent`.
