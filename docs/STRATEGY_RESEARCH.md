# OmniBrainEA v2.0 — Quant Strategy Research & Remediation Plan

**Author**: `quant-strat` (Agent 5: Quant Strategy Researcher)  
**Date**: 2026-12-10  
**Target Baseline**: `OmniBrainEA` v1.6.0 (`v2.0-dev` from `f423868`)  
**Scope**: `Include/Strategy/*`, `Include/Core/{Contracts,AssetProfile,Validator}.mqh`, `Include/Execution/Exit.mqh`, `Include/AI/Features.mqh`, `OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5`.

---

## 1. Executive Summary

In v1.6.0, `OmniBrain_MAAT` and `OmniBrain_BTC` suffer from **severe order starvation** (Critical Defect #5 / `DEF-005` / `QS-01`) alongside secondary R:R geometry (`QS-02`), regime AI tie-breaker (`QS-03`), silent block-reason logging (`QS-04`), and indicator-handle duplication (`QS-05` / `DEF-010a`).

Specifically, valid trade setups are systematically dropped before reaching `CRiskGate` because:
1. `CSignalCoordinator::ConsiderCandidate()` multiplies raw strategy scores (`63–81`) by `AssetProfileConfig::weight_*` (`0.65–1.25`) **before** comparing against `OB_CONF_CANDIDATE_MIN` (`65.0`). On several assets (`XAU`, `US30`, `USOIL`, `BTC`), this mathematically locks strategies into `CONF_OBSERVE` (`55–65`) or `CONF_HOLD` (`<55`).
2. `CMTFAnalyzer::Evaluate()` enforces an all-or-nothing 5-timeframe (`D1/H4/H1/M15/M5`) history gate (`>= 55` bars & `BarsCalculated >= 55` on every TF). Missing `D1` or `H4` history blocks **all** strategies.
3. `CSignalCoordinator::Evaluate()` applies a flat `-12.0` conflict penalty whenever `buy_count > 0 && sell_count > 0`, which occurs naturally when `MeanReversion` fades a range extreme while `Breakout` or `Structure` fires on expansion.
4. `CMeanReversionStrategy::Evaluate()` sets `TP = m_bb_mid[1]` (~0.5–1.2 ATR from entry) while `SL >= 1.5–2.0 ATR`, making `expected_r >= 1.8–2.0` nearly impossible in `SIDEWAY` regimes.
5. `CSignalCoordinator` + `CAIFeatureExtractor` allocate **36** indicator handles per chart (exceeding `CPerformanceMonitor::m_max_handles = 16`).

---

## 2. Strategy-by-Strategy Audit & Starvation Analysis

### 2.1 `CMTFAnalyzer` (`Include/Strategy/MTF.mqh`)
- **Current Logic**:
  - Initializes 15 handles (`iMA(20, EMA)`, `iMA(50, EMA)`, `iATR(14)` across `D1`, `H4`, `H1`, `M15`, `M5`).
  - `EvaluateOne()` requires `Bars >= 55` and `BarsCalculated >= 55` on all 3 indicators for that TF.
  - TF `bias` requires all three conditions simultaneously: `close > ema20 && ema20 > ema50 && slope_atr > 0.02` (for `DIR_BUY`; inverse for `DIR_SELL`), otherwise `DIR_NONE` (0 points).
  - Weights: `D1=3`, `H4=3`, `H1=2`, `M15=1`, `M5=1` (max 10).
  - `buy_aligned = (D1 != SELL && H4 != SELL && bull >= 5 && (H1 == BUY || M15 == BUY))`.
- **Starvation Causes**:
  - `out.all_ready = (ok_d1 && ok_h4 && ok_h1 && ok_m15 && ok_m5)` (`MTF.mqh:255-262`). Any single missing TF sets `blocks_signals = true`, halting `CSignalCoordinator` (`Signal.mqh:156-160`).
  - Strict 3-condition TF bias causes pullbacks on `H1`/`M15` to collapse to `DIR_NONE`, dropping `bull`/`bear` below `5`.

### 2.2 `CRegimeEngine` (`Include/Strategy/Regime.mqh`)
- **Current Logic**:
  - Evaluates on `InpRegimeTF` (`PERIOD_H1`) with `persistence_bars = 2` (2-hour confirmation lag).
  - `ABNORMAL` triggers immediately on spread, spread/ATR, gap, ATR/RV, dead/extreme volatility, or `ai.ai_regime == REGIME_ABNORMAL`.
  - `HIGH_VOLATILITY` when `atr_rv_ratio > 1.80 || range_compression_ratio > 1.75`.
  - `BULL_TREND` when `adx >= 22 && ema20 > ema50 && slope_atr > 0.05 && +DI > -DI`.
  - `SIDEWAY` when `adx < 22 && |slope_atr| < 0.12`.
  - Transitional fallback (`Regime.mqh:366-382`): uses `ai.ai_regime` if `ai.status == STATUS_ACTIVE`, else EMA/DI direction, else `SIDEWAY`.
- **Defects (`QS-03`)**:
  - `Regime.mqh:366` does **not** check `ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN` (`0.10`), allowing ambiguous AI outputs to override transitional regimes.
  - When `BULL_TREND`/`BEAR_TREND` is entered via fallback with `adx < 22.0`, `CTrendStrategy` applies `(adx - 22.0) * 0.6` (a negative penalty!).

### 2.3 `CTrendStrategy` (`Include/Strategy/Trend.mqh`)
- **Current Logic**:
  - Requires `regime == BULL_TREND || BEAR_TREND`, `mtf.buy_aligned`/`sell_aligned`, `ema20 > ema50` on `m_tf` (`M5`), pullback into `EMA20/50` (`low <= ema20 + 0.25*ATR && low >= ema50 - 0.50*ATR`), resumption candle (`close > open && close > ema20 && body >= 0.35*range`), and `expected_r >= max(1.8, profile.min_expected_r)`.
  - Raw score: `66.0 + min(14.0, (ADX - 22.0) * 0.6) + (bull_score >= 8 ? 6.0 : 0.0)`.
- **Starvation Causes (`QS-01`, `QS-03`)**:
  - On `ASSET_PICK_USOIL` (`weight_trend = 0.95`), base score `66.0 * 0.95 = 62.7 < 65.0` (`CONF_OBSERVE`).
  - If `adx_value < 22.0` (from `RegimeEngine` fallback), `(adx - 22.0) * 0.6 < 0`, pushing raw score below `66.0` and weighted score below `65.0`.
  - Blocked completely during `REGIME_HIGH_VOLATILITY` (`Trend.mqh:87`).

### 2.4 `CMeanReversionStrategy` (`Include/Strategy/MeanReversion.mqh`)
- **Current Logic**:
  - Requires `regime == REGIME_SIDEWAY && adx < 22.0 && range_compression_ratio <= 1.25` and `band_width >= 1.5 * ATR`.
  - Entry on lower/upper BB touch + rejection close back inside (`close < bb_mid` for BUY, `close > bb_mid` for SELL).
  - `TP = m_bb_mid[1]`; `SL = min(entry - sl_mult * atr, extreme_low - 0.5 * atr)` (`sl_mult >= 1.5–2.0`).
  - Raw score: `63.0 + min(12.0, (22.0 - ADX) * 0.8) + min(6.0, (exp_r - 1.2) * 5.0)` (max `81.0`).
- **Starvation Causes (`QS-01`, `QS-02`)**:
  - **Weight Demotion**: On `XAU` (`weight_mr = 0.65`), max possible score is `81.0 * 0.65 = 52.65 < 55.0` (`CONF_HOLD` — permanently impossible to trade). On `US30` (`weight_mr = 0.70`), max possible score is `81.0 * 0.70 = 56.7 < 65.0` (`CONF_OBSERVE` — permanently impossible to trade).
  - **R:R Geometry Bug**: `TP = bb_mid` (~0.5–1.2 ATR) vs `SL >= 1.5–2.0 ATR` yields `expected_r ~ 0.3–0.8`, failing `exp_r >= min_r` (`1.8–2.0`) unless `band_width > ~5.8 * ATR` (contradicting `SIDEWAY` + `range_compression <= 1.25`).

### 2.5 `CBreakoutStrategy` (`Include/Strategy/Breakout.mqh`)
- **Current Logic**:
  - Any non-`ABNORMAL`, non-`UNKNOWN` regime.
  - 15-bar compression box `[2..16]` with `box_height <= 2.8 * ATR`, expansion bar `range >= 1.05 * ATR`, close outside box with `>= 0.65` close position, HTF not both opposing (`!(D1 == opp && H4 == opp)`), `expected_r >= min_r`.
  - Raw score: `64.0 + (mtf_aligned ? 8.0 : 0.0) + min(8.0, (2.8 - box_height/ATR) * 5.0)`.
- **Starvation Causes (`QS-01`, `QS-05`)**:
  - On `BTC` (`weight_breakout = 0.85`), unaligned breakout scores `~68 * 0.85 = 57.8 < 65.0` (`CONF_OBSERVE`). Even max score `80 * 0.85 = 68.0` is killed by any conflict penalty (`-12`) or AI opposition (`-10`).
  - During `REGIME_HIGH_VOLATILITY`, `box_height <= 2.8 * ATR` is rarely satisfied.

### 2.6 `CStructureStrategy` (`Include/Strategy/Structure.mqh`)
- **Current Logic**:
  - 2-bar fractal swing high/low (`[3..47]`), recent FVG (`[1..3]`), BOS/CHoCH or Liquidity Sweep on bar `[1]`, requiring `events >= 2` and `(BOS || Sweep)` and HTF not both opposing.
  - Raw score: `65.0 + (events >= 3 ? 8.0 : 4.0) + (mtf_aligned ? 6.0 : 0.0)`.
- **Starvation Causes (`QS-01`)**:
  - A 2-event unaligned setup (`69.0`) is pushed below `65.0` (`CONF_OBSERVE`) whenever `has_conflict` (`-12.0`) or `ai_oppose` (`-10.0`) triggers.

### 2.7 `CSignalCoordinator` (`Include/Strategy/Signal.mqh`) & `RunCycle` (`OmniBrain_MAAT.mq5` / `OmniBrain_BTC.mq5`)
- **Score Multiplication vs Ranking**: `cand.score = cand.score * weight` shrinks valid setups below `65.0` instead of using `weight` to rank candidates.
- **Conflict Penalty**: `has_conflict` (`buy_count > 0 && sell_count > 0`) applies `-12.0` even when `MeanReversion` fades a range extreme opposite to a `Breakout` or `Structure` signal.
- **Silent Rejections (`QS-04`)**: Individual strategies return `false` without a reason; `CONF_OBSERVE` leaves `out_signal.rationale` untagged; `RunCycle` ignores `g_signal.Evaluate()` return and does not log `CValidator::ValidateSignal` or `g_risk.ValidateNewEntry` rejections (`rg_entry.block_code`) via `g_logger`.

---

## 3. Exact Proposed Phase 3 Fixes

### 3.1 `Include/Strategy/Signal.mqh`
1. **Separate Ranking Weight from Confidence**:
   - Compute `ranking_score = cand.score * weight` for choosing `best_buy` / `best_sell` / `chosen`, while keeping `cand.score` (or applying a bounded weight adjustment `+- (weight - 1.0) * 10.0`, clamped `[0, 100]`) as the setup confidence so `weight = 0.65..0.95` slightly favors preferred strategies without permanently locking out valid setups below `65.0`.
   - Still skip strategies when `weight <= 0.0` (e.g., `MR` on `BTC`/`XAG`).
2. **Exempt `MeanReversion` vs `Breakout`/`Structure` Conflict**:
   - Only apply the `-12.0` conflict penalty when **directional/trend-following** families disagree (`Trend`/`Breakout`/`Structure` vs each other), not when `MeanReversion` fades a boundary against a `Breakout`/`Structure` signal.
3. **Observability (`QS-04`)**:
   - Track per-strategy rejection reason strings (e.g., `Trend:NO_PULLBACK`, `MR:EXP_R_LOW`) and include a compact summary in `out_signal.rationale` when `NO_SETUP`.
   - Prefix `out_signal.rationale` with `StringFormat("OBSERVE (conf=%.1f): %s", conf, chosen.rationale)` when `band == CONF_OBSERVE`.

### 3.2 `Include/Strategy/MTF.mqh`
1. **Graceful D1/H4 Fallback**:
   - Require `m_tf` (`EntryTF` / `M5`) and `H1` to be ready (`ok_h1 && ok_entry`) as the hard minimum; treat `D1` and `H4` as **optional** when history `< 55` bars (e.g., new broker symbol or short Strategy Tester window).
   - Normalize `bull_score`/`bear_score` against `max_available_score` (or scale `aligned` threshold proportionally to available TFs) so missing `D1`/`H4` does not set `blocks_signals = true`.

### 3.3 `Include/Strategy/MeanReversion.mqh`
1. **Realistic R:R & Target Geometry (`QS-02`)**:
   - Use a dedicated mean-reversion R:R floor: `const double mr_min_r = MathMin(min_r, 1.25);` (instead of `1.8–2.0`).
   - Tighten SL to `MathMax(entry - 1.25 * atr, extreme_low - 0.25 * atr)` (symmetric for SELL) and allow TP at `bb_mid + 0.35 * (bb_upper - bb_mid)` (or `bb_mid` when `exp_r >= 1.25`) so range fades actually pass validation.

### 3.4 `Include/Strategy/Regime.mqh` & `Include/Strategy/Trend.mqh`
1. **AI Edge-Margin Gate (`QS-03`)**:
   - At `Regime.mqh:366`, require `ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN` before using `ai.ai_regime` as a tie-breaker.
2. **Clamp ADX Bonus (`QS-03`)**:
   - In `Trend.mqh:168, 211`, change `(regime.adx_value - 22.0) * 0.6` to `MathMax(0.0, regime.adx_value - 22.0) * 0.6` so transitional trends (`ADX < 22`) do not subtract from the base score.
3. **`HIGH_VOLATILITY` Compatibility (`QS-05`)**:
   - Allow `CTrendStrategy` to evaluate in `REGIME_HIGH_VOLATILITY` when `regime.adx_value >= 25.0` and `mtf` is aligned (with `1.25x` wider SL cap), or widen `CBreakoutStrategy` box cap to `3.2 * atr` in `HIGH_VOLATILITY`.

### 3.5 `OmniBrain_MAAT.mq5` & `OmniBrain_BTC.mq5` (Phase 3 Integration)
- In `RunCycle()`, log bar-throttled (`last_logged_bar != entry_bar_time` or block-code change) rejections from `g_signal.Evaluate()`, `CValidator::ValidateSignal()`, and `g_risk.ValidateNewEntry()` (`rg_entry.block_code`, `rg_entry.reason`) via `g_logger.Info` / `g_logger.Warn`.

---

## 4. Shared Indicator Handle Plan (36 → ≤15 Handles, Below `m_max_handles = 16`)

### 4.1 Current Handle Inventory (36 Handles per Chart)
| Module | Timeframe(s) | Indicators | Count |
|---|---|---|---|
| `CAIFeatureExtractor` (`Features.mqh:112-122`) | `M5` (7), `H1` (3) | `ATR(14)`, `EMA(20/50/200)`, `RSI(14)`, `ADX(14)`, `Bands(20,2)` + `H1` `EMA(20/50)`, `ATR(14)` | 10 |
| `CMTFAnalyzer` (`MTF.mqh:216-218`) | `D1, H4, H1, M15, M5` | `EMA(20)`, `EMA(50)`, `ATR(14)` × 5 TFs | 15 |
| `CRegimeEngine` (`Regime.mqh:157-160`) | `H1` | `ADX(14)`, `EMA(20)`, `EMA(50)`, `ATR(14)` | 4 |
| `CTrendStrategy` (`Trend.mqh:54-56`) | `M5` | `EMA(20)`, `EMA(50)`, `ATR(14)` | 3 |
| `CMeanReversionStrategy` (`MeanReversion.mqh:52-53`) | `M5` | `Bands(20,2)`, `ATR(14)` | 2 |
| `CBreakoutStrategy` (`Breakout.mqh:45`) | `M5` | `ATR(14)` | 1 |
| `CStructureStrategy` (`Structure.mqh:45`) | `M5` | `ATR(14)` | 1 |
| **Total** | | | **36** |

### 4.2 Consolidation Design (Target: 14–15 Handles `< 16`)
1. **Create `CIndicatorRegistry` (in `Include/Core/IndicatorRegistry.mqh` or `System.mqh`)**:
   - Keyed by `(ENUM_TIMEFRAMES tf, ENUM_IND_KIND kind, int p1, int p2, double d1)`.
   - Reference-counted `Acquire(...)` / `Release(...)` that calls `g_perf.RegisterHandle()` on creation and `g_perf.UnregisterHandle()` on `IndicatorRelease()` (`qa-perf` Defect #10a).
   - Eliminates all 16 exact duplicates immediately: `36 → 20` unique handles (`M5`: 7, `H1`: 4, `M15`: 3, `H4`: 3, `D1`: 3).
2. **Eliminate `iATR` Handles in `CMTFAnalyzer` (or Drop Redundant `M15` when `EntryTF == M5`)**:
   - `CMTFAnalyzer` only uses `atr_b[1]` to normalize `slope_atr = (ema_f[1] - ema_f[3]) / (2.0 * atr_b[1])` (`MTF.mqh:172`)!
   - Computing 14-bar ATR directly from `CopyRates(..., 16, rates)` inside `MTFAnalyzer::EvaluateOne()` removes **5 `iATR` handles** (`D1, H4, H1, M15, M5` — note `M5` and `H1` `iATR` are still kept once by `Features`/`Regime`/`Strategies`), bringing total unique handles to **17** (`M5`: 7, `H1`: 4, `M15`: 2, `H4`: 2, `D1`: 2).
   - Additionally, dropping `M15` from `CMTFAnalyzer` when `EntryTF == PERIOD_M5` (or computing `EMA(20/50)` on `D1/H4` from `CopyRates` 60-bar EMA loop) reduces total handles by another **2–4 handles**, landing at **13–15 total handles** — strictly below `m_max_handles = 16` with zero loss of signal fidelity.
