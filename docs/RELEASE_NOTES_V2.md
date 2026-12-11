# OmniBrainEA v2.0.0-rc3 — Release Notes

**Release Candidate:** `v2.0.0-rc3` (Branch: `v2.0-dev`, Core EA: `1.6.0`, Asset-Locked BTC EA: `1.0.0`)  
**Date:** `2026-12-11`

---

## 1. Release Highlights

`v2.0.0-rc3` resolves all **10 Critical Defects** (`DEF-001`–`DEF-010`), 16 secondary defects, and completes the **V2.0 Native MQL5 `OBM2` Inference** pivot (zero ONNX Runtime / zero Python service in Production EA):
1. **Restart-Safe Risk & Drawdown Protection (`DEF-001`):** Account peak equity, daily start/peak equity, server day key, drawdown emergency locks, and latched Safe Mode persist across EA reloads, terminal restarts, and VPS reboots via `GlobalVariablesFlush()` + atomic disk backup.
2. **Protected Hedges & Account-Level Exposure (`DEF-002`, `RISK-003`–`007`):** Mandatory hard SL (`suggested_sl`) and pre-trade open-risk gating on all hedges and grids, plus account-wide exposure scanning and Safe Mode hysteresis.
3. **Idempotent Order Execution (`DEF-003`, `DEF-004`, `EXEC-03`–`07`):** Timeout/connection errors reconcile against server state instead of blindly retrying; `SPREAD_MODE_AUTO_HIST` is no longer clamped to `50.0` points; partial fills, `0.25` volume steps, and commissions are handled accurately.
4. **Unblocked Strategy Pipeline (`DEF-005`, `QS-02`–`05`):** Removed `weight_*` score shrinking below `65.0`, added graceful short-history MTF fallback, exempted MeanReversion vs Breakout from conflict penalties, fixed MR R:R geometry, and added bar-throttled block-reason logging.
5. **Offline Training + Native MQL5 `OBM2` Inference (`DEF-006`, `DEF-007`, `DEF-009`–`012`):** Removed all `OnnxCreate`/`OnnxRun` ONNX Runtime dependencies from Production EAs; replaced with pure-MQL5 `.obm` (`OBM2`) flat-array tree evaluation (`<= 25 MB` cap, `manifest.json` SHA-256 + byte-size + node-bounds validation, `2.39e-09` parity error vs `sklearn`), purged/embargoed splits, Triple-Barrier cost-aware labels, `ddof=0` Bollinger parity, and runtime drift monitoring.
6. **1 GB RAM VPS Optimization (`DEF-008`, `DEF-010`):** Indicator handles reduced from **36 → 15** (`<= 16` ceiling) with `CPerformanceMonitor` tracking, memory-pressure dashboard shedding, and `OnTimer`/`OnTradeTransaction` optimizations.

---

## 2. Deployment Gate Notice

> [!IMPORTANT]
> **Live real-money trading is GATED until the following `NOT TESTED` runtime checks are completed on an active MT5 terminal / target VPS:**
> 1. **MQL5 Unit Test `OnStart()` Execution** in MetaTrader 5 (`Tests/Test_*.ex5`).
> 2. **Strategy Tester Real-Tick Backtest** (`BTCUSDm` M5 per `docs/TEST_PLAN.md` §5).
> 3. **Demo Forward Test** verifying order execution, hedge SL, and restart persistence.
> 4. **Windows Server 2016 1 GB RAM VPS Benchmark** confirming live `terminal64.exe` WorkingSet `< 768 MB`.
