# OmniBrainEA v2.0.0-rc3 — Test & Verification Results

**Branch:** `v2.0-dev` | **Tag Target:** `v2.0.0-rc3` | **Date:** `2026-12-11`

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
| `OmniBrain_MAAT.mq5` | `OmniBrain_MAAT.ex5` | 301,946 bytes | 13,258 ms | **VERIFIED** (0 err, 0 warn; 0 `#include`, 0 ONNX calls) |
| `OmniBrain_BTC.mq5` | `OmniBrain_BTC.ex5` | 301,988 bytes | 12,960 ms | **VERIFIED** (0 err, 0 warn; 0 `#include`, 0 ONNX calls) |
| `Tests/Test_Contracts_And_Defaults.mq5` | `.ex5` | 14,074 bytes | 1,505 ms | **VERIFIED** (0 err, 0 warn) |
| `Tests/Test_Identity_Spec_State.mq5` | `.ex5` | 27,774 bytes | 1,878 ms | **VERIFIED** (0 err, 0 warn) |
| `Tests/Test_RiskGate_And_SafeMode.mq5` | `.ex5` | 44,744 bytes | 2,137 ms | **VERIFIED** (0 err, 0 warn; updated for DEF-002 SL) |
| `Tests/Test_Recovery_And_ONNX.mq5` | `.ex5` | 70,628 bytes | 3,678 ms | **VERIFIED** (0 err, 0 warn; updated for `OBM2` `.obm`) |
| `Tests/Test_V2_Defects_And_Perf.mq5` | `.ex5` | 39,820 bytes | 6,071 ms | **VERIFIED** (0 err, 0 warn; `OBM2` SHA-256 mismatch check) |

---

## 3. Automated Python & ONNX Pipeline Tests (`TESTED`)

Executed on `Python 3.11.9` (`onnxruntime 1.32.0`, `scikit-learn 1.9.1`, `numpy 2.4.6`, `pandas 3.1.2`):

### 3.1 `Tests/test_ai_pipeline.py` (`TESTED` — All Assertions Passed)
- **Native `OBM2` & Manifest Integrity (`DEF-009`)**: Verified `manifest_version == "2.0.0"`, `format == "OBM2"`, `Models/manifest.json` SHA-256 checksums, and `eval_obm_bytes()` round-trip inference on `Models/ob_maat_direction_v2.obm` (`923,144 B`, `250` trees, `32,926` nodes, `parity_err = 2.39e-09`) and `Models/ob_maat_regime_v2.obm` (`234,584 B`, `200` trees, `6,488` nodes, `parity_err = 2.57e-09`) with zero `onnxruntime` dependency.
- **Zero ONNX Runtime Calls (`VERIFIED`)**: `Select-String "\bOnnx(Create|Run|Release|Get|Set)"` across `Include/**/*.mqh`, `OmniBrain_MAAT.mq5`, and `OmniBrain_BTC.mq5` returned **0** occurrences.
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
