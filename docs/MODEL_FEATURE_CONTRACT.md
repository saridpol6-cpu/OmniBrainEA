# OB-MAAT Model & Feature Contract (`market_24` & `recovery_32`)

- **Schema Version**: `1.0.0` (`OB_AI_FEATURE_SCHEMA_VERSION = "1.0.0"`)
- **Dtype**: `float32` (32-bit IEEE 754 float)
- **Clipping**: All features are clamped to `[-5.0, +5.0]` (`OB_AI_FEATURE_CLIP_MIN = -5.0`, `OB_AI_FEATURE_CLIP_MAX = 5.0`).
- **Missing / NaN / Inf Handling**:
  - **Training (Python)**: Rows with any `NaN`/`Inf` in `market_24` (e.g., indicator warmup) are dropped before training/validation/testing (`feat_24.notna().all(axis=1)`).
  - **Inference (MQL5)**: `CAIFeatureExtractor::ReadBuffer()` fails closed (`return false`) if `CopyBuffer` returns fewer bars than requested or contains `NaN`/`Inf`; `ClampFeature()` replaces any non-finite value with `0.0` and increments the runtime drift counter (`m_last_clipped_count`).
- **Timeframe & Bar Alignment**:
  - Primary features `[0..20, 22..23]` are computed strictly on **closed bars** (`shift >= 1` in MQL5 `CopyRates` / `CopyBuffer`; chronological closed bars in Python).
  - H1 trend bias `[21]` uses the **last closed H1 bar** (`start_pos = 1` in MQL5; `.shift(1)` + `pd.merge_asof(..., direction="backward")` on sorted, deduplicated timestamps in Python) — zero look-ahead leakage.

---

## 1. Market Feature Vector (`market_24`, indices `0..23`)

Let `c[0]` = last closed bar close (`rates[0].close` in MQL5 series order), `c[k]` = close `k` bars earlier, `atr = max(ATR14[0], point)` (Wilder SMMA `alpha = 1/14`), `bar_range = max(High[0] - Low[0], point)`.

| Index | Name | Dtype | Unit | Exact Formula | Zero / Missing Guard | Clip |
| :---: | :--- | :---: | :---: | :--- | :--- | :---: |
| `0` | `ret_1` | `float32` | ATR | `(c[0] - c[1]) / atr` | `atr = max(atr, point)` | `[-5, 5]` |
| `1` | `ret_3` | `float32` | ATR | `(c[0] - c[3]) / atr` | `atr = max(atr, point)` | `[-5, 5]` |
| `2` | `ret_10` | `float32` | ATR | `(c[0] - c[10]) / atr` | `atr = max(atr, point)` | `[-5, 5]` |
| `3` | `close_ema20_atr` | `float32` | ATR | `(c[0] - EMA20[0]) / atr` | `atr = max(atr, point)` | `[-5, 5]` |
| `4` | `close_ema50_atr` | `float32` | ATR | `(c[0] - EMA50[0]) / atr` | `atr = max(atr, point)` | `[-5, 5]` |
| `5` | `close_ema200_atr` | `float32` | ATR | `(c[0] - EMA200[0]) / atr` | `atr = max(atr, point)` | `[-5, 5]` |
| `6` | `ema20_ema50_atr` | `float32` | ATR | `(EMA20[0] - EMA50[0]) / atr` | `atr = max(atr, point)` | `[-5, 5]` |
| `7` | `ema20_slope_atr` | `float32` | ATR/bar | `(EMA20[0] - EMA20[3]) / (3.0 * atr)` | `atr = max(atr, point)` | `[-5, 5]` |
| `8` | `rsi_14_norm` | `float32` | norm | `(RSI14[0] - 50.0) / 25.0` | Wilder SMMA; `loss=0 -> NaN` | `[-5, 5]` |
| `9` | `adx_14_norm` | `float32` | norm | `(ADX14[0] - 25.0) / 15.0` | Wilder SMMA `period=14` | `[-5, 5]` |
| `10` | `di_diff_norm` | `float32` | norm | `(DI_plus[0] - DI_minus[0]) / 50.0` | Wilder SMMA `period=14` | `[-5, 5]` |
| `11` | `atr_rel_ratio` | `float32` | % | `(atr / c[0]) * 100.0` | `c[0] > 0.0` | `[-5, 5]` |
| `12` | `atr_expansion` | `float32` | ratio | `(atr / mean(ATR14[0..19])) - 1.0` | `atr_mean = max(mean, point)` | `[-5, 5]` |
| `13` | `bb_width_norm` | `float32` | % | `((BB_Upper[0] - BB_Lower[0]) / c[0]) * 100.0` | **Population std (`ddof=0`)** | `[-5, 5]` |
| `14` | `bb_pos` | `float32` | band | `(c[0] - BB_Mid[0]) / (0.5 * (BB_Upper[0] - BB_Lower[0]))` | `bb_half = max(half, point)`, **`ddof=0`** | `[-5, 5]` |
| `15` | `range_compression` | `float32` | ratio | `(bar_range / atr) - 1.0` | `bar_range = max(H-L, point)` | `[-5, 5]` |
| `16` | `body_ratio` | `float32` | ratio | `(Close[0] - Open[0]) / bar_range` | `bar_range >= point` | `[-5, 5]` |
| `17` | `upper_wick_ratio` | `float32` | ratio | `(High[0] - max(Open[0], Close[0])) / bar_range` | `bar_range >= point` | `[-5, 5]` |
| `18` | `lower_wick_ratio` | `float32` | ratio | `(min(Open[0], Close[0]) - Low[0]) / bar_range` | `bar_range >= point` | `[-5, 5]` |
| `19` | `spread_atr_ratio` | `float32` | ATR | `(bar_spread * point) / atr` | MQL5 uses `rates[0].spread` (fallback `SYMBOL_SPREAD` if `<=0`) | `[-5, 5]` |
| `20` | `tick_vol_ratio` | `float32` | ratio | `(TickVolume[0] / mean(TickVolume[0..19])) - 1.0` | `vol_mean = max(mean, 1.0)` | `[-5, 5]` |
| `21` | `h1_trend_bias` | `float32` | ATR(H1) | `(H1_EMA20[1] - H1_EMA50[1]) / H1_ATR14[1]` | `h1_atr = max(h1_atr, point)` | `[-5, 5]` |
| `22` | `hour_sin` | `float32` | unitless | `sin(2 * pi * hour(Time[0]) / 24.0)` | `hour in [0..23]` | `[-5, 5]` |
| `23` | `hour_cos` | `float32` | unitless | `cos(2 * pi * hour(Time[0]) / 24.0)` | `hour in [0..23]` | `[-5, 5]` |

---

## 2. Recovery Context Extension (`recovery_32`, indices `24..31`, optional)

| Index | Name | Dtype | Unit | Exact Formula | Clip |
| :---: | :--- | :---: | :---: | :--- | :---: |
| `24` | `has_position` | `float32` | flag | `1.0 if pos.total_count > 0 else 0.0` | `[-5, 5]` |
| `25` | `net_direction` | `float32` | dir | `+1.0` if `net_volume > 1e-9`, `-1.0` if `< -1e-9`, else `0.0` | `[-5, 5]` |
| `26` | `total_volume_norm` | `float32` | lots | `buy_volume + sell_volume` | `[-5, 5]` |
| `27` | `grid_levels_norm` | `float32` | norm | `basket.grid_levels / 5.0` | `[-5, 5]` |
| `28` | `hedge_active` | `float32` | flag | `1.0 if basket.hedge_active else 0.0` | `[-5, 5]` |
| `29` | `basket_pnl_pct` | `float32` | % | `(pos.net_floating_pnl / max(equity, 1.0)) * 100.0` | `[-5, 5]` |
| `30` | `basket_dd_pct` | `float32` | norm | `basket.basket_dd_pct / 10.0` | `[-5, 5]` |
| `31` | `margin_level_norm` | `float32` | norm | `margin_level / 1000.0` (0.0 if `<= 0`) | `[-5, 5]` |

---

## 3. Scaling & Calibration Contract

1. **StandardScaler**: Trained models store `scaler_mean[24]` and `scaler_scale[24]` (`float32`). Inference applies `x_scaled[i] = (x[i] - mean[i]) / max(scale[i], 1e-12)` before tree/model evaluation.
2. **Temperature Calibration**:
   - Direction head outputs 3 raw probabilities `[p_buy, p_sell, p_hold]` summing to `1.0`.
   - Power scaling is applied identically in Python (`apply_temperature`) and MQL5 (`CAIDirectionAdapter::Calibrate`):
     `p_cal[c] = max(p[c], 1e-12)^(1/T) / sum_j max(p[j], 1e-12)^(1/T)`, with `T` clamped to `[0.05, 5.00]`.
3. **Prediction Parity Requirement**: Max absolute probability difference between Python `sklearn` `predict_proba()` and Native MQL5 evaluation must be `< 1e-5` (verified at `5.551e-17` in prototype benchmark).
