# OmniBrainEA Development History & Architecture

## 1. Baseline Snapshot (V1.6.0)

| Field | Value |
| :--- | :--- |
| **Repository URL** | `https://github.com/saridpol6-cpu/OmniBrainEA.git` |
| **Local Workspace** | `d:\Antigravity\Omnibrain\OmniBrainEA` |
| **Baseline Branch / Tag** | `main` (no git tags defined at baseline) |
| **Baseline Commit Hash** | `f423868` (`docs: add edit times to the changelog and a status block to the readme`) |
| **Development Branch** | `v2.0-dev` (created from `f423868`) |
| **Download / Audit Timestamp** | `2026-12-10T20:02+07:00` (Asia/Bangkok, UTC+7) |
| **Core EA Version** | `v1.6.0` (`#property version "1.60"`, `OB_MAAT_VERSION "1.6.0"`) |
| **Asset-Locked EA Version** | `OmniBrain_BTC.mq5` `v1.0.0` (core `v1.6.0`, `OB_ASSET_TARGET = ASSET_PICK_BTC`, `OB_ASSET_MAGIC = 20260411`) |
| **Compiled Binary Status** | `OmniBrain_MAAT.ex5` (262,896 bytes) — stale `v1.4.0` binary per `README.md`; `OmniBrain_BTC.ex5` not present |

### Recent Baseline Git History
- `f423868` — `docs: add edit times to the changelog and a status block to the readme`
- `2accf57` — `feat(v1.6.0): add per-asset EA builds with OmniBrain_BTC v1.0.0`
- `a59b06f` — `docs(v1.5.0): record the review pass and calibration details`
- `1205382` — `chore(backups): add v1.5.0 source and binary snapshots`
- `b54aa64` — `refactor(v1.5.0): simplify the AI calibration patch`

---

## 2. Full Repository File Inventory

### Root Directory
| File | Size (bytes) | Role |
| :--- | ---: | :--- |
| `.gitignore` | 192 | Git ignore rules |
| `CHANGELOG.md` | 20,058 | Version history (`v1.0.0`–`v1.6.0`) |
| `README.md` | 22,539 | Architecture, installation, and feature docs |
| `OmniBrain_MAAT.mq5` | 464,208 | Standalone bundled multi-asset EA (`v1.6.0`, 35 bundled headers) |
| `OmniBrain_MAAT.ex5` | 262,896 | Compiled binary (stale `v1.4.0` snapshot) |
| `OmniBrain_BTC.mq5` | 464,638 | Asset-locked bundled EA for BTC (`v1.0.0`, core `v1.6.0`) |

### `Include/` (35 Modular MQL5 Headers)
| Subfolder | File | Size (bytes) | Role |
| :--- | :--- | ---: | :--- |
| `Core/` | `Contracts.mqh` | 29,665 | Shared enums, structs, constants, `OB_MAAT_VERSION`, `OB_ASSET_*` macros |
| `Core/` | `System.mqh` | 6,749 | System lifecycle, terminal/environment checks |
| `Core/` | `Identity.mqh` | 4,206 | Magic number isolation & conflict detection |
| `Core/` | `SymbolSpec.mqh` | 7,572 | Symbol properties, lot/price normalization, historical spread |
| `Core/` | `Validator.mqh` | 4,967 | Input & pre-trade validation |
| `Core/` | `AssetProfile.mqh` | 27,465 | Asset picker (`BTC`, `XAU`, `XAG`, `US30`, `USOIL`), strategy weights, ATR multipliers |
| `Core/` | `State.mqh` | 8,723 | Persistent EA state (GlobalVariables / file state) |
| `Diagnostics/` | `Logger.mqh` | 6,097 | Ring buffer & file logger |
| `Diagnostics/` | `Performance.mqh` | 3,613 | Runtime performance metrics |
| `AI/` | `ONNX.mqh` | 15,335 | ONNX Runtime wrapper, model loading, manifest & calibration lookup |
| `AI/` | `Features.mqh` | 12,599 | MQL5 feature vector extraction |
| `AI/` | `Direction.mqh` | 6,888 | Direction inference adapter, temperature calibration, edge margin |
| `AI/` | `Regime.mqh` | 4,612 | AI regime classification adapter |
| `AI/` | `Recovery.mqh` | 11,948 | AI-assisted recovery scoring |
| `AI/` | `ModelTrainer.mqh` | 16,478 | In-chart training trigger, `ShellExecuteW` Python launch, hot-reload |
| `Strategy/` | `Regime.mqh` | 15,441 | Deterministic market regime filter |
| `Strategy/` | `MTF.mqh` | 9,273 | Multi-timeframe trend/bias alignment |
| `Strategy/` | `Trend.mqh` | 9,375 | Trend-following signal generator |
| `Strategy/` | `MeanReversion.mqh` | 7,788 | Mean-reversion signal generator |
| `Strategy/` | `Breakout.mqh` | 7,240 | Breakout signal generator |
| `Strategy/` | `Structure.mqh` | 9,141 | Market structure signal generator |
| `Strategy/` | `Signal.mqh` | 10,381 | `CSignalCoordinator` combining strategies + AI advisory |
| `Risk/` | `Margin.mqh` | 7,625 | Margin level & free margin checks |
| `Risk/` | `Exposure.mqh` | 6,386 | Gross/net exposure & position count limits |
| `Risk/` | `Drawdown.mqh` | 7,623 | Daily & max drawdown tracking/locks |
| `Risk/` | `RiskGate.mqh` | 11,381 | Deterministic pre-trade `RiskGate` |
| `Risk/` | `RiskManager.mqh` | 12,983 | Position sizing & risk orchestration |
| `Execution/` | `Position.mqh` | 7,839 | Position tracking & filtering (`_Symbol` + `Magic`) |
| `Execution/` | `Basket.mqh` | 3,809 | Basket PnL & aggregate position management |
| `Execution/` | `Execution.mqh` | 15,922 | Order submission, retries, slippage/spread checks |
| `Execution/` | `Exit.mqh` | 14,622 | SL/TP, breakeven, adaptive trailing stop |
| `Recovery/` | `Grid.mqh` | 22,546 | Bounded 1.0x grid recovery |
| `Recovery/` | `Hedge.mqh` | 27,395 | Cost-aware hedge recovery |
| `Recovery/` | `Recovery.mqh` | 11,742 | Recovery coordinator |
| `Interface/` | `Dashboard.mqh` | 47,633 | Dark Quant Terminal chart UI |

### `Config/`, `Models/`, `Training/`, `Tests/`, `Backups/`
| Folder | File | Size (bytes) | Role |
| :--- | :--- | ---: | :--- |
| `Config/` | `default_inputs.set` | 527 | Default Strategy Tester / chart inputs |
| `Models/` | `manifest.json` | 7,265 | Model schema v1.0.0, SHA-256 checksums, `symbol_models` |
| `Models/` | `calibration.json` | 247 | Default temperature calibration (`direction_temperature: 1.0`) |
| `Models/` | `ob_maat_direction_v1.onnx` | 16,717 | Generic direction ONNX model |
| `Models/` | `ob_maat_direction_BTCUSDm_v1.onnx` | 16,717 | BTCUSDm direction ONNX model |
| `Models/` | `ob_maat_regime_v1.onnx` | 16,980 | Generic regime ONNX model |
| `Models/` | `ob_maat_regime_BTCUSDm_v1.onnx` | 16,980 | BTCUSDm regime ONNX model |
| `Training/` | `bundle_mq5.py` | 14,614 | Bundles `Include/**/*.mqh` into `OmniBrain_MAAT.mq5` |
| `Training/` | `make_asset_ea.py` | 7,009 | Generates asset-locked EAs (e.g. `OmniBrain_BTC.mq5`) |
| `Training/` | `train_onnx.py` | 22,273 | Trains direction/regime ONNX models & calibration |
| `Training/` | `train_watcher.py` | 4,592 | Watches for Dashboard training requests |
| `Training/` | `requirements.txt` | 132 | Python dependencies |
| `Tests/` | `QA_Report.md` | 5,763 | Existing static audit & test status report |
| `Tests/` | `Test_Contracts_And_Defaults.mq5` / `.ex5` | 4,787 / 12,736 | Unit test 1 |
| `Tests/` | `Test_Identity_Spec_State.mq5` / `.ex5` | 4,762 / 19,972 | Unit test 2 |
| `Tests/` | `Test_RiskGate_And_SafeMode.mq5` / `.ex5` | 7,045 / 31,134 | Unit test 3 |
| `Tests/` | `Test_Recovery_And_ONNX.mq5` / `.ex5` | 5,673 / 57,272 | Unit test 4 |
| `Backups/` | `OmniBrain_MAAT_v1.2.0.mq5` / `.ex5` | 425,944 / 243,676 | Archived v1.2.0 snapshot |
| `Backups/` | `OmniBrain_MAAT_v1.3.0.mq5` / `.ex5` | 430,310 / 247,182 | Archived v1.3.0 snapshot |
| `Backups/` | `OmniBrain_MAAT_v1.3.0_20261210_144340.*` | 433,784 / 247,182 | Timestamped v1.3.0 snapshot |
| `Backups/` | `OmniBrain_MAAT_v1.4.0.mq5` / `.ex5` | 457,168 / 262,896 | Archived v1.4.0 snapshot |
| `Backups/` | `OmniBrain_MAAT_v1.5.0.mq5` / `.ex5` | 464,653 / 262,896 | Archived v1.5.0 snapshot |

---

## 3. Module Dependency Map

### Build & Bundling Architecture
- `OmniBrain_MAAT.mq5` and `OmniBrain_BTC.mq5` are **self-contained single-file EAs** generated by `Training/bundle_mq5.py` and `Training/make_asset_ea.py`.
- Both files inline all **35 headers** from `Include/` in topological order (`//=== BEGIN BUNDLED: ... ===` ... `//=== END BUNDLED: ... ===`), stripping `#include` directives and header guards.
- `OmniBrain_BTC.mq5` prepends 5 `#define OB_ASSET_*` macros (`OB_ASSET_EA_NAME`, `OB_ASSET_SHORT_NAME`, `OB_ASSET_VERSION`, `OB_ASSET_TARGET`, `OB_ASSET_MAGIC`) before `Include/Core/Contracts.mqh`.
- `Tests/*.mq5` directly `#include` the modular headers under `Include/`.

### Topological Dependency Graph (`Include/`)

```mermaid
flowchart TD
    Contracts["Core/Contracts.mqh"]
    System["Core/System.mqh"] --> Contracts
    Identity["Core/Identity.mqh"] --> Contracts
    SymbolSpec["Core/SymbolSpec.mqh"] --> Contracts
    State["Core/State.mqh"] --> Contracts
    Validator["Core/Validator.mqh"] --> Contracts
    Validator --> SymbolSpec
    AssetProfile["Core/AssetProfile.mqh"] --> Contracts
    AssetProfile --> SymbolSpec

    Logger["Diagnostics/Logger.mqh"] --> Contracts
    Performance["Diagnostics/Performance.mqh"] --> Contracts

    ONNX["AI/ONNX.mqh"] --> Contracts
    Features["AI/Features.mqh"] --> Contracts
    AIDir["AI/Direction.mqh"] --> Contracts
    AIDir --> ONNX
    AIReg["AI/Regime.mqh"] --> Contracts
    AIReg --> ONNX
    AIRec["AI/Recovery.mqh"] --> Contracts
    AIRec --> ONNX
    AIRec --> Features
    AIRec --> AIDir
    AIRec --> AIReg
    ModelTrainer["AI/ModelTrainer.mqh"] --> Contracts

    StratReg["Strategy/Regime.mqh"] --> Contracts
    MTF["Strategy/MTF.mqh"] --> StratReg
    Trend["Strategy/Trend.mqh"] --> MTF
    MeanRev["Strategy/MeanReversion.mqh"] --> MTF
    Breakout["Strategy/Breakout.mqh"] --> MTF
    Structure["Strategy/Structure.mqh"] --> MTF
    Signal["Strategy/Signal.mqh"] --> Trend
    Signal --> MeanRev
    Signal --> Breakout
    Signal --> Structure

    Margin["Risk/Margin.mqh"] --> Contracts
    Exposure["Risk/Exposure.mqh"] --> Contracts
    Drawdown["Risk/Drawdown.mqh"] --> Contracts
    RiskGate["Risk/RiskGate.mqh"] --> Contracts
    RiskGate --> Margin
    RiskGate --> Exposure
    RiskGate --> Drawdown
    RiskMgr["Risk/RiskManager.mqh"] --> Contracts
    RiskMgr --> Margin
    RiskMgr --> Exposure
    RiskMgr --> Drawdown
    RiskMgr --> RiskGate

    Position["Execution/Position.mqh"] --> Contracts
    Basket["Execution/Basket.mqh"] --> Contracts
    Basket --> Position
    Execution["Execution/Execution.mqh"] --> Contracts
    Execution --> RiskMgr
    Exit["Execution/Exit.mqh"] --> Contracts
    Exit --> AssetProfile
    Exit --> RiskMgr
    Exit --> Position
    Exit --> Execution

    Grid["Recovery/Grid.mqh"] --> Contracts
    Hedge["Recovery/Hedge.mqh"] --> Contracts
    Recovery["Recovery/Recovery.mqh"] --> Grid
    Recovery --> Hedge

    Dashboard["Interface/Dashboard.mqh"] --> Contracts
```

### Bundled Topological Order in `OmniBrain_MAAT.mq5` & `OmniBrain_BTC.mq5`
1. **Core**: `Contracts.mqh` → `System.mqh` → `Identity.mqh` → `SymbolSpec.mqh` → `Validator.mqh` → `AssetProfile.mqh` → `State.mqh`
2. **Diagnostics**: `Logger.mqh` → `Performance.mqh`
3. **AI**: `ONNX.mqh` → `Features.mqh` → `Direction.mqh` → `Regime.mqh` → `Recovery.mqh` → `ModelTrainer.mqh`
4. **Strategy**: `Regime.mqh` → `MTF.mqh` → `Trend.mqh` → `MeanReversion.mqh` → `Breakout.mqh` → `Structure.mqh` → `Signal.mqh`
5. **Risk**: `Margin.mqh` → `Exposure.mqh` → `Drawdown.mqh` → `RiskGate.mqh` → `RiskManager.mqh`
6. **Execution**: `Position.mqh` → `Basket.mqh` → `Execution.mqh` → `Exit.mqh`
7. **Recovery**: `Grid.mqh` → `Hedge.mqh` → `Recovery.mqh`
8. **Interface**: `Dashboard.mqh`
9. **EA Entrypoints**: Inputs, global instances, `OnInit`, `OnDeinit`, `OnTick`, `OnTimer`, `OnTradeTransaction`, `OnChartEvent` (in `OmniBrain_MAAT.mq5` / `OmniBrain_BTC.mq5`)


---

## 4. v2.0-dev Development & Remediation History (Phases 0 – 6)

### Phase 0 — Baseline Audit & Dependency Mapping (`7243d35`)
- Created `v2.0-dev` from baseline `f423868` (`main`).
- Inventoried all repository files and mapped the 35-header topological dependency graph.
- Consolidated multi-agent audit findings (`mql5-exec`, `risk-eng`, `ai-ml`, `quant-strat`, `qa-perf`) into `docs/AUDIT_REPORT.md` and `docs/DEFECT_REGISTER.md` (10 Critical Defects `DEF-001`–`DEF-010`, 16 secondary defects).

### Phase 1 — Core, Risk & Execution Safety (`6b982e7` + EA integration)
- **Files Modified:** `Include/Core/Contracts.mqh`, `Include/Core/State.mqh`, `Include/Execution/Execution.mqh`, `Include/Execution/Position.mqh`, `Include/Execution/Basket.mqh`, `Include/Risk/Drawdown.mqh`, `Include/Risk/Exposure.mqh`, `Include/Risk/RiskGate.mqh`, `Include/Risk/RiskManager.mqh`, `Include/Recovery/Grid.mqh`, `Include/Recovery/Hedge.mqh`, `OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5`.
- **Changes:** Persistent atomic drawdown/Safe Mode state (`DEF-001`), mandatory hedge/grid SL & open-risk accounting (`DEF-002`), idempotent order tagging & timeout reconciliation (`DEF-003`), `SPREAD_MODE_AUTO_HIST` resolution (`DEF-004`), volume step & partial fill fixes, account-wide exposure caps, Safe Mode hysteresis, and `docs/ARCHITECTURE_V2.md` / `docs/RISK_MANAGEMENT.md`.
- **Verification:** `MetaEditor64.exe` compiled `OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5`, and all 4 existing unit tests with 0 errors, 0 warnings.

### Phase 2 — AI Quality & Pipeline Integrity
- **Files Modified/Created:** `Training/train_onnx.py`, `Training/benchmark_models.py`, `Include/AI/Features.mqh`, `Include/AI/ONNX.mqh`, `Include/AI/Recovery.mqh`, `Include/AI/ModelTrainer.mqh`, `Models/manifest.json`, `docs/AI_MODEL_RESEARCH.md`.
- **Changes:** Purged/embargoed splits & forward-looking regime labels (`DEF-006`), Triple-Barrier cost-aware labeling (`DEF-007`), `ddof=0` BB & spread parity + `manifest.json` SHA-256 enforcement (`DEF-009`), purged walk-forward CV + OOS deployment gate (`DEF-010`), runtime drift EMAs (`DEF-011`), and `InpEntryTF` wiring (`DEF-012`).
- **Verification:** `Training/benchmark_models.py` passed all assertions (`RandomForest`: `LogLoss 1.0940`, `ECE 0.0307`, `+0.2123 R`, `PF 1.47`).

### Phase 3 — Strategy Unblocking & Handle Consolidation
- **Files Modified/Created:** `Include/Strategy/{Regime,MTF,Trend,MeanReversion,Breakout,Structure,Signal}.mqh`, `docs/STRATEGY_RESEARCH.md`, `OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5`.
- **Changes:** Ranking-only `weight_*`, graceful short-history MTF fallback, MR vs Breakout conflict exemption, MR 1.25R geometry (`DEF-005`), and shared `CopyRates` + `ComputeEMA`/`ComputeWilderATR` helpers cutting handles from **36 → 15** (`<= 16`, `DEF-010`).

### Phase 4 — Full Integration, Compilation & QA (`Tests/QA_Report.md`)
- **Files Modified/Created:** `Tests/Test_RiskGate_And_SafeMode.mq5`, `Tests/Test_V2_Defects_And_Perf.mq5`, `Tests/test_ai_pipeline.py`, `Tests/QA_Report.md`, `docs/TEST_PLAN.md`, `OmniBrain_MAAT.ex5`, `OmniBrain_BTC.ex5`.
- **Verification:** All 7 `.mq5` targets compiled with 0 errors, 0 warnings; `Tests/test_ai_pipeline.py` passed all ONNX/SHA-256/purge/parity checks; static §1–§12 invariants passed. Strategy Tester, Demo Forward Test, and live 1 GB VPS soak remain `NOT TESTED` pending active MT5 terminal/VPS.

### Phases 5 & 6 — Release Documentation, Tagging & Push
- Created `docs/TEST_RESULTS.md`, `docs/CHANGELOG.md`, `docs/RELEASE_NOTES_V2.md`; updated `docs/DEFECT_REGISTER.md` and `docs/DEVELOPMENT_HISTORY.md`.
- Tagged `v2.0.0-rc1` on `v2.0-dev`.

### `v2.0.0-rc2` — Live MT5 `BTCUSDm` AI Alignment & Packaging
- **Files Modified:** `Training/train_onnx.py`, `Training/make_asset_ea.py`, `Models/manifest.json`, `Models/ob_maat_direction_BTCUSDm_v1.onnx`, `Models/ob_maat_regime_BTCUSDm_v1.onnx`, `Models/calibration_BTCUSDm.json` (new), `OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5`, `OmniBrain_MAAT.ex5`, `OmniBrain_BTC.ex5`.
- **Changes:** Atomic `.stage_*` model export, tightened `QualityGateError` against majority-class collapse, `mt5.symbol_info(symbol).point` auto-detection, BTC-aligned `horizon=18` / `tp_atr=3.0` / `sl_atr=1.5`, fixed Python 3.11 f-string in `make_asset_ea.py`, and injected `BTCUSDm` `#property tester_file` entries into `OmniBrain_BTC.mq5`.
- **Verification:** Live MT5 `BTCUSDm` training (`rf`, `n=3975`) passed both Direction (`+0.0523 R`, `PF=1.09`, `T=1.220`) and Regime (`LogLoss=1.2095 < 1.2151`) gates; `Tests/test_ai_pipeline.py` passed; `OmniBrain_MAAT.mq5` (5,821 ms) and `OmniBrain_BTC.mq5` (5,591 ms) compiled with 0 errors, 0 warnings.

### `2026-12-11T13:55+07:00` — V2.0 AI Architecture Pivot (Offline Training + Native MQL5 Inference)
- **Git State Verified:**
  - `origin`: `https://github.com/saridpol6-cpu/OmniBrainEA.git`
  - `main`: `f423868`
  - `v2.0-dev`: `6ac1a6a` (synced with `origin/v2.0-dev`)
- **Uncommitted Working Tree Backup:** Backed up `Models/manifest.json` (19,645 bytes), `Models/calibration_US30m.json` (105 bytes), `Models/ob_maat_direction_US30m_v1.onnx` (2,422,751 bytes), and `Models/ob_maat_regime_US30m_v1.onnx` (571,790 bytes) to `Backups/uncommitted_us30m_20261211/` without discarding them.
- **New V2.0 Mandate:** **Offline Model Training + Native MQL5 Inference (NO ONNX Runtime dependency and NO Python service in Production EA)**. Production EA inference will use pure MQL5 evaluation against a central Feature Contract (`docs/MODEL_FEATURE_CONTRACT.md`) and ADR-approved native model format (`docs/AI_DEPLOYMENT_ADR.md`).

### `v2.0.0-rc3` — Native MQL5 `OBM2` Inference (Zero ONNX Runtime)
- **ADR & Contract:** Approved `docs/AI_DEPLOYMENT_ADR.md` Option C (`.obm` compact binary flat-array interpreter) and `docs/MODEL_FEATURE_CONTRACT.md` (`market_24` & `recovery_32`).
- **Files Modified:** `Include/AI/{ONNX,Direction,Regime,Recovery}.mqh`, `Training/train_onnx.py`, `Training/make_asset_ea.py`, `Models/manifest.json`, `Models/ob_maat_direction_v2.obm` (new), `Models/ob_maat_regime_v2.obm` (new), `OmniBrain_MAAT.mq5`, `OmniBrain_BTC.mq5`, `OmniBrain_MAAT.ex5`, `OmniBrain_BTC.ex5`, `Tests/test_ai_pipeline.py`, `Tests/Test_Recovery_And_ONNX.mq5`, `Tests/Test_V2_Defects_And_Perf.mq5`, `Tests/QA_Report.md`.
- **Verification:** `0` `OnnxCreate`/`OnnxRun`/`OnnxRelease` occurrences in `Include/` and `OmniBrain_*.mq5`; `Tests/test_ai_pipeline.py` passed (`parity_err = 2.39e-09` direction, `2.57e-09` regime); all 7 `.mq5` targets compiled with `0 errors, 0 warnings` (`OmniBrain_MAAT.ex5` `301,946 B`, `OmniBrain_BTC.ex5` `301,988 B`).
