# Architecture Decision Record: Native MQL5 AI Model Deployment (No ONNX Runtime)

- **Status**: Approved by `@architect` (#56) — Phase 3 Implementation Active
- **Authors**: `@ai-ml` (Lead), `@mql5-exec`, `@qa-perf`
- **Date**: 2026-12-11
- **Supersedes**: ONNX Runtime (`OnnxCreate` / `OnnxRun`) in `Include/AI/ONNX.mqh`

---

## 1. Context & Mandate

Under the V2.0 architecture mandate:
> **Offline Model Training + Native MQL5 Inference (NO ONNX Runtime / NO Python Service in Production EA).**

Removing the `OnnxCreate` / `OnnxRun` runtime dependency eliminates:
- ONNX opset / `skl2onnx` serialization incompatibilities (e.g., `HistGradientBoostingClassifier` `TreeEnsembleClassifier` bool/int bug observed with `skl2onnx 1.20.0` + `onnx 1.23.2`).
- ONNX Runtime DLL memory overhead on a **Windows Server 2016 1 GB RAM VPS**.
- Opaque `.onnx` binary black boxes where MQL5 cannot inspect tree/feature bounds before execution.

---

## 2. Candidate Deployment Options Evaluated

1. **Option A — Native MQL5 JSON Model Interpreter**:
   - Python exports `Models/ob_maat_<head>_<SYM>_v2.json` containing `StandardScaler` arrays, RF trees, `temperature`, and `sha256`. MQL5 parses JSON text and evaluates trees at runtime.
2. **Option B — Generated MQL5 Source (`.mqh` compiled into `.ex5`)**:
   - Python generates `Include/AI/Models/<SYM>_models.mqh` containing `static const` arrays / unrolled trees compiled directly into `OmniBrain_MAAT.ex5` / `OmniBrain_BTC.ex5`.
3. **Option C — Compact Binary Flat-Array Format (`.obm` Native MQL5 Interpreter)** *(Recommended)*:
   - Python exports a fixed-header, little-endian binary `.obm` file (`Models/ob_maat_<head>_<SYM>_v2.obm`) loaded in one `FileReadArray` / `FileReadStruct` call by pure MQL5, paired with `Models/manifest.json` SHA-256 verification.
4. *(Rejected Baseline — ONNX Runtime)*: Excluded by mandate; kept only as reference baseline.

---

## 3. Real Prototype Benchmark Results

Measured on `RandomForestClassifier(n_estimators=250, max_depth=8, min_samples_leaf=15)` (`250` trees, `18,726` total nodes, `24` features, `3` classes, `500` test vectors) using Python `3.11.9` (`adr_benchmark.py`):

| Metric (Measured) | Option A: JSON | Option B: Generated `.mqh` | Option C: Binary `.obm` |
| :--- | :---: | :---: | :---: |
| **Artifact Size (1 head)** | `1,065,238 bytes` (~1.02 MB) | `1,002,947 bytes` (~0.96 MB) | **`525,544 bytes` (~0.50 MB)** |
| **Python Load / Parse** | `70.85 ms` | N/A (compile-time) | **`1.855 ms`** (**38x faster**) |
| **Max Parity Error vs `sklearn`** | `5.551e-17` | `5.551e-17` | **`5.551e-17`** (`float32`) |

---

## 4. Multi-Criteria Comparison Matrix

| Criterion | Option A: JSON Interpreter | Option B: Generated `.mqh` | Option C: Binary `.obm` *(Winner)* | ONNX *(Rejected)* |
| :--- | :--- | :--- | :--- | :--- |
| **Prediction Parity** | Exact (`5.55e-17`) | Exact (`5.55e-17`) | Exact (`5.55e-17` `float32`) | Exact (`float32`), but `skl2onnx` breaks on `HGB` |
| **Export Error Risk** | Low (JSON text) | Low, but risks `MetaEditor64.exe` AST/function limits at 250+ trees | **Low** (simple flat `int32`/`float32` struct) | High (`skl2onnx` opset/attr bugs) |
| **Inference Latency** | Fast (~0.1 ms) after load | Fastest (~0.01–0.05 ms) | **Fast (< 0.1 ms, zero heap alloc)** | ~0.2–0.5 ms + runtime marshaling |
| **Load Time & Disk I/O** | **Slow** (hundreds of ms in MQL5 string parsing) | Zero runtime I/O | **< 2 ms** (`FileReadArray`, 0 string allocs) | Moderate |
| **RAM on 1 GB VPS** | High string-heap churn on load | Code segment bloat per symbol | **~0.5–1.3 MB** contiguous arrays; tiny `.ex5` | Tens of MB (ORT runtime) |
| **Maintenance & Compile** | Fixed ~250-line interpreter | **Poor**: bloats `.ex5`, requires recompile per retrain/symbol | **Fixed ~250-line interpreter**, `.ex5` stays < 300 KB | Fixed wrapper |
| **Hot-Swap & Rollback** | Yes (`manifest.json`) | **No** (requires `.ex5` recompile) | **Yes** (`manifest.json` + `.obm` swap, no recompile) | Yes |
| **Loading Safety / SHA-256** | `CryptEncode` + JSON bounds | Compile-time only | **`CryptEncode(SHA256)` + magic + exact byte-size + node bounds** | `CryptEncode(SHA256)` |
| **Corrupt / Mismatch Safe Mode** | Rejects & latches `STATUS_ERROR` | N/A | **Rejects & latches `STATUS_ERROR` / Safe Mode** | Rejects & latches `STATUS_ERROR` |

---

## 5. Recommended Architecture: Option C (`.obm` Binary Format + Pure MQL5 Evaluator)

### Binary Layout (`OBM2` Little-Endian)
1. **Header (24 bytes)**:
   - `magic[4]`: `"OBM2"`
   - `format_version`: `uint16` (`2`)
   - `model_type`: `uint16` (`1 = RandomForest`)
   - `n_features`: `uint16` (`24` or `32`)
   - `n_classes`: `uint16` (`3` or `5`)
   - `n_trees`: `uint32`
   - `total_nodes`: `uint32`
   - `temperature`: `float32`
2. **Body (exact expected byte size = `24 + 4 * (2 * n_features + n_trees + 5 * total_nodes + total_nodes * n_classes)`? Exact layout)**:
   - `scaler_mean[n_features]` (`float32`)
   - `scaler_scale[n_features]` (`float32`)
   - `tree_offsets[n_trees]` (`int32`)
   - `node_left[total_nodes]` (`int32`)
   - `node_right[total_nodes]` (`int32`)
   - `node_feature[total_nodes]` (`int32`, `-1` for leaf)
   - `node_threshold[total_nodes]` (`float32`)
   - `node_probs[total_nodes * n_classes]` (`float32`, pre-normalized per node)

### Safety & Validation Guarantees in Pure MQL5
Before activating any `.obm` model, the MQL5 loader (`CCompactModelRunner`) enforces:
1. File exists (local `MQL5/Files/Models/` or `FILE_COMMON`), size `<= 25 MB` (VPS guard).
2. `CryptEncode(CRYPT_HASH_SHA256, ...)` matches `Models/manifest.json` `sha256` (mandatory when present).
3. Header check: `magic == "OBM2"`, `format_version == 2`, `n_features == spec.input_dim`, `n_classes == spec.output_dim`, `n_trees > 0`, `total_nodes > 0`, and **exact file byte length** matches header formula.
4. Structural bounds check: every `tree_offsets[t] in [0, total_nodes)`, every internal node has `0 <= feature < n_features`, `0 <= left, right < total_nodes`, finite `threshold`, and finite `node_probs >= 0`.
5. On any failure when `ai_required == true`, latches `STATUS_ERROR` -> Safe Mode (`SAFE_ONNX_MANDATORY_FAIL` / `SAFE_AI_MODEL_FAIL`).

---

## 6. Decision Request

`@architect`: Please review and approve **Option C (Compact Binary `.obm` + Pure MQL5 Evaluator)** so `@ai-ml`, `@mql5-exec`, and `@qa-perf` can proceed to Phase 3 implementation (`Training/train_onnx.py` -> `.obm` exporter, `Include/AI/*` native MQL5 evaluator, removal of `OnnxCreate`/`OnnxRun`, and Strategy Tester / unit test verification).
