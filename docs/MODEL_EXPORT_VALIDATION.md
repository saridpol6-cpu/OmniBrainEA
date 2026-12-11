# OB-MAAT Model Export Validation & Parity Report (`OBM2`)

## 1. `OBM2` Binary Export Format Specification

The V2.0 Native MQL5 Inference pipeline (`Training/train_onnx.py` -> `export_obm()` and `Include/AI/ONNX.mqh` -> `CONNXModelRunner`) uses a little-endian flat-array binary format (`OBM2`), eliminating all ONNX Runtime dependencies.

### 1.1 Header (24 bytes, `<4sHHHHIIf`)

| Offset | Size | Type | Field | Contract |
| :---: | :---: | :---: | :--- | :--- |
| `0` | 4 | `char[4]` | `magic` | Must equal `"OBM2"` (`0x4F 0x42 0x4D 0x32`) |
| `4` | 2 | `uint16` | `format_version` | Must equal `2` |
| `6` | 2 | `uint16` | `model_type` | `1` = `RandomForestClassifier` (`StandardScaler` + tree ensemble) |
| `8` | 2 | `uint16` | `n_features` | `24` (`market_24`) or `32` (`recovery_32`) |
| `10` | 2 | `uint16` | `n_classes` | `3` (Direction: BUY/SELL/HOLD) or `5` (Regime/Recovery) |
| `12` | 4 | `uint32` | `n_trees` | Number of trees (`1 .. 2000`) |
| `16` | 4 | `uint32` | `total_nodes` | Total flattened nodes across all trees (`1 .. 500000`) |
| `20` | 4 | `float32` | `temperature` | Fitted validation temperature (`> 0.0`) |

### 1.2 Payload Body

Exact expected file size in bytes:
```
expected_bytes = 24 + 4 * (2 * n_features + n_trees + 4 * total_nodes + total_nodes * n_classes)
```

Contiguous little-endian arrays immediately following the 24-byte header:
1. `scaler_mean[n_features]` (`float32`): `StandardScaler.mean_`
2. `scaler_scale[n_features]` (`float32`): `StandardScaler.scale_` (inv-std divisor; guarded `abs(v) > 1e-12 ? v : 1.0`)
3. `tree_offsets[n_trees]` (`int32`): starting global node index for each tree (`[0, total_nodes)`)
4. `node_left[total_nodes]` (`int32`): global left-child node index (`-1` for leaf)
5. `node_right[total_nodes]` (`int32`): global right-child node index (`-1` for leaf)
6. `node_feat[total_nodes]` (`int32`): split feature index (`0 .. n_features-1`, or `-1` for leaf)
7. `node_thresh[total_nodes]` (`float32`): split threshold (`xs[feat] <= thresh -> left`)
8. `node_probs[total_nodes * n_classes]` (`float32`): pre-normalized class probabilities per node

### 1.3 Runtime Integrity & Safe-Mode Checks (`CONNXModelRunner::LoadAndValidateOBM`)

Before activating a model, MQL5 enforces:
- File size `24 <= fsize <= 25 MB` and `fsize == expected_bytes`.
- `CryptEncode(CRYPT_HASH_SHA256)` matches `Models/manifest.json` `sha256`.
- Finite `MathIsValidNumber` checks on all `scaler_mean`, `scaler_scale`, `node_thresh`, and `node_probs >= 0`.
- Bounds checks on all `tree_offsets`, `node_feat`, `node_left`, and `node_right`, plus `OB_OBM_MAX_DEPTH = 256` loop guard during `Run()`.
- Any failure latches `STATUS_ERROR` (and triggers Safe Mode when `InpONNXRequired == true`).

---

## 2. Standard Test Dataset & Numerical Tolerance

- **Standard Benchmark Dataset**: Deterministic regime-switching OHLCV+spread generator (`Training/benchmark_models.py::generate_synthetic_ohlcv(n_m5=8000, seed=42, point=0.01)`), producing `7,975` valid `market_24` (`float32`) feature vectors and `1,582` purged OOS test vectors (`purge=12`, `embargo=12`).
- **Numerical Tolerances**:
  - `sklearn.predict_proba()` (float64) vs `eval_obm_bytes()` (float32 serialized weights/thresholds): **`<= 1e-4`** (`export_obm()` assertion threshold).
  - `eval_obm_bytes()` vs Native MQL5 `CONNXModelRunner::Run()` (both using IEEE-754 `float32` node thresholds/probs and `double` accumulation): **`<= 1e-6`**.

---

## 3. Verified Parity Results

| Artifact | Trees | Nodes | File Size | SHA-256 (prefix) | Max `|sklearn - OBM2|` Error | Status |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| `Models/ob_maat_direction_v2.obm` | `250` | `32,926` | `923,144 B` | `86724e3b2b15...` | **`2.39e-09`** | **VERIFIED** (`export_obm` + `test_ai_pipeline.py`) |
| `Models/ob_maat_regime_v2.obm` | `200` | `6,488` | `234,584 B` | `f7dd05ffb1ab...` | **`2.57e-09`** | **VERIFIED** (`export_obm` + `test_ai_pipeline.py`) |
| Native MQL5 `CONNXModelRunner::Run()` (`Tests/Test_Recovery_And_ONNX.ex5`) | — | — | — | — | — | **Compiled (0 errors, 0 warnings); live MT5 `OnStart()` `NOT TESTED` offline** |

### Note on Per-Symbol Models (`BTCUSDm`, etc.)
- `Tests/test_ai_pipeline.py` dynamically validates all `*_v2.obm` entries present in `Models/manifest.json` (both `models.*` and `symbol_models.*`).
- Live MT5 `OnStart()` MQL5-side runtime execution (`Tests/Test_Recovery_And_ONNX.ex5`) and live broker `BTCUSDm` `.obm` training (`python Training/train_onnx.py --symbol BTCUSDm --model-type rf`) remain `NOT TESTED` in the offline sandbox (no active MT5 terminal IPC).
