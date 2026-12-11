# OmniBrain AI Multi-Asset Adaptive Trader (OB-MAAT)

Expert Advisor (EA) สำหรับ **MetaTrader 5 (MQL5)** ที่ออกแบบตามสถาปัตยกรรมเชิงสถาบัน รองรับหลายประเภทสินทรัพย์แบบปรับตัวอัตโนมัติ (Adaptive Asset Profile) ร่วมกับการประมวลผล **Local ONNX Inference** บนเครื่อง (ไม่พึ่งพา API ภายนอก) และมีระบบ **Deterministic Risk Gate** คุมความเสี่ยงอย่างเข้มงวด

---

## สถานะล่าสุด

| รายการ | ค่า |
| :--- | :--- |
| เวอร์ชัน / Branch | **v2.0.0-rc3** (`v2.0-dev`, core `v1.6.0` / `#property version "1.60"`) |
| EA แยกรายสินทรัพย์ | **`OmniBrain_BTC.mq5` v1.0.0** (core `v1.6.0`, รวม `#property tester_file` สำหรับ `OBM2` / `BTCUSDm`) |
| แก้ไขล่าสุด | **2026-12-11** (Asia/Bangkok, UTC+7) — tag `v2.0.0-rc3` |
| ไบนารี `.ex5` | **คอมไพล์ล่าสุดแล้ว (`0 errors, 0 warnings`)**: `OmniBrain_MAAT.ex5` (301,946 bytes), `OmniBrain_BTC.ex5` (301,988 bytes) |
| สถานะการทดสอบ | Static Audit (0 ONNX calls) + Compile + Python/`OBM2` Parity (`2.39e-09`) **PASS**; Strategy Tester / Demo Forward / 1 GB VPS Soak **NOT TESTED** (Gated) |

รายการอัปเดตและเวลาที่แก้ไขของทุกเวอร์ชันอยู่ใน [CHANGELOG.md](CHANGELOG.md)

---

## กฎความปลอดภัยหลัก (Hard Invariants)
- **1 กราฟ = 1 สัญลักษณ์ (`_Symbol`) = 1 EA Instance = 1 Magic Number:** เทรดและจัดการเฉพาะ `_Symbol` บนกราฟที่ติด EA เท่านั้น ไม่สแกน Market Watch และไม่ส่งคำสั่งข้ามสัญลักษณ์
- **Symbol + Magic Isolation:** กรอง Position / Order / Deal ด้วย `_Symbol` และ `InpMagicNumber` ทุกจุด (ไม่ยุ่งกับออเดอร์มือ Magic 0 หรือ EA ตัวอื่น) และตรวจจับ `MAGIC_CONFLICT` อัตโนมัติ
- **No Martingale / Bounded Recovery:** ไม่มี Martingale หรือการเพิ่ม Lot หลังขาดทุน; Grid และ Hedge **ปิดเป็นค่าเริ่มต้น (`false`)** และจำกัดขอบเขตความเสี่ยงชัดเจน
- **Deterministic Risk Gate:** AI เป็นเพียงตัวช่วยเสนอความเห็น (Advisory) ไม่สามารถข้ามขีดจำกัดความเสี่ยงของ `RiskGate` หรือ Safe Mode ได้
- **Safe Defaults:** ค่าเริ่มต้นเริ่มที่ `MODE_SCAN_ONLY` และ `InpAllowNewEntries = false`

---

## โครงสร้างโปรเจกต์

```text
OmniBrain_MAAT/
├── OmniBrain_MAAT.mq5          # ไฟล์หลัก EA แบบรวมไฟล์เดียว (Self-contained, ไม่ต้องใช้ Include/ ตอนติดตั้ง)
├── OmniBrain_MAAT.ex5          # ไบนารีที่คอมไพล์ล่าสุด (v1.4.0) — ต้องกด F7 ใหม่หลังแก้ .mqh เพื่อให้ตรงกับ v1.5.0
├── OmniBrain_BTC.mq5           # EA แยกรายสินทรัพย์ v1.0.0 (ล็อก BTC) — สร้างด้วย Training/make_asset_ea.py
├── Backups/                    # สำรองไฟล์ .mq5 / .ex5 เวอร์ชันก่อนหน้าอัตโนมัติ (เช่น v1.4.0, v1.5.0)
├── Config/
│   └── default_inputs.set      # ค่าพารามิเตอร์เริ่มต้นสำหรับ Strategy Tester / Chart
├── Include/                    # ซอร์สโค้ดแบบแยกโมดูล (ใช้พัฒนาต่อและรัน Tests/)
│   ├── Core/                   # Contracts, System, Identity, SymbolSpec, Validator, AssetProfile, State
│   ├── AI/                     # ONNX, Features, Direction, Regime, Recovery, ModelTrainer
│   ├── Strategy/               # Regime, MTF, Trend, MeanReversion, Breakout, Structure, Signal
│   ├── Risk/                   # RiskManager, RiskGate, Drawdown, Exposure, Margin
│   ├── Execution/              # Execution, Position, Basket, Exit (Adaptive Trailing Start/Stop)
│   ├── Recovery/               # Grid (1.0x), Hedge (Cost-Aware), Recovery
│   ├── Interface/              # Dashboard (Dark Quant Terminal UI ย่อ/ขยายได้ทีละส่วน)
│   └── Diagnostics/            # Logger (Ring Buffer + File Log), Performance Monitor
├── Models/
│   ├── manifest.json           # Schema v1.0.0 + SHA-256 checksums (รองรับ symbol_models; บังคับตรวจใน EA)
│   ├── ob_maat_direction_v1.onnx
│   ├── ob_maat_regime_v1.onnx
│   ├── ob_maat_*_<SYMBOL>_v1.onnx  # โมเดลเฉพาะสัญลักษณ์ (โหลดก่อนอัตโนมัติ, fallback เป็น *_v1.onnx)
│   ├── calibration.json        # ค่า temperature กลาง (ตั้งต้น `direction_temperature: 1.0` = ไม่ปรับ)
│   └── calibration_BTCUSDm.json # ค่า temperature เฉพาะ `BTCUSDm` (`direction_temperature: 1.220` จาก live MT5 RF)
├── Training/
│   ├── train_onnx.py           # สคริปต์เทรน ONNX (Purged/Embargoed + Triple-Barrier + OOS Quality Gate + Atomic Staging)
│   ├── train_watcher.py        # Watcher รับคำสั่งเทรนจากปุ่ม TRAIN MODEL บน Dashboard
│   ├── benchmark_models.py     # Benchmark เปรียบเทียบ MLP / HistGB / RF และตรวจความสอดคล้องฟีเจอร์
│   ├── bundle_mq5.py           # สคริปต์รวม Include/**/*.mqh เป็น OmniBrain_MAAT.mq5 ไฟล์เดียว
│   ├── make_asset_ea.py        # สร้าง EA แยกรายสินทรัพย์ (OmniBrain_BTC.mq5 ฯลฯ) พร้อม tester_file เฉพาะสัญลักษณ์
│   └── requirements.txt        # แพ็กเกจ Python สำหรับเทรนโมเดล
├── docs/                       # เอกสารสถาปัตยกรรม, Audit, Defect Register, Test Plan/Results และ Release Notes v2.0
└── Tests/
    ├── QA_Report.md            # รายงานตรวจสอบ Static Audit และสถานะการทดสอบ (v2.0-dev)
    ├── test_ai_pipeline.py     # ชุดทดสอบ Python ONNX / SHA-256 / Purge / ddof=0 parity
    └── Test_*.mq5 / *.ex5      # สคริปต์ MQL5 Unit Tests (5 ชุด รวม Test_V2_Defects_And_Perf.mq5)
```

---

## วิธีติดตั้งและใช้งานใน MetaTrader 5

> `OmniBrain_MAAT.mq5` เป็นไฟล์ EA แบบรวมระบบเป็นไฟล์เดียวแล้ว (ยกเว้นไฟล์โมเดลใน `Models/`) จึงติดตั้งง่ายมาก:

1. เปิด MT5 → เมนู **File → Open Data Folder**
2. คัดลอก `OmniBrain_MAAT.mq5` (และ/หรือ `OmniBrain_MAAT.ex5`) ไปวางที่:
   `MQL5\Experts\OmniBrain_MAAT\`
   - หากใช้ EA แยกรายสินทรัพย์ ให้คัดลอก `OmniBrain_BTC.mq5` แทน (หรือวางทั้งสองไฟล์ในโฟลเดอร์เดียวกัน)
3. คัดลอกไฟล์ใน `Models/` (`ob_maat_direction_v1.onnx`, `ob_maat_regime_v1.onnx`, `manifest.json`, `calibration.json`) ไปวางที่:
   `MQL5\Files\Models\` *(และแนะนำให้วางสำเนาไว้ที่ `Terminal\Common\Files\Models\` ด้วย)*
4. ใน MT5 กดคลิกขวาที่ **Expert Advisors** ใน Navigator → **Refresh**
5. หากต้องการคอมไพล์ใหม่: กด **F4** เปิด MetaEditor → เปิด `OmniBrain_MAAT.mq5` → กด **F7 (Compile)**

### ฟีเจอร์เด่นด้าน AI Quality (v1.5.0)
- **Probability Calibration:** `train_onnx.py` หา temperature ที่ลด LogLoss บน validation set (grid 0.20–4.00) แล้วเขียน `Models/calibration_<SYMBOL>.json` (มีคีย์ `direction_temperature` คีย์เดียว; ตัวเลข Brier/ECE/regime temperature อยู่ใน `manifest.json`); EA ปรับ probability ให้ตรงกับความมั่นใจจริงก่อนใช้งาน และ clamp T ให้อยู่ในช่วง `OB_AI_CALIBRATION_MIN_T`–`OB_AI_CALIBRATION_MAX_T` ที่ `CAIDirectionAdapter::Init()` จุดเดียว — ไม่มีไฟล์ = ใช้ `1.0` (พฤติกรรมเดิม)
- **Decisive-AI Gate:** AI มีผลต่อ confidence เฉพาะเมื่อ top-1 probability ห่างจาก top-2 อย่างน้อย 10% (`OB_AI_MIN_EDGE_MARGIN`) — ลดสัญญาณหลอกจากโมเดลที่ไม่มั่นใจ
- **Validation Report:** รายงาน Test Brier, Top-label ECE และ Majority-class baseline ใน console/`train_status.json`

---

## EA แยกรายสินทรัพย์ (Asset-Locked Builds)

**สรุป: ดี แต่ให้สร้างจากโค้ดชุดเดียว ไม่ควร fork ไฟล์**

ข้อดี:
- โปรไฟล์สินทรัพย์ถูกบังคับไว้ (`OB_ASSET_TARGET`) ไม่ต้องพึ่งการเดาจากชื่อ symbol
- มี Magic Number ของตัวเองต่อสินทรัพย์ ลดโอกาส `MAGIC_CONFLICT` เมื่อเปิดหลายกราฟ
- ตั้งชื่อ EA และเวอร์ชันแยกกันได้ ทำให้ติดตั้งและแจกจ่ายง่าย

ข้อเสียของการ copy ไฟล์แยก: แก้บั๊กหรือเพิ่มฟีเจอร์ต้องทำซ้ำทุกไฟล์

วิธีที่โปรเจกต์ใช้: `Training/make_asset_ea.py` รวม `Include/**/*.mqh` แล้วเติมค่าคงที่ของสินทรัพย์ไว้ต้นไฟล์ (`OB_ASSET_EA_NAME`, `OB_ASSET_SHORT_NAME`, `OB_ASSET_VERSION`, `OB_ASSET_TARGET`, `OB_ASSET_MAGIC`)

| ไฟล์ | Asset lock | Magic Number |
| :--- | :--- | :--- |
| `OmniBrain_BTC.mq5` v1.0.0 | `ASSET_PICK_BTC` | `20260411` |
| `OmniBrain_XAU.mq5` | `ASSET_PICK_XAU` | `20260412` |
| `OmniBrain_XAG.mq5` | `ASSET_PICK_XAG` | `20260413` |
| `OmniBrain_US30.mq5` | `ASSET_PICK_US30` | `20260414` |
| `OmniBrain_USOIL.mq5` | `ASSET_PICK_USOIL` | `20260415` |

### วิธีสร้างและติดตั้ง
```bash
python Training/bundle_mq5.py                 # อัปเดต OmniBrain_MAAT.mq5 จาก Include/
python Training/make_asset_ea.py --asset BTC  # สร้าง OmniBrain_BTC.mq5
```
- ไฟล์ที่ได้เป็น EA ไฟล์เดียว (self-contained) ใช้ `Models/` ชุดเดียวกับ EA หลัก
- แนบ EA กับกราฟของสินทรัพย์นั้นเท่านั้น (เช่น `BTCUSDm`) เพราะโปรไฟล์ถูกบังคับไว้
- เทรนโมเดลด้วย `--symbol` ของ symbol จริง เพื่อให้ได้ `ob_maat_*_<SYMBOL>_v1.onnx` และ `calibration_<SYMBOL>.json` ประจำสินทรัพย์
- แก้ไขโค้ดที่ `Include/**/*.mqh` หรือ `OmniBrain_MAAT.mq5` เสมอ แล้วรันคำสั่งข้างบนใหม่ ห้ามแก้ `OmniBrain_BTC.mq5` โดยตรง เพราะไฟล์นี้ถูกสร้างทับ

### ฟีเจอร์เด่นด้านการใช้งานและประสิทธิภาพ
- **Asset Picker & Research-Backed Multi-Strategy Weights:** เลือกโปรไฟล์สินทรัพย์อัตโนมัติหรือระบุเอง (`InpTargetAsset`: `BTC`, `XAU`, `XAG`, `US30`, `USOIL`) พร้อมปรับน้ำหนักกลยุทธ์ (`Trend`, `MeanReversion`, `Breakout`, `Structure`), `min_expected_r` และระยะ TP ขั้นต่ำ `>= 3.0 * spread`
- **Auto Historical Spread & Deviation:** คำนวณค่าเฉลี่ย Spread ย้อนหลังอัตโนมัติผ่าน `InpSpreadMode` และ `InpDeviationMode` (`SPREAD_MODE_AUTO_HIST` / `SPREAD_MODE_MANUAL`) เพื่อปรับ `MaxSpreadPoints` และ Execution Deviation ให้เหมาะกับโบรกเกอร์และช่วงเวลาจริง
- **Training Period, Auto-Python Launch & `\MQL5\Models\` Auto-Copy:** เลือกระยะข้อมูลเทรนได้ (`InpTrainPeriod`: `30D`/`90D`/`180D`/`365D`/`CUSTOM`), กด `TRAIN MODEL` แล้วเปิด Python เทรนอัตโนมัติเมื่ออนุญาต DLL (`InpPythonPath` / `InpTrainScriptPath`), และคัดลอกโมเดลไปยัง `Models/`, `Common\Files\Models\`, `MQL5\Models\` และ `MQL5\Files\Models\` ให้อัตโนมัติ
- **Dashboard ย่อ/ขยายได้ทีละส่วน & ปิด Grid กราฟอัตโนมัติ:** กดปุ่ม `[-]` / `[+]` ที่หัวข้อแต่ละส่วน (`MARKET`, `AI / ONNX`, `SIGNAL`, `POSITION / BASKET`, `RECOVERY`, `RISK & DRAWDOWN GATE`, `CONTROLS`) และปิด `CHART_SHOW_GRID` อัตโนมัติเมื่อเริ่มต้น EA
- **ปรับค่าอัตโนมัติตามสินทรัพย์ (Adaptive Asset Profile):** รองรับ `BTC`/Crypto (2/1/0-digit), `XAU`/`XAG`/Metals, `US30`/`NAS100`/`SPX500`/Indices, `USOIL`/Energy และ `FX` โดยปรับสเกลจุด, ATR, Spread และ **Auto-Adaptive Trailing Start / Trailing Stop** ให้อัตโนมัติ
- **เพิ่มความเร็ว Backtest:** แคชผลคำนวณระดับ Closed-Bar, ลดงาน UI/Timer/Log ใน Strategy Tester และลดการเรียก API ซ้ำต่อ tick โดยคง Logic การเทรดและการคุมความเสี่ยงเดิม 100%

### ค่าแนะนำสำหรับทดสอบใน Strategy Tester (`XAUUSDm` / ทองคำ 3 ทศนิยม)
- **Timeframe:** `M5` (สอดคล้องกับค่าเริ่มต้น `InpEntryTF = PERIOD_M5`)
- `InpTradingMode` = `MODE_DEMO`
- `InpAllowNewEntries` = `true`
- `InpONNXRequired` = `true` (หากใช้ไฟล์ `.onnx` ใน `Models/`) หรือ `false` (หากต้องการทดสอบเฉพาะ Strategy)
- `InpMaxSpreadPoints` = `500`
- `InpSlippagePoints` (`Max Deviation (Points)`) = `50`

---

## วิธีพัฒนาต่อบนคอมพิวเตอร์เครื่องอื่น

### 1. Clone โปรเจกต์
```bash
git clone https://github.com/saridpol6-cpu/OmniBrainEA.git
cd OmniBrainEA
```

### 2. รวมไฟล์และคอมไพล์ EA ด้วย MetaEditor (Command Line หรือ GUI)
```powershell
# หากแก้ไขไฟล์ใน Include/**/*.mqh ให้รวมเป็นไฟล์เดียวก่อนคอมไพล์
python Training\bundle_mq5.py
Start-Process -FilePath "C:\Program Files\MetaTrader 5 EXNESS\MetaEditor64.exe" -ArgumentList '/compile:"<PATH_TO_REPO>\OmniBrain_MAAT.mq5"','/log' -Wait
```
> หมายเหตุ: หากแก้ไขไฟล์ `.mqh` ใน `Include/` ต้องรัน `python Training\bundle_mq5.py` เพื่ออัปเดต `OmniBrain_MAAT.mq5` (สคริปต์จะสำรองเวอร์ชันเดิมลง `Backups/` และซิงค์ `OB_MAAT_VERSION` / `#property version` ให้อัตโนมัติ) แล้วคอมไพล์ใหม่ทุกครั้งเพื่อให้ `.ex5` อัปเดต

### 3. เทรนโมเดล ONNX ใหม่ผ่านปุ่ม `TRAIN MODEL` บน Dashboard หรือ CLI (Python 3.11 64-bit)
```powershell
pip install -r Training\requirements.txt

# วิธีที่ 1 (แนะนำ): เทรนจากปุ่ม TRAIN MODEL บน Dashboard ใน MT5
python Training\train_watcher.py
# เปิด MT5 แล้วกดปุ่ม TRAIN MODEL บน Dashboard -> EA จะส่งออก CSV, เทรน ONNX และ Hot-Reload อัตโนมัติ

# วิธีที่ 2: เทรนตรงผ่าน CLI จากข้อมูล MT5
python Training\train_onnx.py --symbol XAUUSDm --point 0.001 --bars 20000
```
สคริปต์จะใช้ข้อมูล `M5` + `H1` แบ่ง Train/Val/Test ตามลำดับเวลา (`60% / 20% / 20%`), ตรวจสอบด้วย `onnxruntime`, บันทึกไฟล์แยกตามสัญลักษณ์ `ob_maat_direction_<SYMBOL>_v1.onnx` และ `ob_maat_regime_<SYMBOL>_v1.onnx` ลง `Models/` (และ `Common\Files\Models\`) พร้อมอัปเดต `sha256` ใน `Models/manifest.json` ให้อัตโนมัติ (เมื่อ EA รันบนกราฟใด จะโหลดโมเดลเฉพาะสัญลักษณ์นั้นก่อน และ fallback ไปยัง `*_v1.onnx` หากยังไม่มี)

---

## ประวัติการพัฒนา (Development History)

ดูรายละเอียดเพิ่มเติมได้ที่ [CHANGELOG.md](CHANGELOG.md)

เวลาที่แก้ไขของแต่ละเวอร์ชันอยู่ในหัวข้อ “เวลาที่แก้ไข” ใน `CHANGELOG.md` (Asia/Bangkok, UTC+7)

| เวอร์ชัน / วันที่ | สรุปการเปลี่ยนแปลง |
| :--- | :--- |
| **v2.0.0-rc3** (2026-12-11) | เปลี่ยน AI Inference ใน EA เป็น **Native MQL5 `OBM2` (`.obm`) 100%** (ถอด ONNX Runtime `OnnxCreate`/`OnnxRun` ออกทั้งหมด, `parity_err = 2.39e-09`, `CryptEncode(SHA256)` + `manifest.json` v2.0.0) พร้อม `docs/AI_DEPLOYMENT_ADR.md` และ `docs/MODEL_FEATURE_CONTRACT.md` |
| **v2.0.0-rc2** (2026-12-10) | แก้ไข Critical Defects ครบทั้ง **10 ข้อ (`DEF-001`–`DEF-010`)**: Persistent DD/Safe Mode, Mandatory Hedge/Grid SL, Idempotent Execution & Timeout Reconciliation, Auto Historical Spread, Strategy Unblocking & ลด Indicator Handles (`36 → 15 <= 16`), Purged/Triple-Barrier/Manifest SHA-256 + Live `BTCUSDm` RF Training (`T=1.220`, `PF=1.09`), `Test_V2_Defects_And_Perf.mq5`, และเอกสาร `docs/` ครบชุด *(หมายเหตุ: Live Real-Money ยังถูก Gate จนกว่าจะผ่าน Strategy Tester, Demo Forward Test และ 1 GB VPS Benchmark)* |
| **v1.6.0** (2026-12-10) | เพิ่ม EA แยกรายสินทรัพย์ (`Training/make_asset_ea.py`) พร้อม `OmniBrain_BTC.mq5` v1.0.0: ค่าคงที่ `OB_ASSET_*` (ชื่อ, เวอร์ชัน, target asset, magic) กำหนดได้ตอน build โดยใช้โค้ดชุดเดียวกับ EA หลัก |
| **v1.5.0** (2026-12-10) | ปรับคุณภาพ AI/ONNX: Temperature Calibration (`Models/calibration_<SYMBOL>.json`), Decisive-AI Gate (Confidence/Edge Margin), Brier/ECE/Baseline Validation Report และ Balanced Class Weight; รอบรีวิว: clamp T ที่ `Init()` จุดเดียว, รวมบล็อก AI ใน `Signal.mqh`, แก้สูตร edge margin (top-1 − top-2) |
| **v1.0.0** (2026-12-09) | พัฒนาสถาปัตยกรรม OB-MAAT ครบทุกโมดูล (`Core`, `AI`, `Strategy`, `Risk`, `Execution`, `Recovery`, `Interface`, `Diagnostics`), คอมไพล์ผ่าน `0 errors, 0 warnings`, สร้างชุดทดสอบ MQL5 4 สคริปต์ และ `Tests/QA_Report.md` |
| **v1.0.1** (2026-12-09) | ปรับสเกล `ASSET_METALS` สำหรับทองคำ 3 ทศนิยม (`metal_scale = 6.0`, `max_atr_points = 48000.0`) แก้ปัญหา `SAFE MODE [ABNORMAL_VOL]` บน `XAUUSDm` |
| **v1.0.2** (2026-12-09) | ปรับค่าเริ่มต้น `InpEntryTF` เป็น `PERIOD_M5` และเพิ่มสคริปต์เทรน ONNX จริง (`Training/train_onnx.py`) พร้อมเทรน `ob_maat_direction_v1.onnx` และ `ob_maat_regime_v1.onnx` จากข้อมูล `XAUUSDm` 20,000 แท่ง |
| **v1.0.3** (2026-12-09) | เพิ่ม `#property tester_file` ใน `OmniBrain_MAAT.mq5` เพื่อให้ MT5 Strategy Tester โหลดไฟล์ `.onnx` และ `manifest.json` เข้า Agent Sandbox อัตโนมัติ |
| **v1.0.4** (2026-12-10) | จัดทำ `.gitignore`, `README.md` ภาษาไทย, `CHANGELOG.md` และอัปโหลดขึ้น GitHub สำหรับพัฒนาต่อข้ามเครื่อง |
| **v1.1.0** (2026-12-10) | รวมระบบเป็น `OmniBrain_MAAT.mq5` ไฟล์เดียว (`Training/bundle_mq5.py`), เพิ่มปุ่ม `TRAIN MODEL` + `train_watcher.py` + Hot-Reload ONNX และปรับปรุงความเร็ว Backtest โดยคง Logic เดิม 100% |
| **v1.2.0** (2026-12-10) | ปรับ Dashboard ให้ย่อ/ขยายได้ทีละส่วน, แก้ป้ายสถานะการเทรนให้ชัดเจน, เพิ่ม Auto-Adaptive Trailing Start/Stop ใน `Exit.mqh` และขยาย Asset Profile สำหรับ `BTC`, `XAU`, `US30`, `Energy` และ `FX` |
| **v1.3.0** (2026-12-10) | รองรับโมเดล ONNX แยกตามสัญลักษณ์ (`ob_maat_*_<SYMBOL>_v1.onnx` พร้อม fallback เป็น `*_v1.onnx`), อัปเกรดเวอร์ชัน EA เป็น `v1.3.0` (`#property version "1.30"`), เพิ่ม Version History ใน MQL5 header และระบบ Auto-Backup ลง `Backups/` ใน `bundle_mq5.py` |
| **v1.4.0** (2026-12-10) | เพิ่ม Asset Picker (`InpTargetAsset`), Strategy Weights & Worthwhile R:R gates, Auto Historical Spread & Deviation (`InpSpreadMode`/`InpDeviationMode`), `InpTrainPeriod`, Auto-Python Launch (`ShellExecuteW`), Auto-Copy ไปยัง `\MQL5\Models\` และปิด Chart Grid อัตโนมัติ |
