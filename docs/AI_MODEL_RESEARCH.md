# OB-MAAT AI / ML Model Research & Validation Report (V2.0)

## 1. Executive Summary & Defects Resolved

This document records the Phase 2 AI/ML audit fixes, feature-parity verification, leakage-free Triple-Barrier labeling, purged walk-forward validation, and multi-model benchmark results for OmniBrainEA (`Training/train_onnx.py`, `Training/benchmark_models.py`, `Include/AI/*`, `Models/*`).

| Defect ID | Severity | Summary of Fix |
| :--- | :--- | :--- |
| **DEF-006** | Critical | Added `purge = horizon` + `embargo = max(horizon, 12)` gaps between train/val/test splits; sorted & deduped `df_m5`/`df_h1` by `time`; replaced contemporaneous circular `y_reg` with forward-looking realized-volatility & path-efficiency regime labels. |
| **DEF-007** | Critical | Replaced raw close-to-close `fwd_ret` with **Triple-Barrier labeling** (`compute_triple_barrier_labels`) using intrabar `high`/`low` paths and explicit `spread + slippage + commission` cost deduction. |
| **DEF-009** | Critical | Changed Python `bb_std` to `ddof=0` (population std) to match MQL5 `iBands`; aligned `Features.mqh` feature 19 (`spread_atr_ratio`) to use closed bar `rates[0].spread`; added `Models/manifest.json` parser (`ResolveManifestModelSpec`) in `ONNX.mqh` and wired `expected_sha256` & `version` enforcement into `CAIManager::Init()` and `ReloadModels()`. |
| **DEF-010** | High | Added expanding-window **Purged Walk-Forward Validation** (`purged_walk_forward_cv`), multi-model support (`mlp`, `hgb`, `rf`), and a **hard OOS quality deployment gate** (`QualityGateError`) preventing worse-than-prior models from overwriting `Models/`. |
| **DEF-011** | Medium | Added runtime feature-drift EMA (clipped feature ratio) and confidence-margin EMA monitoring (`GetFeatureDriftEMA`, `GetConfidenceEMA`, `IsDriftWarning`) in `CAIManager`. |
| **DEF-012** | Medium | Wired `entry_tf` into `CModelTrainer::Configure()` and `ExportRatesCSV()` so training exports match `InpEntryTF` instead of hardcoded `PERIOD_M5`. |

---

## 2. Python-vs-MQL5 Feature Consistency (`market_24`)

Verified across `Training/train_onnx.py` (`build_market_24_features`) and `Include/AI/Features.mqh` (`ExtractMarketFeatures`):
1. **Bollinger Bands (`bb_width_norm` [13], `bb_pos` [14])**: Both Python (`c.rolling(20).std(ddof=0)`) and MQL5 (`iBands(..., 20, 0, 2.0, PRICE_CLOSE)`) now use population standard deviation (`ddof=0`). Unit assertion verified max diff `< 1e-12`.
2. **Spread Ratio (`spread_atr_ratio` [19])**: Both Python (`df["spread"] * point / atr`) and MQL5 (`rates[0].spread * point / atr_cur`, with `SYMBOL_SPREAD` fallback only if `<= 0`) now use the closed bar's historical spread.
3. **H1 Trend Bias (`h1_trend_bias` [21])**: Python uses `.shift(1)` + `merge_asof(..., direction="backward")` on sorted/deduped timestamps; MQL5 reads `start_pos=1` (last closed H1 bar).
4. **ONNX Runtime Contract**: All 4 bundled `.onnx` binaries in `Models/` were inspected with `onnxruntime 1.32.0`:
   - `ob_maat_direction_v1.onnx` & `ob_maat_direction_BTCUSDm_v1.onnx`: `features [1, 24] float32` -> `probabilities [1, 3] float32`, SHA-256 matches `Models/manifest.json`.
   - `ob_maat_regime_v1.onnx` & `ob_maat_regime_BTCUSDm_v1.onnx`: `features [1, 24] float32` -> `regime_probs [1, 5] float32`, SHA-256 matches `Models/manifest.json`.
   - **BTCUSDm Calibration & Recovery Status**: MT5 IPC is unavailable in the offline build environment (`mt5.initialize() -> (-10003, 'IPC initialize failed')`), so `Models/calibration_BTCUSDm.json` and `Models/ob_maat_recovery_v1.onnx` have not been generated from live MT5 history yet. `CAIManager` safely falls back to `Models/calibration.json` (`T=1.0`) for calibration and treats `recovery` as optional (`required=false`).

---

## 3. Multi-Model Benchmark & Purged Walk-Forward Validation

### Environment & Methodology
- **Python Environment**: `Python 3.11.9`, `scikit-learn 1.9.1`, `skl2onnx 1.20.0`, `onnx 1.23.2`, `onnxruntime 1.32.0`, `numpy 2.4.6`, `pandas 3.1.2`. (`lightgbm` and `xgboost` are not installed; `HistGradientBoostingClassifier` (`hgb`) is evaluated as scikit-learn's native LightGBM-equivalent histogram GBDT alongside `MLPClassifier` (`mlp`) and `RandomForestClassifier` (`rf`).)
- **Dataset**: Deterministic regime-switching OHLCV+spread benchmark (`Training/benchmark_models.py`, `n_m5 = 8000`, `valid = 7975` bars, `horizon = 6`, `tp_atr = 1.5`, `sl_atr = 1.0`, `slippage_points = 20.0`, `commission_atr = 0.05`). *Note: Synthetic benchmark data — not live broker ticks.*
- **Split & Validation**: Purged 60/20/20 split (`purge = 6`, `embargo = 12`, `n_test = 1583`) + 3-fold expanding-window Purged Walk-Forward CV. Trading simulation evaluates decisive signals (`prob_margin >= 0.10`, `max_prob >= 0.40`).

### Direction Head (`BUY / SELL / HOLD`, `n_test = 1583`, `majority_baseline_acc = 0.3803`, `prior_log_loss = 1.1048`)

| Model | Acc | Macro Prec | Macro Rec | Macro F1 | LogLoss | Brier | ECE | Temp | Trades | WinRate | Expectancy (R) | Net Profit (R) | MaxDD (R) | PF | OOS Gate | ONNX Export |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **MLP (`mlp`)** | 0.3121 | 0.3140 | 0.3148 | 0.3106 | 1.2850 | 0.7725 | 0.2241 | 4.00 | 783 | 38.57% | -0.0875 R | -68.55 R | 95.02 R | 0.84 | **FAIL** | OK |
| **HistGB (`hgb`)** | 0.3487 | 0.3488 | 0.3499 | 0.3478 | 1.1018 | 0.6687 | **0.0215** | 4.00 | 50 | 30.00% | -0.2253 R | -11.27 R | 16.62 R | 0.66 | PASS | **FAIL** (`skl2onnx` bug) |
| **RandomForest (`rf`)** | **0.3790** | **0.3761** | **0.3760** | **0.3754** | **1.0940** | **0.6627** | 0.0307 | 1.22 | 406 | **51.97%** | **+0.2123 R** | **+86.20 R** | 30.88 R | **1.47** | **PASS** | **OK** |

### RandomForest (`rf`) Purged Walk-Forward Fold Breakdown (Direction)

| Fold | `n_train` | `n_val` | `n_test` | Acc | Macro F1 | LogLoss | Brier | ECE | Temp | Trades | WinRate | Expectancy (R) | Net Profit (R) | PF |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Fold 1 | 3184 | 580 | 586 | 0.3362 | 0.3312 | 1.1012 | 0.6684 | 0.0106 | 3.54 | 0 | 0.00% | 0.0000 R | 0.00 R | 0.00 |
| Fold 2 | 4380 | 580 | 586 | 0.4027 | 0.3677 | 1.0934 | 0.6621 | 0.0286 | 0.74 | 286 | 52.10% | +0.2220 R | +63.48 R | 1.50 |
| Fold 3 | 5576 | 580 | 586 | 0.3993 | 0.3919 | 1.0933 | 0.6629 | 0.0452 | 3.16 | 6 | 33.33% | -0.1667 R | -1.00 R | 0.75 |

### Regime Head (`5-Class Forward Regime`, `n_test = 1583`, `majority_baseline_acc = 0.5736`, `prior_log_loss = 1.1774`)

| Model | Acc | Macro Prec | Macro Rec | Macro F1 | LogLoss | Brier | ECE | Temp | OOS Gate | ONNX Export |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **MLP (`mlp`)** | 0.3380 | 0.2179 | 0.2142 | 0.2011 | 1.4867 | 0.7654 | 0.1712 | 4.00 | FAIL | OK |
| **HistGB (`hgb`)** | **0.4119** | 0.2614 | 0.2657 | **0.2602** | **1.2519** | **0.6752** | **0.0321** | 1.48 | FAIL | FAIL (`skl2onnx` bug) |
| **RandomForest (`rf`)** | 0.3575 | **0.2619** | **0.2876** | 0.2554 | 1.4337 | 0.7298 | 0.0836 | 1.64 | FAIL | OK |

### Key Conclusions & Recommendations
1. **ONNX Export Compatibility Finding**: `HistGradientBoostingClassifier` (`hgb`) fails `skl2onnx 1.20.0` -> `onnx 1.23.2` `TreeEnsembleClassifier` conversion with `TypeError: Field onnx.AttributeProto.ints: Expected an int, got a boolean`. `RandomForestClassifier` (`rf`) and `MLPClassifier` (`mlp`) both export cleanly and pass `onnxruntime` verification.
2. **Model Family Selection**: On the purged Triple-Barrier benchmark, `RandomForestClassifier` (`rf`) significantly outperforms `MLPClassifier` on both calibration (`LogLoss 1.0940` vs `1.2850`, `ECE 0.0307` vs `0.2241`) and OOS trading expectancy (`+0.2123 R`, `PF 1.47` vs `-0.0875 R`, `PF 0.84`).
3. **Production Retraining**: When connected to live MT5 data (`Training/train_watcher.py` or `train_onnx.py --symbol BTCUSDm --model-type rf`), run with `--model-type rf` to generate calibrated `Models/calibration_BTCUSDm.json` and re-export `BTCUSDm` ONNX models passing the OOS quality gate.


---

## 4. Live MT5 `BTCUSDm` Training Results (`v2.0.0-rc2`)

Executed against live MetaTrader 5 `BTCUSDm` M5/H1 bar history (`python Training/train_onnx.py --symbol BTCUSDm --model-type rf`):
- **Pipeline Fixes Applied**: Atomic `.stage_*` staging prior to `Models/` overwrite, `mt5.symbol_info("BTCUSDm").point` auto-detection, asset-aligned horizon/cost parameters (`horizon=18`, `tp_atr=3.0`, `sl_atr=1.5`, `slippage_points=80.0`, `spread_atr_cap=0.30`), power-smoothed class weights for Direction (`power=0.50`, `[0.5, 3.0]`), natural priors for Regime, and tightened `QualityGateError` preventing majority-class collapse.
- **Direction Head (`BTCUSDm`, `rf`, `n=3975`, `purge=18`, `embargo=18`)**:
  - `Test Acc`: `0.3608`
  - `Test LogLoss`: `1.1027` (`Temperature = 1.220`, `ECE = 0.0206`)
  - `OOS Trading Sim`: `33` trades, `win_rate = 36.36%`, `expectancy_r = +0.0523 R`, `net_profit_r = +1.73 R`, `PF = 1.09` -> **QualityGate PASS**
- **Regime Head (`BTCUSDm`, `rf`, `n=3975`)**:
  - `Test Acc`: `0.5718`
  - `Test LogLoss`: `1.2095` (`< prior 1.2151`, `Temperature = 1.000`, `ECE = 0.0697`) -> **QualityGate PASS**
- **Artifacts Updated**: `Models/ob_maat_direction_BTCUSDm_v1.onnx`, `Models/ob_maat_regime_BTCUSDm_v1.onnx`, `Models/calibration_BTCUSDm.json`, and `Models/manifest.json` (verified with `Tests/test_ai_pipeline.py`).
