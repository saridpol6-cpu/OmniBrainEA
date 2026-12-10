# Changelog — OmniBrain AI Multi-Asset Adaptive Trader (OB-MAAT)

## [1.0.4] - 2026-12-10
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
