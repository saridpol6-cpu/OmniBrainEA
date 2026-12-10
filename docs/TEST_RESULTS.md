# OmniBrainEA v2.0.0-rc2 — Test & Verification Results

**Branch:** `v2.0-dev` | **Tag Target:** `v2.0.0-rc2` | **Date:** `2026-12-10`

---

## 1. Status Classification Key

- **VERIFIED**: Confirmed via static code inspection, compiler check, or artifact checksum check.
- **TESTED**: Executed in automated Python/ONNX test runner with observed passing assertions.
- **NOT TESTED**: Requires an active MT5 terminal session, broker tick history, or target VPS environment unavailable in the offline sandbox.

---

## 2. Compilation & Build Verification (`VERIFIED`)

Compiled with `C:\Program Files\MetaTrader 5\MetaEditor64.exe` (**0 errors, 0 warnings** across all 7 targets):

| Target | Output | Size | Compile Time | Status |
| :--- | :--- | ---: | ---: | :--- |
| `OmniBrain_MAAT.mq5` | `OmniBrain_MAAT.ex5` | 297,534 bytes | 5,821 ms | **VERIFIED** (0 err, 0 warn; 0 `#include`) |
| `OmniBrain_BTC.mq5` | `OmniBrain_BTC.ex5` | 297,884 bytes | 5,591 ms | **VERIFIED** (0 err, 0 warn; 0 `#include`, `BTCUSDm` tester files) |
| `Tests/Test_Contracts_And_Defaults.mq5` | `.ex5` | 13,378 bytes | 736 ms | **VERIFIED** (0 err, 0 warn) |
| `Tests/Test_Identity_Spec_State.mq5` | `.ex5` | 28,036 bytes | 1,109 ms | **VERIFIED** (0 err, 0 warn) |
| `Tests/Test_RiskGate_And_SafeMode.mq5` | `.ex5` | 45,138 bytes | 1,366 ms | **VERIFIED** (0 err, 0 warn; updated for DEF-002 SL) |
| `Tests/Test_Recovery_And_ONNX.mq5` | `.ex5` | 66,856 bytes | 1,793 ms | **VERIFIED** (0 err, 0 warn) |
| `Tests/Test_V2_Defects_And_Perf.mq5` | `.ex5` | 38,640 bytes | 1,702 ms | **VERIFIED** (0 err, 0 warn) |

---

## 3. Automated Python & ONNX Pipeline Tests (`TESTED`)

Executed on `Python 3.11.9` (`onnxruntime 1.32.0`, `scikit-learn 1.9.1`, `numpy 2.4.6`, `pandas 3.1.2`):

### 3.1 `Tests/test_ai_pipeline.py` (`TESTED` — All Assertions Passed)
- **ONNX & Manifest Integrity (`DEF-009`)**: Verified all 4 `.onnx` models (`ob_maat_direction_v1.onnx`, `ob_maat_regime_v1.onnx`, `ob_maat_direction_BTCUSDm_v1.onnx`, `ob_maat_regime_BTCUSDm_v1.onnx`) match `Models/manifest.json` SHA-256 checksums and execute `[1, 24]` `float32` inference via `onnxruntime`.
- **Purged Split Gap (`DEF-006`)**: Verified `purged_split_indices(1000, purge=6, embargo=12)` enforces `tr.stop - 1 + 6 < val.start` and `val.stop - 1 + 6 < te.start`.
- **Bollinger Band Parity (`DEF-009`)**: Verified `train_onnx.py` Bollinger Band std matches `np.std(..., ddof=0)` / MQL5 `iBands` (`max diff < 1e-12`).

### 3.2 `Training/benchmark_models.py` (`TESTED` — Exit Code 0)
Evaluated on synthetic regime-switching OHLCV+spread benchmark (`n_m5 = 8000`, `valid = 7975`, `horizon = 6`, `tp_atr = 1.5`, `sl_atr = 1.0`, `slippage_points = 20.0`, `commission_atr = 0.05`, `n_test = 1583`, `majority_baseline_acc = 0.3803`, `prior_log_loss = 1.1048`):

| Model | Acc | Macro F1 | LogLoss | Brier | ECE | Trades | WinRate | Expectancy | Net Profit | PF | OOS Gate | ONNX Export |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **MLP (`mlp`)** | 0.3121 | 0.3106 | 1.2850 | 0.7725 | 0.2241 | 783 | 38.57% | -0.0875 R | -68.55 R | 0.84 | FAIL | OK |
| **HistGB (`hgb`)** | 0.3487 | 0.3478 | 1.1018 | 0.6687 | 0.0215 | 50 | 30.00% | -0.2253 R | -11.27 R | 0.66 | PASS | FAIL (`skl2onnx` bug) |
| **RandomForest (`rf`)** | **0.3790** | **0.3754** | **1.0940** | **0.6627** | **0.0307** | 406 | **51.97%** | **+0.2123 R** | **+86.20 R** | **1.47** | **PASS** | **OK** |

*(See [AI_MODEL_RESEARCH.md](file:///d:/Antigravity/Omnibrain/OmniBrainEA/docs/AI_MODEL_RESEARCH.md) for full 3-fold purged walk-forward breakdown and regime head results.)*

---

## 4. Static Invariant & Resource Audits (`VERIFIED`)

From `Tests/QA_Report.md`:
- **No Market Watch Scan**: 0 occurrences of `SymbolsTotal` / `SymbolName` in `Include/**/*.mqh`.
- **No Cross-Symbol Orders**: `OrderSend` / `OrderCheck` confined to `Include/Execution/Execution.mqh`.
- **No Martingale**: `OB_GRID_MULTIPLIER_STRICT = 1.0`.
- **No External Network AI**: 0 `WebRequest` / `SocketCreate` code calls.
- **VPS Handle & Memory Bounds (`DEF-010`)**: Indicator handles consolidated from **36 → 15** (`<= 16` ceiling) with `g_perf.RegisterHandle()` wired, 60s-throttled `MEM_HIGH` alerts, and dashboard shedding under memory pressure.

---

## 5. Pending Runtime & Live Environment Checks (`NOT TESTED`)

The following checks could **not** be executed in the offline build sandbox (no active MT5 broker/terminal IPC session: `mt5.initialize() -> (-10003, 'IPC initialize failed')`):

| Check | Status | Blocking Dependency |
| :--- | :--- | :--- |
| **MQL5 Unit Test `OnStart()` Execution** | **NOT TESTED** | Active MT5 terminal chart session |
| **MT5 Strategy Tester Backtest (`BTCUSDm` M5 real ticks)** | **NOT TESTED** | Live MT5 terminal + broker tick history |
| **Demo Forward Test** | **NOT TESTED** | Live MT5 demo broker account |
| **Windows Server 2016 1 GB RAM VPS Soak Benchmark** | **NOT TESTED** | Target VPS (`terminal64.exe` WorkingSet & CPU soak) |
| **Live `BTCUSDm` ONNX Retraining & `calibration_BTCUSDm.json`** | **TESTED** | Passed tightened `QualityGateError` (`rf`, `n=3975`: Direction `Acc=0.3608`, `LogLoss=1.1027`, `T=1.220`, `ECE=0.0206`, `33` trades, `+0.0523 R`, `PF=1.09`; Regime `Acc=0.5718`, `LogLoss=1.2095 < 1.2151`, `ECE=0.0697`) |
