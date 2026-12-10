# OmniBrainEA v2.0 — Risk Management Specification

## 1. Risk Governance Model

Risk management in OmniBrainEA is **deterministic and non-overridable**. Neither AI signals nor strategy scores can bypass `CRiskGate::Evaluate()` or `CDrawdownControl`.

---

## 2. Drawdown Protection & Restart Persistence (`DEF-001`)

### 2.1 State Tracked
`CDrawdownControl` and `CStateManager` maintain the following critical invariants across EA reloads, terminal restarts, and VPS reboots:
- `account_peak_equity` (High-Water Mark)
- `daily_start_equity` (Server-day opening equity)
- `daily_peak_equity` (Intraday High-Water Mark)
- `last_server_day_key` (`YYYYMMDD` computed from `TimeTradeServer()`)
- `emergency_triggered` (Latched drawdown emergency lock)
- `safe_mode_latched` & `safe_mode_reason` (Latched Safe Mode flags such as `SAFE_MANUAL`, `SAFE_DD_EMERGENCY`, `SAFE_REPEATED_ERRORS`)
- `consecutive_errors` (Persisted error counter)

### 2.2 Persistence Mechanism
- **MT5 GlobalVariables:** Updated on state change and flushed immediately via `GlobalVariablesFlush()`.
- **Atomic File Backup (`MQL5/Files/`):** Written to a temporary file and atomically renamed/committed so a crash mid-write cannot corrupt risk state.
- **Account-Level Keying:** Peak equity and daily drawdown locks are keyed at the account level (`ACCOUNT_LOGIN`) so multiple charts on the same account share consistent drawdown protection.
- **Server Time Rollover:** Daily rollover uses `TimeTradeServer()` rather than `TimeCurrent()` to avoid stale-tick rollover drift.

---

## 3. Hedge & Grid Pre-Trade Risk Gating (`DEF-002`)

### 3.1 Mandatory Stop-Loss
- Every `REC_ACTION_HEDGE_OPEN` and `REC_ACTION_GRID_ADD` must compute a deterministic hard Stop-Loss (`stop_loss > 0.0`) **before** calling `CRiskGate::Evaluate()`.
- `CRiskGate::Evaluate()` rejects any `EXP_OP_NEW_ENTRY`, `EXP_OP_HEDGE_ADD`, or `EXP_OP_GRID_ADD` with `stop_loss <= 0.0`.

### 3.2 Open Risk Accounting
- `CPositionTracker::CalcPositionRiskMoney()` computes exact stop-loss risk in account currency. If any existing position (e.g., manual or legacy) has `sl <= 0.0`, it applies a conservative ATR/notional fallback so open risk is never reported as `0.0`.
- `CExposureManager::CheckNewExposure()` includes proposed hedge and grid risk against `max_open_risk_pct` (`MAX_OPEN_RISK_EXCEEDED`).

---

## 4. Account-Level Exposure, Margin & Safe Mode (`RISK-003` – `RISK-005`)

- **Account-Wide Exposure Caps:** `CExposureManager` scans all open positions across the account (not just `_Symbol + m_magic`) to enforce account-level gross/net lot and currency-group correlation limits.
- **Configurable Thresholds:** Margin (`margin_level_warn`, `margin_level_stop`, `free_margin_buffer`) and exposure limits (`max_positions`, `max_gross_lots`, `max_net_lots`, `max_open_risk_pct`) are configurable via `SystemInputConfig` / `AssetProfileConfig` rather than hardcoded.
- **Unified Safe Mode with Hysteresis:** `CSystemManager` and `CRiskManager` share a unified Safe Mode state. Transient triggers (`SAFE_ABNORMAL_SPREAD`, `SAFE_STALE_QUOTE`, `SAFE_ABNORMAL_VOL`, `SAFE_MARGIN_BREACH`) require a cooldown/hysteresis window of healthy ticks before clearing, preventing tick-by-tick flapping.
- **Spread Mode Resolution (`DEF-004`):** `ResolveEffectiveMaxSpread(cfg, profile)` uses `profile.max_spread_points` directly when `cfg.spread_mode == SPREAD_MODE_AUTO_HIST` and `profile.validated && profile.max_spread_points > 0.0`, preventing `InpMaxSpreadPoints` (`50.0`) from clamping BTC/XAU/US30.

---

## 5. Recovery Safety (`RISK-006`, `RISK-007`)

- **No Martingale:** Grid uses bounded `1.0x` sizing (`InpMaxGridLevels`); Hedge is capped by `InpMaxHedgeRatio`.
- **Primary vs Hedge Identification:** `CBasketTracker` and `CHedgeManager` identify primary vs hedge legs by oldest open time and order comment (`OB_HEDGE_OPEN`) rather than net volume comparison, preventing leg inversion under `1.0x` hedges or partial closes.
- **Grid Profile Guard:** `CGridManager::Evaluate()` validates `profile.validated && profile.max_spread_points > 0.0` before applying `profile.max_spread_points` and uses `TimeTradeServer()` for cooldowns.
