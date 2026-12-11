# Changelog — OmniBrain AI Multi-Asset Adaptive Trader (OB-MAAT)

## เวลาที่แก้ไข (Edit Times, Asia/Bangkok UTC+7)

| เวอร์ชัน | วันที่ | เวลาที่แก้ไข | Commit / Tag |
| :--- | :--- | :--- | :--- |
| 2.0.0-rc3 | 2026-12-11 | 14:02 | `v2.0.0-rc3` (`v2.0-dev`) |
| 2.0.0-rc2 | 2026-12-10 | 21:10 | `6347fa6` (`v2.0.0-rc2`) |
| 2.0.0-rc1 | 2026-12-10 | 20:18 | `c6c7628` (`v2.0.0-rc1`) |
| 1.6.0 | 2026-12-10 | 19:05 | `2accf57` |
| 1.5.0 | 2026-12-10 | 18:25 (แก้ล่าสุด), 18:13 (เริ่ม) | `b54aa64`, `2b953eb` |
| 1.4.0 | 2026-12-10 | 14:45 | `01040fe` |
| 1.3.0 | 2026-12-10 | 13:39 | `4451b28` |
| 1.2.0 | 2026-12-10 | 13:25 (เอกสาร), 13:06 (โค้ด) | `e4c789a`, `b9c5d5c` |
| 1.1.0 | 2026-12-10 | 13:06 | `b9c5d5c` |
| 1.0.0 – 1.0.4 | 2026-12-10 | 09:08 | `1d7a7bb` |

> เวอร์ชัน `1.0.x` ทั้งหมดอยู่ใน commit เดียวกัน จึงมีเวลาเดียวกัน

## [2.0.0-rc3] - 2026-12-11 (`v2.0-dev`)
### Changed & Fixed (Native MQL5 `OBM2` Inference — Zero ONNX Runtime)
- **ADR & Feature Contract (`docs/AI_DEPLOYMENT_ADR.md`, `docs/MODEL_FEATURE_CONTRACT.md`):** อนุมัติ **Option C (Compact Binary `.obm` Flat-Array + Pure MQL5 Interpreter)** และกำหนด Feature Contract 24 ฟีเจอร์ (`market_24`)
- **Zero ONNX Runtime (`Include/AI/{ONNX,Direction,Regime,Recovery}.mqh`):** ถอด `OnnxCreate`/`OnnxRun`/`OnnxRelease` ออกทั้งหมด (`0` occurrences) และใช้ `OBM2` Flat-Array Interpreter พร้อมตรวจ `SHA-256` + `manifest.json` (`v2.0.0`) + byte-size + node-bounds
- **Exporter & QA (`Training/train_onnx.py`, `Models/`, `Tests/`):** ส่งออก `ob_maat_direction_v2.obm` (`923,144 B`, `parity_err=2.39e-09`) และ `ob_maat_regime_v2.obm` (`234,584 B`, `parity_err=2.57e-09`), อัปเดต `Tests/test_ai_pipeline.py` (zero-`onnxruntime`), `Tests/Test_Recovery_And_ONNX.mq5`, `Tests/Test_V2_Defects_And_Perf.mq5`, `Tests/QA_Report.md` และคอมไพล์ `OmniBrain_MAAT.ex5` (`301,946 B`) / `OmniBrain_BTC.ex5` (`301,988 B`) ผ่าน `0 errors, 0 warnings`

## [2.0.0-rc2] - 2026-12-10 (`v2.0-dev`)
### Fixed & Improved
- **Live `BTCUSDm` AI Alignment & Quality Gate (`Training/train_onnx.py`, `Models/`):** เพิ่ม Atomic `.stage_*` staging ก่อนเขียนทับ `Models/`, อ่าน `mt5.symbol_info(symbol).point` อัตโนมัติ, ปรับ `horizon=18` / `tp_atr=3.0` / `sl_atr=1.5`, เข้มงวด `QualityGateError` ป้องกัน majority-class collapse, และเทรน `BTCUSDm` (`rf`, `n=3975`) ผ่านเกณฑ์ทั้ง Direction (`33` trades, `+0.0523 R`, `PF=1.09`, `calibration_BTCUSDm.json` `T=1.220`) และ Regime (`LogLoss=1.2095 < prior 1.2151`).
- **Asset-Locked Tester Bundling (`Training/make_asset_ea.py`, `OmniBrain_BTC.mq5`):** แก้ไข Python 3.11 f-string syntax และรวม `#property tester_file` สำหรับ `ob_maat_direction_BTCUSDm_v1.onnx`, `ob_maat_regime_BTCUSDm_v1.onnx` และ `calibration_BTCUSDm.json`.
- **QA & Compilation (`MetaEditor64.exe`):** คอมไพล์ `OmniBrain_MAAT.ex5` (`297,534 bytes`) และ `OmniBrain_BTC.ex5` (`297,884 bytes`) ผ่าน `0 errors, 0 warnings`; Strategy Tester / Demo Forward / 1 GB VPS Soak ยังคงสถานะ `NOT TESTED` (Gated).

## [2.0.0-rc1] - 2026-12-10 (`v2.0-dev`)
### Fixed — Critical Defects (DEF-001 – DEF-010)
- **DEF-001 (Persistence):** `CStateManager` + `CDrawdownControl` + `CRiskManager` บันทึก/กู้คืน HWM, Daily Start/Peak Equity, Server Day (`TimeTradeServer()`), DD Emergency Lock และ Safe Mode ผ่าน `GlobalVariablesFlush()` + atomic file ใน `MQL5/Files/OmniBrain/`.
- **DEF-002 (Hedge/Grid SL & Risk):** บังคับ `stop_loss > 0.0` (`suggested_sl`) และ `stops_level` สำหรับ `EXP_OP_HEDGE_ADD` / `EXP_OP_GRID_ADD` ใน `CRiskGate::Evaluate()` พร้อม ATR/notional fallback ใน `CalcPositionRiskMoney()`.
- **DEF-003 (Idempotent Execution):** ถอด `TIMEOUT`/`CONNECTION` จาก blind retry, เพิ่ม `#<seq>` request tag และ server-state reconciliation (`PositionsTotal`/`OrdersTotal`/`HistorySelect`) + `SetStateUncertain(true)`.
- **DEF-004 (Auto Spread):** เพิ่ม `SystemInputConfig::spread_mode` และ `ResolveEffectiveMaxSpread()` ไม่ให้ `SPREAD_MODE_AUTO_HIST` ถูก clamp ที่ `50.0`.
- **DEF-005 (Strategy Unblocking):** แก้ `ConsiderCandidate()` ให้ใช้ `weight_*` จัดอันดับแทนการลด score ต่ำกว่า `65.0`, เพิ่ม MTF fallback, ยกเว้น `-12.0` conflict ระหว่าง `MeanReversion` กับ `Breakout`/`Structure`, และปรับ `MeanReversion` 1.25R.
- **DEF-006 / DEF-007 / DEF-009 (AI Pipeline & SHA-256):** เพิ่ม purged/embargoed splits, forward regime target, Triple-Barrier cost-aware labeling, `ddof=0` BB parity, และบังคับตรวจ `Models/manifest.json` SHA-256 ใน `CAIManager`.
- **DEF-008 / DEF-010 (QA & 1 GB VPS):** ลด Indicator Handles จาก **36 → 15** (`<= 16`), เพิ่ม memory shedding, ข้าม `OnTimer` sync เมื่อว่าง, เพิ่ม `Test_V2_Defects_And_Perf.mq5` + `Tests/test_ai_pipeline.py`, อัปเดต `Tests/QA_Report.md` และจัดทำเอกสาร `docs/` ครบ 11 ไฟล์.

## [1.6.0] - 2026-12-10 19:05
### Added
- **Per-Asset EA Builds** (`Training/make_asset_ea.py`, `OmniBrain_BTC.mq5`):
  - สคริปต์ใหม่ `make_asset_ea.py` รวม `Include/**/*.mqh` แล้วสร้าง EA แยกรายสินทรัพย์ เช่น `python Training/make_asset_ea.py --asset BTC` → `OmniBrain_BTC.mq5` v1.0.0 (core v1.6.0)
  - รองรับ 5 สินทรัพย์: `BTC`, `XAU`, `XAG`, `US30`, `USOIL` แต่ละสินทรัพย์มีชื่อ, target asset และ Magic Number ของตัวเอง (`20260411`–`20260415`)
  - สำรองไฟล์เดิมลง `Backups/` ก่อนเขียนทับ (ข้ามเมื่อเวอร์ชันเดิมเท่ากับเวอร์ชันใหม่) และตรวจว่าไม่มี `#include` ค้างในไฟล์ผลลัพธ์
- **Asset Release Overrides** (`Include/Core/Contracts.mqh`, `Include/Interface/Dashboard.mqh`, `OmniBrain_MAAT.mq5`):
  - เพิ่มแมโคร `OB_ASSET_EA_NAME`, `OB_ASSET_SHORT_NAME`, `OB_ASSET_VERSION`, `OB_ASSET_TARGET` และ `OB_ASSET_MAGIC` แบบ `#ifndef` — ถ้าไม่กำหนด EA หลักยังทำงานเป็น multi-asset เหมือนเดิม
  - `DashboardSnapshot::Reset()` และหัว Dashboard อ่านชื่อ/เวอร์ชันจาก `OB_ASSET_*` และ input `InpMagicNumber` / `InpTargetAsset` ใช้ค่าจากแมโคร

### Changed
- อัปเกรดเวอร์ชัน EA หลักเป็น `1.6.0` (`OB_MAAT_VERSION`, `#property version "1.60"`) และเพิ่ม v1.6.0 ใน Version History

### Docs
- `README.md` เพิ่มหัวข้อ “EA แยกรายสินทรัพย์” (ข้อดี/ข้อเสีย, ตาราง Magic Number, วิธี build) และอัปเดตตารางประวัติ

## [1.5.0] - 2026-12-10 18:25
### Added
- **Probability Calibration (Temperature Scaling)** (`Training/train_onnx.py`, `Include/AI/Direction.mqh`, `Include/AI/ONNX.mqh`, `Models/calibration.json`):
  - `fit_temperature()` หา temperature ที่ลด LogLoss บน validation split (grid 0.20–4.00) แล้วบันทึกเป็น `Models/calibration_<SYMBOL>.json` (คีย์ `direction_temperature` ซึ่งเป็นคีย์เดียวที่ EA อ่าน) พร้อมสำเนาไป `Common\Files\Models\` — ค่า temperature ของ regime และตัวเลข Brier/ECE เก็บใน `manifest.json`
  - EA อ่านไฟล์นี้ตอน `Init()` / `ReloadModels()` ผ่าน `CONNXModelRunner::ResolveCalibrationTemperature()` (หาไฟล์เฉพาะสัญลักษณ์ก่อน แล้ว fallback `Models/calibration.json`) และปรับความนุ่ม/คมของ probability ด้วย `CAIDirectionAdapter::Calibrate()` — ถ้าไม่มีไฟล์จะใช้ค่า `1.0` (พฤติกรรมเดิม)
- **Decisive-AI Gate (Confidence / Edge Margin)** (`Include/Core/Contracts.mqh`, `Include/AI/Direction.mqh`, `Include/AI/Recovery.mqh`, `Include/Strategy/Signal.mqh`):
  - เพิ่ม `AIStatusInfo.prob_margin`, `calibration_temp` และ getter `GetEdgeMargin()` / `GetTemperature()` (คำนวณ margin จากผลต่าง top-1 กับ top-2)
  - `CSignalCoordinator` ปรับ confidence จาก AI เฉพาะเมื่อ top-1 ห่าง top-2 อย่างน้อย `OB_AI_MIN_EDGE_MARGIN` (0.10) และใช้เกณฑ์ calibrated `OB_AI_AGREE_PROB_MIN` (0.40) / `OB_AI_OPPOSE_PROB_MIN` (0.55) — AI ที่ไม่ชัดเจนจะไม่มีผลต่อ confidence (Advisory invariant เดิมยังอยู่)
- **Model Validation Report** (`Training/train_onnx.py`, `Training/train_watcher.py`):
  - เพิ่ม Test Brier score, Top-label ECE, Majority-class baseline accuracy และเทียบ accuracy กับ baseline (เตือนเมื่อแย่กว่า baseline)
  - เพิ่ม `class_weight` แบบ balance ผ่าน `sample_weight` (ลด bias ของคลาส HOLD), ปิด `early_stopping` ภายใน training set (ไม่ใช้ข้อมูลอนาคตช่วยตัดสิน) และเพิ่ม `max_iter=300` / `n_iter_no_change=15`
  - `train_status.json` บันทึก `dir_temperature`, `reg_temperature`, `dir_brier`, `dir_ece`, `dir_baseline_acc`, `calibration_file`
- **Dashboard AI Section** (`Include/Interface/Dashboard.mqh`): เพิ่มบรรทัด `S4_L4` แสดง `Edge: x.x% (DECISIVE/AMBIGUOUS) | Calib T: x.xx`
- **Tester Sandbox** (`OmniBrain_MAAT.mq5`): เพิ่ม `#property tester_file "Models\\calibration.json"`

### Changed
- **Simplify the calibration patch (review pass)** (`Include/AI/{Direction,ONNX,Recovery}.mqh`, `Include/Strategy/Signal.mqh`, `Training/train_onnx.py`):
  - `CONNXModelRunner::ResolveCalibrationTemperature()` คืนค่าจากไฟล์ตรง ๆ ไม่ clamp แล้ว และย้ายการ clamp ช่วง `OB_AI_CALIBRATION_MIN_T`–`OB_AI_CALIBRATION_MAX_T` ไปไว้ที่ `CAIDirectionAdapter::Init()` จุดเดียว
  - รวมบล็อก AI ใน `CSignalCoordinator` เป็นบล็อกเดียวด้วย `ai_agree` / `ai_oppose` + margin gate (เดิมมีสองบล็อกซ้อนกัน) และรวม `ClearResult()` เป็นฟังก์ชันเดียว
  - ลบโค้ดที่ไม่ได้ใช้: `prob_confidence()`, `GetConfidence()`, `IsDecisive()`
  - `write_calibration_file()` เขียนเฉพาะคีย์ที่ EA อ่าน (`direction_temperature`) — ไม่มีตัวเลข metrics ในไฟล์นี้

### Fixed
- **Edge Margin Calculation** (`Include/AI/Direction.mqh`): `CAIDirectionAdapter::UpdateMargin()` เดิมใช้ `MathMin(MathMax(buy, sell), hold)` ทำให้ค่า margin ผิดเมื่อ HOLD เป็นคลาสที่ต่ำที่สุด (เช่น 0.50/0.40/0.10 ได้ 0.40 แทน 0.10) — เปลี่ยนเป็น `top-1 − top-2` ผ่านค่า `hi` / `lo` / `mid`

### Docs
- อัปเดต `README.md` (โครงสร้าง `Models/` มี `calibration*.json`, ช่วง clamp ของ T, สถานะ `.ex5`) และ `CHANGELOG.md`


## [1.4.0] - 2026-12-10 14:45
### Added
- **Asset Picker & Research-Backed Multi-Strategy Weights** (`Include/Core/Contracts.mqh`, `Include/Core/AssetProfile.mqh`, `Include/Strategy/{Signal,Trend,MeanReversion,Breakout,Structure}.mqh`, `OmniBrain_MAAT.mq5`):
  - เพิ่ม `InpTargetAsset` (`ENUM_TARGET_ASSET`: `ASSET_PICK_AUTO`, `BTC`, `XAU`, `XAG`, `US30`, `USOIL`) พร้อมตารางพารามิเตอร์เฉพาะสินทรัพย์ (SL/TP ATR multipliers, `be_trigger_r`, `trail_start_r`, `trail_dist_atr_mult`, `min_expected_r`)
  - เพิ่ม Strategy Weighting (`weight_trend`, `weight_mr`, `weight_breakout`, `weight_structure`) ข้ามกลยุทธ์ที่น้ำหนัก `<= 0.0`, คูณน้ำหนักคะแนนใน `CSignalCoordinator`, และบังคับ `expected_r >= max(1.8, profile.min_expected_r)` พร้อม `tp_dist_points >= 3.0 * spread_points`
- **Auto Historical Spread & Deviation Modes** (`Include/Core/SymbolSpec.mqh`, `Include/Core/AssetProfile.mqh`, `OmniBrain_MAAT.mq5`):
  - เพิ่ม `CSymbolSpec::ComputeHistoricalAverageSpread()` (ใช้ `CopySpread` พร้อม `CopyRates` fallback) และอินพุต `InpSpreadMode` / `InpDeviationMode` (`SPREAD_MODE_AUTO_HIST` / `SPREAD_MODE_MANUAL`) คำนวณ `max_spread_points` และ `max_slippage_points` / `recommended_deviation_points` อัตโนมัติ
- **Training Period Presets, Auto-Python Launch & `\MQL5\Models\` Auto-Copy** (`Include/AI/ModelTrainer.mqh`, `Training/train_onnx.py`, `Training/train_watcher.py`, `OmniBrain_MAAT.mq5`):
  - เพิ่ม `InpTrainPeriod` (`TRAIN_PERIOD_30D` / `90D` / `180D` / `365D` / `CUSTOM`), `InpTrainCustomM5Bars`, `InpPythonPath`, `InpTrainScriptPath`
  - เพิ่มการเรียก Python อัตโนมัติผ่าน `ShellExecuteW` (`shell32.dll` เมื่ออนุญาต DLL และไม่อยู่ใน Tester) และรองรับ `--once` ใน `train_watcher.py`
  - คัดลอกไฟล์ `.onnx` และ `manifest.json` ไปยัง repo `Models/`, `Common/Files/Models/`, `<TERMINAL_DATA_PATH>\MQL5\Models\` และ `<TERMINAL_DATA_PATH>\MQL5\Files\Models\` อัตโนมัติ
- **Clean Chart Grid Off** (`OmniBrain_MAAT.mq5`):
  - ปิดเส้นตารางกราฟ (`CHART_SHOW_GRID = false`) อัตโนมัติใน `OnInit()` (ยกเว้น non-visual Tester)

## [1.3.0] - 2026-12-10 13:39
### Added
- **Per-Asset / Per-Symbol ONNX Model Naming & Fallback** (`Include/AI/ONNX.mqh`, `Include/AI/Recovery.mqh`, `Include/AI/ModelTrainer.mqh`, `Training/train_onnx.py`, `Training/train_watcher.py`):
  - เพิ่ม `SanitizeSymbolToken()` แปลงชื่อ `_Symbol` ให้ปลอดภัยต่อชื่อไฟล์ (แทนที่ `/\:*?"<>| ` เป็น `_`)
  - บันทึกไฟล์โมเดลแยกตามสัญลักษณ์เป็น `Models/ob_maat_direction_<SYMBOL>_v1.onnx` และ `Models/ob_maat_regime_<SYMBOL>_v1.onnx` (ทั้งใน `Models/` และ `Common/Files/Models/`) พร้อมอัปเดต `symbol_models` ใน `Models/manifest.json` และข้อมูลไฟล์ + SHA-256 ใน `train_status.json`
  - `CAIManager::Init()` และ `CAIManager::ReloadModels()` ค้นหาไฟล์เฉพาะสัญลักษณ์ (`*_<SYMBOL>_v1.onnx`) ก่อน และ fallback ไปยัง `ob_maat_direction_v1.onnx` / `ob_maat_regime_v1.onnx` อัตโนมัติหากยังไม่มีไฟล์เฉพาะสัญลักษณ์
- **EA Versioning, MQL5 Header History & Auto-Backup** (`Include/Core/Contracts.mqh`, `OmniBrain_MAAT.mq5`, `Training/bundle_mq5.py`, `Backups/`):
  - อัปเกรดเวอร์ชันเป็น `1.3.0` (`OB_MAAT_VERSION "1.3.0"`, `#property version "1.30"`) พร้อมเพิ่ม Version History comments ในหัวไฟล์ `Contracts.mqh` และ `OmniBrain_MAAT.mq5`
  - เพิ่มระบบ Auto-Archive ใน `Training/bundle_mq5.py` สำรองไฟล์ `.mq5` และ `.ex5` เวอร์ชันก่อนหน้าลง `Backups/` อัตโนมัติก่อนเขียนทับ (พร้อมสำรอง `Backups/OmniBrain_MAAT_v1.2.0.mq5` และ `.ex5`) และรองรับการ re-bundle จาก `Include/**/*.mqh`

## [1.2.0] - 2026-12-10 13:25
### Added
- **Collapsible Dashboard Sections** (`Include/Interface/Dashboard.mqh`): เพิ่มปุ่ม `[-]` / `[+]` สำหรับย่อ/ขยายแต่ละส่วนแยกอิสระ (`MARKET`, `AI / ONNX`, `SIGNAL`, `POSITION / BASKET`, `RECOVERY`, `RISK & DRAWDOWN GATE`, `CONTROLS`) พร้อม `ReflowLayout()` ปรับตำแหน่ง Y อัตโนมัติไม่ให้ปุ่มด้านล่างถูกตัด
- **Auto-Adaptive Trailing Start / Stop** (`Include/Execution/Exit.mqh`, `Include/Core/AssetProfile.mqh`): เพิ่ม `AdaptiveTrailingConfig` (`use_adaptive_trailing = true`) คำนวณระยะ Trailing Start (`max(trail_start_r * 1R, trail_start_atr_mult * ATR)`), Trailing Distance และ Trailing Step อัตโนมัติตามสินทรัพย์และ ATR พร้อมตรวจ `STOPLEVEL` / `FREEZELEVEL` และ `tick_size`
- **Enhanced Multi-Asset Profiles** (`Include/Core/AssetProfile.mqh`): ขยาย `DetectAssetClass` และเพิ่ม `ComputeAssetPointScale` รองรับสเกลจุดและทศนิยมเฉพาะของ `BTC`/Crypto (2/1/0-digit, ขยายเพดาน spread clamp เป็น `100,000`), `XAU`/Metals, `US30`/`NAS100`/`SPX500`/`GER40`/Indices, `Energy` (`WTI`/`BRENT`/`NGAS`) และ `FX`

### Fixed
- **Training Button & Status Clarity** (`Include/Interface/Dashboard.mqh`, `Include/AI/ModelTrainer.mqh`): เปลี่ยนข้อความปุ่ม `TRAIN MODEL` ไม่ให้แสดง `READY (D:40%)` ที่อาจทำให้สับสนว่าค้างที่ 40% และแยกบรรทัดสถานะ `S9_TRN` (`Train: Done: DirAcc %.1f% | RegAcc %.1f%`) ออกมาแสดงผลชัดเจน

## [1.1.0] - 2026-12-10 13:06
### Added
- **Single-File `.mq5` Bundle** (`OmniBrain_MAAT.mq5`, `Training/bundle_mq5.py`): รวมโมดูล `Include/**/*.mqh` ทั้ง 35 ไฟล์เข้าเป็น `OmniBrain_MAAT.mq5` ไฟล์เดียว (แยกเฉพาะโฟลเดอร์ `Models/`) เพื่อความสะดวกในการติดตั้งและคอมไพล์บน MT5
- **Dashboard `TRAIN MODEL` & Hot-Reload System** (`Include/AI/ModelTrainer.mqh`, `Include/AI/ONNX.mqh`, `Include/AI/Recovery.mqh`, `Include/Interface/Dashboard.mqh`, `Training/train_watcher.py`): เพิ่มปุ่ม `TRAIN MODEL` และ `RELOAD AI` บน Dashboard ส่งออกแท่งเทียนปิดล่าสุด (`M5` / `H1`) ไปยัง `Common/Files/OB_MAAT/`, เทรนผ่าน `train_watcher.py` + `train_onnx.py --from-csv` (ปรับสูตร `ret_1` ให้ตรงกับ `Features.mqh`) และ Hot-Reload โมเดลเข้า EA อัตโนมัติ (บล็อกการทำงานใน Strategy Tester)

### Changed
- **Backtest Performance Optimization** (Logic เดิม 100%):
  - แคชการคำนวณระดับ Closed-Bar ตาม `iTime(_Symbol, tf, 0)` ใน `Regime.mqh`, `MTF.mqh`, `Trend.mqh`, `MeanReversion.mqh`, `Breakout.mqh` และ `Structure.mqh`
  - ข้าม `EventSetTimer(1)` ใน non-visual Tester, เพิ่ม `CDashboard::ShouldUpdate(force)` ลดการสร้าง `DashboardSnapshot` ทิ้ง, ลด `FileFlush()`/`LOG_INFO` ใน `Logger.mqh`
  - รวมการดึง `SymbolInfoTick` เป็นครั้งเดียวต่อรอบ (`GetTickMetrics`), แคช `AssetProfile`, ให้ `Exit::ManageExits` คืนค่า `bool` เพื่อ `SyncServerState()` เฉพาะเมื่อมีการแก้ไขออเดอร์จริง และแคชค่า commission ต่อ `pos_id` ใน `Hedge.mqh`

## [1.0.4] - 2026-12-10 09:08
### Added
- เพิ่ม `README.md` ภาษาไทยฉบับสมบูรณ์ (โครงสร้างโปรเจกต์, กฎความปลอดภัย, วิธีติดตั้งใน MT5, วิธีเทรน ONNX และคู่มือพัฒนาต่อบนเครื่องอื่น)
- เพิ่ม `CHANGELOG.md` บันทึกประวัติการพัฒนาตั้งแต่เริ่มต้น
- เพิ่ม `.gitignore` สำหรับไฟล์ชั่วคราวและ log ของ MT5 / Python

## [1.0.3] - 2026-12-09
### Fixed
- เพิ่ม `#property tester_file` สำหรับ `Models\ob_maat_direction_v1.onnx`, `Models\ob_maat_regime_v1.onnx` และ `Models\manifest.json` ใน `OmniBrain_MAAT.mq5` เพื่อแก้ปัญหา `SAFE MODE [ONNX_MANDATORY_FAIL]` ใน MT5 Strategy Tester Agent Sandbox
- คอมไพล์ `OmniBrain_MAAT.ex5` ใหม่ (`216,574 bytes`, `0 errors, 0 warnings`)

## [1.0.2] - 2026-12-09
### Changed
- ปรับค่าเริ่มต้น `InpEntryTF` จาก `PERIOD_M15` เป็น `PERIOD_M5` ใน `OmniBrain_MAAT.mq5` และ `Config/default_inputs.set`

### Added
- สร้าง `Training/train_onnx.py` และ `Training/requirements.txt` (Chronological split 60/20/20, `StandardScaler` + `MLPClassifier`, ONNX opset 15, ตรวจสอบด้วย `onnxruntime`)
- เทรนโมเดลจริงจากข้อมูล `XAUUSDm` (`M5` + `H1`, 20,000 แท่ง) ได้ไฟล์:
  - `Models/ob_maat_direction_v1.onnx` (`input (1,24) -> output (1,3)`, OOS Test Acc `0.3955`, LogLoss `1.1540`)
  - `Models/ob_maat_regime_v1.onnx` (`input (1,24) -> output (1,5)`, OOS Test Acc `0.9687`, LogLoss `0.0923`)
- อัปเดต `Models/manifest.json` (`models_present: true` พร้อม SHA-256 checksum จริง)

## [1.0.1] - 2026-12-09
### Fixed
- ปรับ `Include/Core/AssetProfile.mqh` เพิ่ม `metal_scale = 6.0` เมื่อ `spec.digits >= 3` เพื่อรองรับทองคำ 3 ทศนิยม (`XAUUSDm`) ที่ค่า ATR ระดับ `9,000–20,000+ points` ไม่ให้ติด `EXTREME_VOLATILITY` / `SAFE_ABNORMAL_VOL`

## [1.0.0] - 2026-12-09
### Added
- พัฒนาโครงสร้าง EA OB-MAAT ครบทุกโมดูล:
  - `Include/Core/` (`Contracts.mqh`, `System.mqh`, `Identity.mqh`, `SymbolSpec.mqh`, `Validator.mqh`, `AssetProfile.mqh`, `State.mqh`)
  - `Include/Diagnostics/` (`Logger.mqh`, `Performance.mqh`)
  - `Include/AI/` (`ONNX.mqh`, `Features.mqh`, `Direction.mqh`, `Regime.mqh`, `Recovery.mqh`)
  - `Include/Strategy/` (`Regime.mqh`, `MTF.mqh`, `Trend.mqh`, `MeanReversion.mqh`, `Breakout.mqh`, `Structure.mqh`, `Signal.mqh`)
  - `Include/Risk/` (`RiskManager.mqh`, `RiskGate.mqh`, `Drawdown.mqh`, `Exposure.mqh`, `Margin.mqh`)
  - `Include/Execution/` (`Execution.mqh`, `Position.mqh`, `Basket.mqh`, `Exit.mqh`)
  - `Include/Recovery/` (`Grid.mqh`, `Hedge.mqh`, `Recovery.mqh`)
  - `Include/Interface/` (`Dashboard.mqh` Dark Quant Terminal UI 9 ส่วน)
- แก้ไข deprecation warning `POSITION_COMMISSION` ใน `Include/Recovery/Hedge.mqh` เป็น `HistorySelectByPosition` + `DEAL_COMMISSION`
- สร้างและคอมไพล์ชุดทดสอบ `Tests/Test_*.mq5` ทั้ง 4 สคริปต์ (`0 errors, 0 warnings`) และสรุปผลใน `Tests/QA_Report.md`
