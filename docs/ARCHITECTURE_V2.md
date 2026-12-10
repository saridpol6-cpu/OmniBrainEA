# OmniBrainEA v2.0 — System Architecture

## 1. Architectural Principles & Hard Invariants

1. **Single-Chart Isolation (`1 Chart = 1 Symbol = 1 Magic`):** Every EA instance trades and manages only `_Symbol` with `InpMagicNumber` (or `OB_ASSET_MAGIC` in asset-locked builds). `CIdentityManager` detects `MAGIC_CONFLICT` across charts.
2. **Modular Source of Truth (`Include/` → Bundled EAs):** All core logic resides in 35+ modular headers under `Include/`. `Training/bundle_mq5.py` and `Training/make_asset_ea.py` generate standalone `.mq5` EAs (`OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5`, etc.) in topological dependency order. Never edit bundled `.mq5` files without updating `Include/` or re-bundling.
3. **Deterministic Risk Gate (`RiskGate`):** AI inference is strictly advisory. No order (entry, grid, or hedge) may bypass `CRiskGate::Evaluate()`.
4. **Idempotent Execution & Server-Truth Reconciliation:** Network/timeout errors (`TRADE_RETCODE_TIMEOUT`, `TRADE_RETCODE_CONNECTION`) never trigger blind order retries. Every order carries a unique client request tag and reconciles against server state (`PositionsTotal`, `OrdersTotal`, `HistoryDealsTotal`).
5. **VPS Resource Discipline (1 GB RAM Target):** Shared indicator handle caching (`<= 16` handles per chart), throttled diagnostics/logging, and automatic memory shedding when `TERMINAL_MEMORY_USED` approaches `m_memory_limit_mb`.

---

## 2. Layered Module Architecture

```mermaid
flowchart TB
    EA["EA Entrypoints (OmniBrain_MAAT.mq5 / OmniBrain_BTC.mq5)"]
    UI["Interface: Dashboard.mqh"]
    Diag["Diagnostics: Logger.mqh, Performance.mqh"]
    Core["Core: Contracts, System, Identity, SymbolSpec, Validator, AssetProfile, State"]
    AI["AI: ONNX, Features, Direction, Regime, Recovery, ModelTrainer"]
    Strat["Strategy: Regime, MTF, Trend, MeanReversion, Breakout, Structure, Signal"]
    Risk["Risk: Margin, Exposure, Drawdown, RiskGate, RiskManager"]
    Exec["Execution: Position, Basket, Execution, Exit"]
    Rec["Recovery: Grid, Hedge, Recovery"]

    EA --> UI
    EA --> Exec
    EA --> Risk
    EA --> Strat
    EA --> Rec
    EA --> AI
    EA --> Core
    EA --> Diag

    Exec --> Risk
    Exec --> Core
    Strat --> AI
    Strat --> Core
    Risk --> Core
    Rec --> Core
    AI --> Core
```

---

## 3. v2.0 Key Architectural Upgrades

### 3.1 Execution & Reconciliation (`Include/Execution/`)
- **Idempotent Order Tagging:** `CExecutionEngine::SendWithRetries()` generates a unique client request token embedded in `req.comment` and snapshots pre-send open positions/orders/deals.
- **Timeout/Connection Reconciliation:** On `TRADE_RETCODE_TIMEOUT`, `TRADE_RETCODE_CONNECTION`, or `OrderSend() == false`, the engine queries open positions, pending orders, and recent deals (`HistorySelect`) matching `_Symbol`, `m_magic`, and the client tag before any retry. If indeterminate, it engages `risk_mgr.SetStateUncertain(true)` (blocking new entries until reconciled).
- **Partial Fill Accounting:** `OrderResultInfo` tracks `is_partial`, `exec_ms`, and `slippage_points`; `ExecuteHedgeExitOrReduce()` decrements remaining volume by `g_last_order.filled_volume`.
- **Precision Volume & Stops:** `NormalizeVolume()` handles arbitrary `volume_step` (e.g., `0.25`), and `OpenPosition()` / retries re-validate SL/TP against `SYMBOL_TRADE_STOPS_LEVEL` and `SYMBOL_TRADE_FREEZE_LEVEL`.

### 3.2 Persistent State & Risk (`Include/Core/State.mqh`, `Include/Risk/`)
- **Dual-Layer Persistence:** `CStateManager` persists account peak equity, daily start/peak equity, server day key, drawdown emergency lock, latched Safe Mode flags, and consecutive error counts to both MT5 `GlobalVariables` (with `GlobalVariablesFlush()`) and atomic files in `MQL5/Files/`.
- **Spread Mode Resolution:** `SystemInputConfig.spread_mode` (`SPREAD_MODE_AUTO_HIST` vs `SPREAD_MODE_MANUAL`) is resolved via `ResolveEffectiveMaxSpread(cfg, profile)` without clamping auto historical limits to `InpMaxSpreadPoints`.
- **Mandatory Hedge/Grid SL & Open Risk:** `CRiskGate::Evaluate()` requires `stop_loss > 0.0` for `EXP_OP_HEDGE_ADD` and `EXP_OP_GRID_ADD`, and `CPositionTracker::CalcPositionRiskMoney()` uses ATR/notional fallback if any legacy position lacks an SL.

### 3.3 Shared Indicator Handles & VPS Performance (Phase 2 Target)
- Eliminate 36 redundant indicator handles per chart by introducing a shared handle cache keyed by `(symbol, timeframe, indicator_type, params)` and wiring `CPerformanceMonitor::RegisterHandle()` / `UnregisterHandle()`.
- Add memory-pressure shedding (`MEM_HIGH` throttled to 60s, pause non-essential dashboard/training exports) and skip `OnTimer()` `HistorySelect` when 0 positions/orders are active and state is clean.

### 3.4 AI Pipeline Integrity (Phase 2/3 Target)
- Enforce `Models/manifest.json` SHA-256 checksums and versions in `CAIManager::Init()` and `ReloadModels()`.
- Align Python training features (`ddof=0` Bollinger Bands, spread ratio) with `Include/AI/Features.mqh`, use Triple-Barrier cost-aware labeling, and enforce purged walk-forward validation gates.
