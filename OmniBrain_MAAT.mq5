//+------------------------------------------------------------------+
//|                                               OmniBrain_MAAT.mq5 |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Single-Symbol Institutional Multi-Asset Adaptive EA      |
//|                                                                  |
//| Version History:                                                 |
//|   v1.6.0 (2026-12-10) - Per-asset EA builds: asset-locked         |
//|                         OmniBrain_BTC v1.0.0 (core v1.6.0)        |
//|   v1.5.0 (2026-12-10) - AI quality: probability calibration,     |
//|                         confidence/edge-margin gate & model     |
//|                         validation report (Brier/ECE/baseline)  |
//|   v1.4.0 (2026-12-10) - Per-asset behavior profiles (BTC/XAU/   |
//|                         XAG/US30/USOIL), historical spread &     |
//|                         deviation, strategy weights              |
//|   v1.3.0 (2026-12-10) - Per-asset/symbol ONNX model naming &     |
//|                         fallback, auto-backup & version sync     |
//|   v1.2.0 (2026-12-10) - Collapsible Dashboard, Adaptive Trailing |
//|                         & Multi-Asset Profiles (BTC/XAU/IDX/FX)  |
//|   v1.1.0 (2026-12-10) - Single-file .mq5 bundle & in-chart ONNX  |
//|                         training + hot-reload                    |
//|   v1.0.0 (2026-12-09) - Initial OB-MAAT institutional EA release |
//+------------------------------------------------------------------+
#property copyright "OB-MAAT"
#property version   "1.60"
#property strict
#property tester_file "Models\\ob_maat_direction_v2.obm"
#property tester_file "Models\\ob_maat_regime_v2.obm"
#property tester_file "Models\\manifest.json"
#property tester_file "Models\\calibration.json"

//--- Core & Diagnostics
//+------------------------------------------------------------------+
//| BUNDLED MODULES (35 headers in topological order)             |
//| EA Version: v1.6.0 (#property version 1.60)                     |
//+------------------------------------------------------------------+

//=== BEGIN BUNDLED: Include/Core/Contracts.mqh ===
//+------------------------------------------------------------------+
//|                                                    Contracts.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|                  Shared Enums, Structs, Constants & Invariants   |
//|                                                                  |
//| Version History:                                                 |
//|   v1.6.0 (2026-12-10) - Per-asset EA builds: asset-locked         |
//|                         OmniBrain_BTC v1.0.0 (core v1.6.0)        |
//|   v1.5.0 (2026-12-10) - AI quality: probability calibration,     |
//|                         confidence/edge-margin gate & model     |
//|                         validation report (Brier/ECE/baseline)  |
//|   v1.4.0 (2026-12-10) - Per-asset behavior profiles (BTC/XAU/XAG/|
//|                         US30/USOIL), historical spread &         |
//|                         deviation modes, strategy weighting &    |
//|                         worthwhile R:R gates                     |
//|   v1.3.0 (2026-12-10) - Per-asset/symbol ONNX model naming &     |
//|                         fallback, auto-backup & version sync     |
//|   v1.2.0 (2026-12-10) - Collapsible Dashboard, Adaptive Trailing |
//|                         & Multi-Asset Profiles (BTC/XAU/IDX/FX)  |
//|   v1.1.0 (2026-12-10) - Single-file .mq5 bundle & in-chart ONNX  |
//|                         training + hot-reload                    |
//|   v1.0.0 (2026-12-09) - Initial OB-MAAT institutional EA release |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Hard System Invariants & Metadata Constants                      |
//+------------------------------------------------------------------+
#define OB_MAAT_NAME                "OMNIBRAIN AI | MULTI-ASSET ADAPTIVE TRADER"
#define OB_MAAT_SHORT_NAME          "OB-MAAT"
#define OB_MAAT_VERSION             "1.6.0"

// Hard architectural invariants (cannot be overridden by AI or UI)
#define OB_INVARIANT_SINGLE_SYMBOL  true
#define OB_INVARIANT_NO_MARTINGALE  true
#define OB_GRID_MULTIPLIER_STRICT   1.0
#define OB_DEFAULT_GRID_ENABLED     false
#define OB_DEFAULT_HEDGE_ENABLED    false
#define OB_INVARIANT_AI_ADVISORY    true
#define OB_DEFAULT_MAGIC_NUMBER     20260401

// Per-asset release overrides (defined at the top of an asset-locked EA).
// Without them the EA keeps the multi-asset behaviour of OmniBrain_MAAT.mq5.
#ifndef OB_ASSET_EA_NAME
#define OB_ASSET_EA_NAME            OB_MAAT_NAME
#endif
#ifndef OB_ASSET_SHORT_NAME
#define OB_ASSET_SHORT_NAME         OB_MAAT_SHORT_NAME
#endif
#ifndef OB_ASSET_VERSION
#define OB_ASSET_VERSION            OB_MAAT_VERSION
#endif
#ifndef OB_ASSET_TARGET
#define OB_ASSET_TARGET             ASSET_PICK_AUTO
#endif
#ifndef OB_ASSET_MAGIC
#define OB_ASSET_MAGIC              OB_DEFAULT_MAGIC_NUMBER
#endif

// Memory & UI bounds for 1 GB RAM VPS safety
#define OB_MAX_LOG_RING_BUFFER      64
#define OB_MAX_ERROR_HISTORY        32
#define OB_DASHBOARD_MAX_HZ         1
#define OB_MAX_INDICATOR_BARS       500

// Confidence band thresholds
#define OB_CONF_OBSERVE_MIN         55.0
#define OB_CONF_CANDIDATE_MIN       65.0
#define OB_CONF_HIGH_MIN            75.0

// AI advisory quality gates (calibrated probabilities only)
#define OB_AI_MIN_EDGE_MARGIN       0.10   // Min gap between top-1 and top-2 probability
#define OB_AI_AGREE_PROB_MIN        0.40   // Min calibrated probability to support a setup
#define OB_AI_OPPOSE_PROB_MIN       0.55   // Min calibrated probability to penalize a setup
#define OB_AI_CALIBRATION_MIN_T     0.05   // Temperature clamp (lower = sharper)
#define OB_AI_CALIBRATION_MAX_T     5.00   // Temperature clamp (higher = flatter)

//+------------------------------------------------------------------+
//| Shared Status Vocabulary                                         |
//+------------------------------------------------------------------+
enum ENUM_SYSTEM_STATUS
{
   STATUS_ACTIVE = 0,
   STATUS_INACTIVE,
   STATUS_BLOCKED,
   STATUS_ERROR,
   STATUS_NOT_AVAILABLE,
   STATUS_NOT_VALIDATED
};

//+------------------------------------------------------------------+
//| Trading Mode                                                     |
//+------------------------------------------------------------------+
enum ENUM_TRADING_MODE
{
   MODE_SCAN_ONLY = 0,
   MODE_DEMO,
   MODE_LIVE
};

//+------------------------------------------------------------------+
//| Asset Class Classification                                       |
//+------------------------------------------------------------------+
enum ENUM_ASSET_CLASS
{
   ASSET_FOREX = 0,
   ASSET_METALS,
   ASSET_CRYPTO_CFD,
   ASSET_ENERGY,
   ASSET_INDEX_CFD,
   ASSET_STOCK_CFD,
   ASSET_GENERIC_CFD,
   ASSET_UNKNOWN
};

//+------------------------------------------------------------------+
//| Target Asset Selector (Auto-detect or Explicit Override)         |
//+------------------------------------------------------------------+
enum ENUM_TARGET_ASSET
{
   ASSET_PICK_AUTO = 0,
   ASSET_PICK_BTC,
   ASSET_PICK_XAU,
   ASSET_PICK_XAG,
   ASSET_PICK_US30,
   ASSET_PICK_USOIL
};

//+------------------------------------------------------------------+
//| Spread & Deviation Computation Mode                              |
//+------------------------------------------------------------------+
enum ENUM_SPREAD_MODE
{
   SPREAD_MODE_AUTO_HIST = 0,
   SPREAD_MODE_MANUAL
};

//+------------------------------------------------------------------+
//| Model Training Lookback Period Preset                            |
//+------------------------------------------------------------------+
enum ENUM_TRAIN_PERIOD
{
   TRAIN_PERIOD_30D = 0,
   TRAIN_PERIOD_90D,
   TRAIN_PERIOD_180D,
   TRAIN_PERIOD_365D,
   TRAIN_PERIOD_CUSTOM
};

//+------------------------------------------------------------------+
//| Market Regime Classification                                     |
//+------------------------------------------------------------------+
enum ENUM_REGIME_TYPE
{
   REGIME_UNKNOWN = 0,
   REGIME_SIDEWAY,
   REGIME_BULL_TREND,
   REGIME_BEAR_TREND,
   REGIME_HIGH_VOLATILITY,
   REGIME_ABNORMAL
};

//+------------------------------------------------------------------+
//| Signal Direction & Confidence Bands                              |
//+------------------------------------------------------------------+
enum ENUM_SIGNAL_DIRECTION
{
   DIR_NONE = 0,
   DIR_BUY,
   DIR_SELL
};

enum ENUM_CONFIDENCE_BAND
{
   CONF_HOLD = 0,       // < 55
   CONF_OBSERVE,        // 55 - 65
   CONF_CANDIDATE,      // 65 - 75
   CONF_HIGH            // > 75
};

enum ENUM_AI_RECOVERY_ACTION
{
   AI_REC_HOLD = 0,
   AI_REC_REDUCE,
   AI_REC_GRID,
   AI_REC_HEDGE,
   AI_REC_EXIT
};

//+------------------------------------------------------------------+
//| Drawdown & Safe Mode Enums                                       |
//+------------------------------------------------------------------+
enum ENUM_DD_BAND
{
   DD_NORMAL = 0,
   DD_DEFENSE,
   DD_CRITICAL,
   DD_EMERGENCY
};

enum ENUM_SAFE_MODE_REASON
{
   SAFE_NONE = 0,
   SAFE_MANUAL,
   SAFE_STALE_QUOTE,
   SAFE_MISSING_SPEC,
   SAFE_ONNX_MANDATORY_FAIL,
   SAFE_ABNORMAL_SPREAD,
   SAFE_ABNORMAL_VOL,
   SAFE_MARGIN_BREACH,
   SAFE_DD_EMERGENCY,
   SAFE_REPEATED_ERRORS,
   SAFE_STATE_UNCERTAIN,
   SAFE_MAGIC_CONFLICT,
   SAFE_MARKET_CLOSED
};

//+------------------------------------------------------------------+
//| Dashboard Control Action Requests                                |
//+------------------------------------------------------------------+
enum ENUM_UI_COMMAND
{
   UI_CMD_NONE = 0,
   UI_CMD_TOGGLE_NEW_ENTRIES,
   UI_CMD_TOGGLE_SAFE_MODE,
   UI_CMD_EMERGENCY_STOP,
   UI_CMD_TOGGLE_GRID,
   UI_CMD_TOGGLE_HEDGE,
   UI_CMD_TOGGLE_COLLAPSE,
   UI_CMD_RESET_DAILY_STATS,
   UI_CMD_TRAIN_MODEL,
   UI_CMD_RELOAD_AI
};

//+------------------------------------------------------------------+
//| Local AI Model Training Pipeline Status                          |
//+------------------------------------------------------------------+
enum ENUM_TRAIN_STATUS
{
   TRAIN_IDLE = 0,
   TRAIN_EXPORTING,
   TRAIN_WAITING_PYTHON,
   TRAIN_TRAINING,
   TRAIN_READY,
   TRAIN_ERROR,
   TRAIN_BLOCKED_TESTER
};

//+------------------------------------------------------------------+
//| Signal Structure                                                 |
//+------------------------------------------------------------------+
struct SignalStruct
{
   ENUM_SIGNAL_DIRECTION direction;
   string                strategy_name;
   string                rationale;
   string                invalidation;
   double                entry_price;
   double                stop_loss;
   double                take_profit;
   double                expected_r;
   double                confidence;          // 0.0 .. 100.0 (advisory only)
   ENUM_CONFIDENCE_BAND  confidence_band;
   ENUM_REGIME_TYPE      regime;
   bool                  mtf_aligned;
   bool                  is_valid;
   datetime              generated_at;
   datetime              bar_time;

   void Reset()
   {
      direction       = DIR_NONE;
      strategy_name   = "NONE";
      rationale       = "";
      invalidation    = "";
      entry_price     = 0.0;
      stop_loss       = 0.0;
      take_profit     = 0.0;
      expected_r      = 0.0;
      confidence      = 0.0;
      confidence_band = CONF_HOLD;
      regime          = REGIME_UNKNOWN;
      mtf_aligned     = false;
      is_valid        = false;
      generated_at    = 0;
      bar_time        = 0;
   }
};

//+------------------------------------------------------------------+
//| Symbol Specification Snapshot (Read from MT5 APIs)               |
//+------------------------------------------------------------------+
struct SymbolSpecInfo
{
   string                  symbol;
   bool                    is_valid;
   int                     digits;
   double                  point;
   double                  tick_size;
   double                  tick_value;
   double                  contract_size;
   double                  volume_min;
   double                  volume_max;
   double                  volume_step;
   int                     stops_level;
   int                     freeze_level;
   ENUM_SYMBOL_TRADE_MODE  trade_mode;
   ENUM_SYMBOL_CALC_MODE   calc_mode;
   ENUM_ACCOUNT_MARGIN_MODE margin_mode;
   string                  account_currency;
   int                     account_leverage;
   datetime                last_refresh;

   void Reset()
   {
      symbol           = "";
      is_valid         = false;
      digits           = 0;
      point            = 0.0;
      tick_size        = 0.0;
      tick_value       = 0.0;
      contract_size    = 0.0;
      volume_min       = 0.0;
      volume_max       = 0.0;
      volume_step      = 0.0;
      stops_level      = 0;
      freeze_level     = 0;
      trade_mode       = SYMBOL_TRADE_MODE_DISABLED;
      calc_mode        = SYMBOL_CALC_MODE_FOREX;
      margin_mode      = ACCOUNT_MARGIN_MODE_RETAIL_NETTING;
      account_currency = "";
      account_leverage = 0;
      last_refresh     = 0;
   }
};

//+------------------------------------------------------------------+
//| Adaptive Asset Profile Parameters (Clamped Min/Max)              |
//+------------------------------------------------------------------+
struct AssetProfileConfig
{
   ENUM_ASSET_CLASS asset_class;
   double           max_spread_points;
   double           max_spread_atr_ratio;
   double           min_atr_points;
   double           max_atr_points;
   double           default_sl_atr_mult;
   double           default_tp_atr_mult;
   double           grid_spacing_atr_mult;
   double           max_slippage_points;
   double           min_expected_r;
   double           weight_trend;
   double           weight_mr;
   double           weight_breakout;
   double           weight_structure;
   double           hist_avg_spread_points;
   double           recommended_deviation_points;
   bool             allow_overnight;
   bool             validated;

   void Reset()
   {
      asset_class                  = ASSET_UNKNOWN;
      max_spread_points            = 50.0;
      max_spread_atr_ratio         = 0.25;
      min_atr_points               = 5.0;
      max_atr_points               = 5000.0;
      default_sl_atr_mult          = 1.5;
      default_tp_atr_mult          = 2.5;
      grid_spacing_atr_mult        = 1.2;
      max_slippage_points          = 20.0;
      min_expected_r               = 1.8;
      weight_trend                 = 1.0;
      weight_mr                    = 1.0;
      weight_breakout              = 1.0;
      weight_structure             = 1.0;
      hist_avg_spread_points       = 0.0;
      recommended_deviation_points = 20.0;
      allow_overnight              = true;
      validated                    = false;
   }
};

//+------------------------------------------------------------------+
//| Position Summary (Strictly _Symbol + Magic Filtered)             |
//+------------------------------------------------------------------+
struct PositionSummary
{
   int      total_count;
   int      buy_count;
   int      sell_count;
   double   buy_volume;
   double   sell_volume;
   double   net_volume;
   double   avg_buy_price;
   double   avg_sell_price;
   double   floating_profit;
   double   floating_swap;
   double   floating_commission;
   double   net_floating_pnl;
   double   open_risk_money;
   ulong    oldest_ticket;
   ulong    newest_ticket;
   datetime last_open_time;
   datetime last_sync_time;

   void Reset()
   {
      total_count         = 0;
      buy_count           = 0;
      sell_count          = 0;
      buy_volume          = 0.0;
      sell_volume         = 0.0;
      net_volume          = 0.0;
      avg_buy_price       = 0.0;
      avg_sell_price      = 0.0;
      floating_profit     = 0.0;
      floating_swap       = 0.0;
      floating_commission = 0.0;
      net_floating_pnl    = 0.0;
      open_risk_money     = 0.0;
      oldest_ticket       = 0;
      newest_ticket       = 0;
      last_open_time      = 0;
      last_sync_time      = 0;
   }
};

//+------------------------------------------------------------------+
//| Basket Summary (Strictly _Symbol + Magic Filtered)               |
//+------------------------------------------------------------------+
struct BasketSummary
{
   bool                  is_active;
   ENUM_SIGNAL_DIRECTION primary_direction;
   int                   grid_levels;
   bool                  hedge_active;
   double                hedge_volume;
   double                total_volume;
   double                net_exposure_volume;
   double                basket_pnl;
   double                basket_dd_pct;
   double                max_basket_dd_pct;
   double                breakeven_price;
   double                target_tp_price;
   datetime              opened_at;

   void Reset()
   {
      is_active           = false;
      primary_direction   = DIR_NONE;
      grid_levels         = 0;
      hedge_active        = false;
      hedge_volume        = 0.0;
      total_volume        = 0.0;
      net_exposure_volume = 0.0;
      basket_pnl          = 0.0;
      basket_dd_pct       = 0.0;
      max_basket_dd_pct   = 0.0;
      breakeven_price     = 0.0;
      target_tp_price     = 0.0;
      opened_at           = 0;
   }
};

//+------------------------------------------------------------------+
//| Risk Gate Result                                                 |
//+------------------------------------------------------------------+
struct RiskGateResult
{
   bool         passed;
   string       reason;
   string       block_code;
   ENUM_DD_BAND dd_band;
   double       allowed_volume;
   double       estimated_margin;
   double       estimated_risk_money;
   double       estimated_risk_pct;
   datetime     evaluated_at;

   void Reset()
   {
      passed               = false;
      reason               = "NOT VALIDATED";
      block_code           = "INIT";
      dd_band              = DD_NORMAL;
      allowed_volume       = 0.0;
      estimated_margin     = 0.0;
      estimated_risk_money = 0.0;
      estimated_risk_pct   = 0.0;
      evaluated_at         = 0;
   }
};

//+------------------------------------------------------------------+
//| Order Execution Result Info                                      |
//+------------------------------------------------------------------+
struct OrderResultInfo
{
   bool     success;
   ulong    order_ticket;
   ulong    deal_ticket;
   ulong    position_ticket;
   uint     retcode;
   string   retcode_desc;
   int      last_error;
   double   requested_volume;
   double   filled_volume;
   double   requested_price;
   double   filled_price;
   double   exec_ms;
   double   slippage_points;
   bool     is_partial;
   int      retries_used;
   datetime executed_at;
   string   action_label;

   void Reset()
   {
      success          = false;
      order_ticket     = 0;
      deal_ticket      = 0;
      position_ticket  = 0;
      retcode          = 0;
      retcode_desc     = "NONE";
      last_error       = 0;
      requested_volume = 0.0;
      filled_volume    = 0.0;
      requested_price  = 0.0;
      filled_price     = 0.0;
      exec_ms          = 0.0;
      slippage_points  = 0.0;
      is_partial       = false;
      retries_used     = 0;
      executed_at      = 0;
      action_label     = "NONE";
   }
};

//+------------------------------------------------------------------+
//| AI / ONNX Runtime Status Info                                    |
//+------------------------------------------------------------------+
struct AIStatusInfo
{
   ENUM_SYSTEM_STATUS      status;
   string                  model_version;
   string                  direction_label;
   double                  prob_buy;
   double                  prob_sell;
   double                  prob_hold;
   double                  prob_margin;       // Top-1 minus Top-2 calibrated probability
   double                  calibration_temp;  // Temperature used for calibration (1.0 = raw)
   ENUM_REGIME_TYPE        ai_regime;
   ENUM_AI_RECOVERY_ACTION ai_recovery;
   double                  inference_ms;
   datetime                last_inference_at;
   string                  last_error;

   void Reset()
   {
      status            = STATUS_NOT_AVAILABLE;
      model_version     = "N/A";
      direction_label   = "HOLD";
      prob_buy          = 0.0;
      prob_sell         = 0.0;
      prob_hold         = 0.0;
      prob_margin       = 0.0;
      calibration_temp  = 1.0;
      ai_regime         = REGIME_UNKNOWN;
      ai_recovery       = AI_REC_HOLD;
      inference_ms      = 0.0;
      last_inference_at = 0;
      last_error        = "";
   }
};

//+------------------------------------------------------------------+
//| Validated System Input Config                                    |
//+------------------------------------------------------------------+
struct SystemInputConfig
{
   long              magic_number;
   ENUM_TRADING_MODE trading_mode;
   bool              allow_new_entries;
   bool              use_grid;
   bool              use_hedge;
   bool              onnx_required;
   double            risk_per_trade_pct;
   double            max_daily_dd_pct;
   double            max_total_dd_pct;
   double            max_basket_dd_pct;
   ENUM_SPREAD_MODE  spread_mode;
   double            max_spread_points;
   int               max_grid_levels;
   double            max_hedge_ratio;
   int               max_quote_age_sec;
   int               max_consecutive_errors;

   void Reset()
   {
      magic_number           = OB_DEFAULT_MAGIC_NUMBER;
      trading_mode           = MODE_SCAN_ONLY;
      allow_new_entries      = false;
      use_grid               = OB_DEFAULT_GRID_ENABLED;
      use_hedge              = OB_DEFAULT_HEDGE_ENABLED;
      onnx_required          = true;
      risk_per_trade_pct     = 0.50;
      max_daily_dd_pct       = 3.00;
      max_total_dd_pct       = 8.00;
      max_basket_dd_pct      = 4.00;
      spread_mode            = SPREAD_MODE_AUTO_HIST;
      max_spread_points      = 50.0;
      max_grid_levels        = 3;
      max_hedge_ratio        = 0.50;
      max_quote_age_sec      = 15;
      max_consecutive_errors = 5;
   }
};

//+------------------------------------------------------------------+
//| Dashboard Snapshot (Backend Source of Truth for UI)              |
//+------------------------------------------------------------------+
struct DashboardSnapshot
{
   // 1. Header
   string                ea_name;
   string                ea_version;
   string                symbol;
   string                active_timeframes;
   long                  magic_number;
   ENUM_SYSTEM_STATUS    instance_status;
   ENUM_TRADING_MODE     trading_mode;
   bool                  safe_mode;
   ENUM_SAFE_MODE_REASON safe_mode_reason;

   // 2. Status Strip
   bool                  new_entries_allowed;
   ENUM_SYSTEM_STATUS    market_status;
   ENUM_SYSTEM_STATUS    ai_status;
   ENUM_SYSTEM_STATUS    risk_gate_status;
   ENUM_SYSTEM_STATUS    execution_status;

   // 3. Market
   ENUM_ASSET_CLASS      asset_class;
   double                bid;
   double                ask;
   double                spread_points;
   double                atr_points;
   ENUM_REGIME_TYPE      regime;
   string                mtf_bias;
   int                   quote_age_sec;

   // 4. AI
   AIStatusInfo          ai;

   // 5. Signal
   SignalStruct          signal;

   // 6. Position / Basket
   PositionSummary       positions;
   BasketSummary         basket;

   // 7. Recovery
   bool                  grid_enabled;
   ENUM_SYSTEM_STATUS    grid_status;
   int                   grid_levels;
   int                   grid_max_levels;
   bool                  hedge_enabled;
   ENUM_SYSTEM_STATUS    hedge_status;
   double                hedge_volume;
   double                hedge_ratio;

   // 8. Risk
   double                balance;
   double                equity;
   double                free_margin;
   double                margin_level;
   double                daily_dd_pct;
   double                total_dd_pct;
   double                basket_dd_pct;
   ENUM_DD_BAND          dd_band;
   RiskGateResult        last_risk_gate;

   // 9. Footer & Training
   OrderResultInfo       last_order;
   datetime              last_event_time;
   string                last_error_text;
   long                  uptime_sec;
   ENUM_TRAIN_STATUS     train_status;
   string                train_status_text;

   void Reset()
   {
      ea_name             = OB_ASSET_EA_NAME;
      ea_version          = OB_ASSET_VERSION;
      symbol              = _Symbol;
      active_timeframes   = "D1/H4/H1/M15/M5";
      magic_number        = OB_DEFAULT_MAGIC_NUMBER;
      instance_status     = STATUS_NOT_VALIDATED;
      trading_mode        = MODE_SCAN_ONLY;
      safe_mode           = false;
      safe_mode_reason    = SAFE_NONE;

      new_entries_allowed = false;
      market_status       = STATUS_NOT_VALIDATED;
      ai_status           = STATUS_NOT_AVAILABLE;
      risk_gate_status    = STATUS_NOT_VALIDATED;
      execution_status    = STATUS_INACTIVE;

      asset_class         = ASSET_UNKNOWN;
      bid                 = 0.0;
      ask                 = 0.0;
      spread_points       = 0.0;
      atr_points          = 0.0;
      regime              = REGIME_UNKNOWN;
      mtf_bias            = "NEUTRAL";
      quote_age_sec       = 0;

      ai.Reset();
      signal.Reset();
      positions.Reset();
      basket.Reset();

      grid_enabled        = false;
      grid_status         = STATUS_INACTIVE;
      grid_levels         = 0;
      grid_max_levels     = 0;
      hedge_enabled       = false;
      hedge_status        = STATUS_INACTIVE;
      hedge_volume        = 0.0;
      hedge_ratio         = 0.0;

      balance             = 0.0;
      equity              = 0.0;
      free_margin         = 0.0;
      margin_level        = 0.0;
      daily_dd_pct        = 0.0;
      total_dd_pct        = 0.0;
      basket_dd_pct       = 0.0;
      dd_band             = DD_NORMAL;
      last_risk_gate.Reset();

      last_order.Reset();
      last_event_time     = 0;
      last_error_text     = "";
      uptime_sec          = 0;
      train_status        = TRAIN_IDLE;
      train_status_text   = "IDLE";
   }
};

//+------------------------------------------------------------------+
//| Shared Enum-to-String & Helper Functions                         |
//+------------------------------------------------------------------+
inline string StatusToString(const ENUM_SYSTEM_STATUS st)
{
   switch(st)
   {
      case STATUS_ACTIVE:        return "ACTIVE";
      case STATUS_INACTIVE:      return "INACTIVE";
      case STATUS_BLOCKED:       return "BLOCKED";
      case STATUS_ERROR:         return "ERROR";
      case STATUS_NOT_AVAILABLE: return "NOT AVAILABLE";
      case STATUS_NOT_VALIDATED: return "NOT VALIDATED";
      default:                   return "ERROR";
   }
}

inline string TrainStatusToString(const ENUM_TRAIN_STATUS st)
{
   switch(st)
   {
      case TRAIN_IDLE:           return "IDLE";
      case TRAIN_EXPORTING:      return "EXPORTING";
      case TRAIN_WAITING_PYTHON: return "WAITING";
      case TRAIN_TRAINING:       return "TRAINING";
      case TRAIN_READY:          return "READY";
      case TRAIN_ERROR:          return "ERROR";
      case TRAIN_BLOCKED_TESTER: return "TESTER_N/A";
      default:                   return "IDLE";
   }
}

inline string TradingModeToString(const ENUM_TRADING_MODE mode)
{
   switch(mode)
   {
      case MODE_SCAN_ONLY: return "SCAN_ONLY";
      case MODE_DEMO:      return "DEMO";
      case MODE_LIVE:      return "LIVE";
      default:             return "SCAN_ONLY";
   }
}

inline string AssetClassToString(const ENUM_ASSET_CLASS ac)
{
   switch(ac)
   {
      case ASSET_FOREX:       return "FOREX";
      case ASSET_METALS:      return "METALS";
      case ASSET_CRYPTO_CFD:  return "CRYPTO_CFD";
      case ASSET_ENERGY:      return "ENERGY";
      case ASSET_INDEX_CFD:   return "INDEX_CFD";
      case ASSET_STOCK_CFD:   return "STOCK_CFD";
      case ASSET_GENERIC_CFD: return "GENERIC_CFD";
      case ASSET_UNKNOWN:     return "UNKNOWN";
      default:                return "UNKNOWN";
   }
}

inline string RegimeToString(const ENUM_REGIME_TYPE r)
{
   switch(r)
   {
      case REGIME_SIDEWAY:         return "SIDEWAY";
      case REGIME_BULL_TREND:      return "BULL_TREND";
      case REGIME_BEAR_TREND:      return "BEAR_TREND";
      case REGIME_HIGH_VOLATILITY: return "HIGH_VOLATILITY";
      case REGIME_ABNORMAL:        return "ABNORMAL";
      case REGIME_UNKNOWN:         return "UNKNOWN";
      default:                     return "UNKNOWN";
   }
}

inline string DirectionToString(const ENUM_SIGNAL_DIRECTION d)
{
   switch(d)
   {
      case DIR_BUY:  return "BUY";
      case DIR_SELL: return "SELL";
      default:       return "HOLD";
   }
}

inline string DDBandToString(const ENUM_DD_BAND b)
{
   switch(b)
   {
      case DD_NORMAL:    return "NORMAL";
      case DD_DEFENSE:   return "DEFENSE";
      case DD_CRITICAL:  return "CRITICAL";
      case DD_EMERGENCY: return "EMERGENCY";
      default:           return "NORMAL";
   }
}

inline string SafeModeReasonToString(const ENUM_SAFE_MODE_REASON r)
{
   switch(r)
   {
      case SAFE_NONE:                return "NONE";
      case SAFE_MANUAL:              return "MANUAL";
      case SAFE_STALE_QUOTE:         return "STALE_QUOTE";
      case SAFE_MISSING_SPEC:        return "MISSING_SPEC";
      case SAFE_ONNX_MANDATORY_FAIL: return "ONNX_MANDATORY_FAIL";
      case SAFE_ABNORMAL_SPREAD:     return "ABNORMAL_SPREAD";
      case SAFE_ABNORMAL_VOL:        return "ABNORMAL_VOL";
      case SAFE_MARGIN_BREACH:       return "MARGIN_BREACH";
      case SAFE_DD_EMERGENCY:        return "DD_EMERGENCY";
      case SAFE_REPEATED_ERRORS:     return "REPEATED_ERRORS";
      case SAFE_STATE_UNCERTAIN:     return "STATE_UNCERTAIN";
      case SAFE_MAGIC_CONFLICT:      return "MAGIC_CONFLICT";
      case SAFE_MARKET_CLOSED:       return "MARKET_CLOSED";
      default:                       return "UNKNOWN";
   }
}

inline ENUM_CONFIDENCE_BAND ConfidenceToBand(const double conf)
{
   if(conf >= OB_CONF_HIGH_MIN)      return CONF_HIGH;
   if(conf >= OB_CONF_CANDIDATE_MIN) return CONF_CANDIDATE;
   if(conf >= OB_CONF_OBSERVE_MIN)   return CONF_OBSERVE;
   return CONF_HOLD;
}

inline string ConfidenceBandToString(const ENUM_CONFIDENCE_BAND b)
{
   switch(b)
   {
      case CONF_HIGH:      return "HIGH_CANDIDATE";
      case CONF_CANDIDATE: return "RISKGATE_CANDIDATE";
      case CONF_OBSERVE:   return "OBSERVE";
      default:             return "HOLD";
   }
}
//=== END BUNDLED: Include/Core/Contracts.mqh ===

//=== BEGIN BUNDLED: Include/Core/System.mqh ===
//+------------------------------------------------------------------+
//|                                                       System.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Core System Lifecycle, Safe Mode & Config Clamping       |
//+------------------------------------------------------------------+


class CSystemManager
{
private:
   SystemInputConfig     m_config;
   ENUM_SYSTEM_STATUS    m_status;
   bool                  m_safe_mode;
   ENUM_SAFE_MODE_REASON m_safe_reason;
   string                m_safe_detail;
   bool                  m_emergency_stop;
   int                   m_consecutive_errors;
   datetime              m_init_time;

   double ClampDouble(const double val, const double min_v, const double max_v) const
   {
      if(val < min_v) return min_v;
      if(val > max_v) return max_v;
      return val;
   }

   int ClampInt(const int val, const int min_v, const int max_v) const
   {
      if(val < min_v) return min_v;
      if(val > max_v) return max_v;
      return val;
   }

public:
   CSystemManager()
   {
      m_config.Reset();
      m_status             = STATUS_NOT_VALIDATED;
      m_safe_mode          = false;
      m_safe_reason        = SAFE_NONE;
      m_safe_detail        = "";
      m_emergency_stop     = false;
      m_consecutive_errors = 0;
      m_init_time          = 0;
   }

   void Init(const SystemInputConfig &raw_cfg)
   {
      m_config = raw_cfg;

      // Clamp all numeric risk & operational inputs to hard safe bounds
      if(m_config.magic_number <= 0)
         m_config.magic_number = OB_DEFAULT_MAGIC_NUMBER;

      m_config.risk_per_trade_pct     = ClampDouble(m_config.risk_per_trade_pct, 0.05, 5.0);
      m_config.max_daily_dd_pct       = ClampDouble(m_config.max_daily_dd_pct, 0.5, 20.0);
      m_config.max_total_dd_pct       = ClampDouble(m_config.max_total_dd_pct, 1.0, 50.0);
      m_config.max_basket_dd_pct      = ClampDouble(m_config.max_basket_dd_pct, 0.5, 25.0);
      m_config.max_spread_points      = ClampDouble(m_config.max_spread_points, 1.0, 10000.0);
      m_config.max_grid_levels        = ClampInt(m_config.max_grid_levels, 0, 10);
      m_config.max_hedge_ratio        = ClampDouble(m_config.max_hedge_ratio, 0.0, 1.0);
      m_config.max_quote_age_sec      = ClampInt(m_config.max_quote_age_sec, 2, 300);
      m_config.max_consecutive_errors = ClampInt(m_config.max_consecutive_errors, 1, 20);

      m_safe_mode          = false;
      m_safe_reason        = SAFE_NONE;
      m_safe_detail        = "";
      m_emergency_stop     = false;
      m_consecutive_errors = 0;
      m_init_time          = TimeCurrent();

      // Validate trading mode against actual MT5 account type
      ENUM_ACCOUNT_TRADE_MODE acct_mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
      if(m_config.trading_mode == MODE_DEMO && acct_mode == ACCOUNT_TRADE_MODE_REAL)
      {
         TriggerSafeMode(SAFE_STATE_UNCERTAIN, "MODE_DEMO selected on REAL account");
         m_status = STATUS_BLOCKED;
         return;
      }
      if(m_config.trading_mode == MODE_LIVE && acct_mode != ACCOUNT_TRADE_MODE_REAL)
      {
         // Downgrade safely to SCAN_ONLY if LIVE requested on non-real account
         m_config.trading_mode = MODE_SCAN_ONLY;
         m_config.allow_new_entries = false;
      }

      m_status = (m_config.trading_mode == MODE_SCAN_ONLY) ? STATUS_INACTIVE : STATUS_ACTIVE;
   }

   void TriggerSafeMode(const ENUM_SAFE_MODE_REASON reason, const string detail = "")
   {
      if(reason == SAFE_NONE)
         return;
      m_safe_mode   = true;
      m_safe_reason = reason;
      m_safe_detail = detail;
      m_status      = STATUS_BLOCKED;
   }

   bool ClearSafeMode(const bool force = false)
   {
      if(m_emergency_stop && !force)
         return false;
      if(m_safe_reason == SAFE_MAGIC_CONFLICT || m_safe_reason == SAFE_MISSING_SPEC)
         return false;
      m_safe_mode          = false;
      m_safe_reason        = SAFE_NONE;
      m_safe_detail        = "";
      m_consecutive_errors = 0;
      m_status = (m_config.trading_mode == MODE_SCAN_ONLY) ? STATUS_INACTIVE : STATUS_ACTIVE;
      return true;
   }

   void SetEmergencyStop(const bool active)
   {
      m_emergency_stop = active;
      if(active)
      {
         m_config.allow_new_entries = false;
         TriggerSafeMode(SAFE_MANUAL, "Emergency Stop engaged");
      }
   }

   void RecordError()
   {
      m_consecutive_errors++;
      if(m_consecutive_errors >= m_config.max_consecutive_errors)
         TriggerSafeMode(SAFE_REPEATED_ERRORS, "Consecutive execution/runtime errors exceeded limit");
   }

   void ResetErrors()
   {
      m_consecutive_errors = 0;
   }

   void SetAllowNewEntries(const bool allow) { m_config.allow_new_entries = allow; }
   void SetUseGrid(const bool use_grid)      { m_config.use_grid = use_grid; }
   void SetUseHedge(const bool use_hedge)    { m_config.use_hedge = use_hedge; }
   void SetStatus(const ENUM_SYSTEM_STATUS s){ m_status = s; }

   bool IsTradingModeLiveOrDemo() const
   {
      return (m_config.trading_mode == MODE_DEMO || m_config.trading_mode == MODE_LIVE);
   }

   bool IsTerminalTradeAllowed() const
   {
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
         return false;
      if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
         return false;
      return true;
   }

   bool IsNewEntriesAllowed() const
   {
      if(m_safe_mode || m_emergency_stop)
         return false;
      if(!IsTradingModeLiveOrDemo())
         return false;
      if(!m_config.allow_new_entries)
         return false;
      if(!IsTerminalTradeAllowed())
         return false;
      return true;
   }

   SystemInputConfig     GetConfig()            const { return m_config; }
   ENUM_SYSTEM_STATUS    GetStatus()            const { return m_status; }
   bool                  IsSafeMode()           const { return m_safe_mode; }
   ENUM_SAFE_MODE_REASON GetSafeModeReason()    const { return m_safe_reason; }
   string                GetSafeModeDetail()    const { return m_safe_detail; }
   bool                  IsEmergencyStopped()   const { return m_emergency_stop; }
   int                   GetConsecutiveErrors() const { return m_consecutive_errors; }
   long                  GetMagicNumber()       const { return m_config.magic_number; }
   ENUM_TRADING_MODE     GetTradingMode()       const { return m_config.trading_mode; }
};
//=== END BUNDLED: Include/Core/System.mqh ===

//=== BEGIN BUNDLED: Include/Core/Identity.mqh ===
//+------------------------------------------------------------------+
//|                                                     Identity.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|    Instance Identity & Duplicate Account+Symbol+Magic Guard      |
//+------------------------------------------------------------------+


class CIdentityGuard
{
private:
   long     m_account_login;
   string   m_symbol;
   long     m_magic;
   long     m_chart_id;
   string   m_gv_time_key;
   string   m_gv_chart_key;
   bool     m_owns_lock;
   bool     m_has_conflict;
   int      m_stale_lock_seconds;
   datetime m_last_heartbeat;

   double ChartIdToDouble(const long cid) const
   {
      return (double)(cid % 1000000000LL);
   }

public:
   CIdentityGuard()
   {
      m_account_login      = 0;
      m_symbol             = _Symbol;
      m_magic              = OB_DEFAULT_MAGIC_NUMBER;
      m_chart_id           = 0;
      m_gv_time_key        = "";
      m_gv_chart_key       = "";
      m_owns_lock          = false;
      m_has_conflict       = false;
      m_stale_lock_seconds = 60;
      m_last_heartbeat     = 0;
   }

   ~CIdentityGuard()
   {
      Release();
   }

   bool Init(const string symbol, const long magic, const int stale_seconds = 60)
   {
      m_account_login      = AccountInfoInteger(ACCOUNT_LOGIN);
      m_symbol             = symbol;
      m_magic              = magic;
      m_chart_id           = ChartID();
      m_stale_lock_seconds = MathMax(15, stale_seconds);
      m_owns_lock          = false;
      m_has_conflict       = false;

      string prefix  = StringFormat("OBMAAT_%I64d_%s_%I64d", m_account_login, m_symbol, m_magic);
      m_gv_time_key  = prefix + "_TS";
      m_gv_chart_key = prefix + "_CID";

      datetime now = TimeLocal();
      double my_cid = ChartIdToDouble(m_chart_id);

      if(GlobalVariableCheck(m_gv_time_key) && GlobalVariableCheck(m_gv_chart_key))
      {
         datetime existing_ts  = (datetime)GlobalVariableGet(m_gv_time_key);
         double   existing_cid = GlobalVariableGet(m_gv_chart_key);

         if(MathAbs(existing_cid - my_cid) > 0.5 && (now - existing_ts) <= m_stale_lock_seconds)
         {
            m_has_conflict = true;
            m_owns_lock    = false;
            return false;
         }
      }

      GlobalVariableSet(m_gv_time_key, (double)now);
      GlobalVariableSet(m_gv_chart_key, my_cid);
      m_owns_lock      = true;
      m_last_heartbeat = now;
      return true;
   }

   void Heartbeat()
   {
      if(!m_owns_lock || m_has_conflict)
         return;

      datetime now = TimeLocal();
      if((now - m_last_heartbeat) < 5)
         return;

      // Verify nobody else hijacked the lock
      if(GlobalVariableCheck(m_gv_chart_key))
      {
         double cid = GlobalVariableGet(m_gv_chart_key);
         if(MathAbs(cid - ChartIdToDouble(m_chart_id)) > 0.5)
         {
            m_has_conflict = true;
            m_owns_lock    = false;
            return;
         }
      }

      GlobalVariableSet(m_gv_time_key, (double)now);
      m_last_heartbeat = now;
   }

   void Release()
   {
      if(m_owns_lock && !m_has_conflict)
      {
         if(GlobalVariableCheck(m_gv_time_key))
            GlobalVariableDel(m_gv_time_key);
         if(GlobalVariableCheck(m_gv_chart_key))
            GlobalVariableDel(m_gv_chart_key);
      }
      m_owns_lock = false;
   }

   bool MatchesOrderFilter(const string order_symbol, const long order_magic) const
   {
      return (order_symbol == m_symbol && order_magic == m_magic);
   }

   bool   HasMagicConflict() const { return m_has_conflict; }
   bool   OwnsLock()         const { return m_owns_lock; }
   long   GetAccountLogin()  const { return m_account_login; }
   string GetSymbol()        const { return m_symbol; }
   long   GetMagic()         const { return m_magic; }
   long   GetChartId()       const { return m_chart_id; }
};
//=== END BUNDLED: Include/Core/Identity.mqh ===

//=== BEGIN BUNDLED: Include/Core/SymbolSpec.mqh ===
//+------------------------------------------------------------------+
//|                                                   SymbolSpec.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Real MT5 SymbolInfo* & AccountInfo* Reader (_Symbol Only)   |
//+------------------------------------------------------------------+


class CSymbolSpec
{
private:
   SymbolSpecInfo  m_spec;
   double          m_hist_avg_spread;
   datetime        m_hist_spread_bar_time;
   datetime        m_hist_spread_calc_time;
   ENUM_TIMEFRAMES m_hist_spread_tf;
   int             m_hist_spread_lookback;

public:
   CSymbolSpec()
   {
      m_spec.Reset();
      m_spec.symbol           = _Symbol;
      m_hist_avg_spread       = 0.0;
      m_hist_spread_bar_time  = 0;
      m_hist_spread_calc_time = 0;
      m_hist_spread_tf        = PERIOD_M5;
      m_hist_spread_lookback  = 0;
   }

   bool Refresh(const bool force = false)
   {
      if(!force && m_spec.is_valid && m_spec.last_refresh > 0)
      {
         const datetime now = TimeCurrent();
         if(now >= m_spec.last_refresh && (now - m_spec.last_refresh) < 5)
            return true;
      }

      m_spec.symbol           = _Symbol;
      m_spec.digits           = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      m_spec.point            = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      m_spec.tick_size        = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      m_spec.tick_value       = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      m_spec.contract_size    = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
      m_spec.volume_min       = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      m_spec.volume_max       = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      m_spec.volume_step      = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      m_spec.stops_level      = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
      m_spec.freeze_level     = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
      m_spec.trade_mode       = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
      m_spec.calc_mode        = (ENUM_SYMBOL_CALC_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_CALC_MODE);
      m_spec.margin_mode      = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
      m_spec.account_currency = AccountInfoString(ACCOUNT_CURRENCY);
      m_spec.account_leverage = (int)AccountInfoInteger(ACCOUNT_LEVERAGE);
      m_spec.last_refresh     = TimeCurrent();

      m_spec.is_valid = (m_spec.point > 0.0 &&
                         m_spec.tick_size > 0.0 &&
                         m_spec.tick_value > 0.0 &&
                         m_spec.contract_size > 0.0 &&
                         m_spec.volume_min > 0.0 &&
                         m_spec.volume_max >= m_spec.volume_min &&
                         m_spec.volume_step > 0.0 &&
                         m_spec.account_currency != "");
      return m_spec.is_valid;
   }

   SymbolSpecInfo GetSpec() const { return m_spec; }
   bool           IsValid() const { return m_spec.is_valid; }

   bool GetCurrentTick(MqlTick &tick) const
   {
      return SymbolInfoTick(_Symbol, tick);
   }

   bool GetTickMetrics(MqlTick &tick, double &out_spread_points, int &out_quote_age_sec) const
   {
      if(!SymbolInfoTick(_Symbol, tick))
      {
         out_spread_points = 0.0;
         out_quote_age_sec = 999999;
         return false;
      }
      out_spread_points = (m_spec.point > 0.0) ? ((tick.ask - tick.bid) / m_spec.point) : 0.0;
      if(tick.time <= 0)
      {
         out_quote_age_sec = 999999;
      }
      else
      {
         const long age = (long)(TimeCurrent() - tick.time);
         out_quote_age_sec = (age < 0) ? 0 : (int)age;
      }
      return true;
   }

   double GetSpreadPoints() const
   {
      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick) || m_spec.point <= 0.0)
         return 0.0;
      return (tick.ask - tick.bid) / m_spec.point;
   }

   double ComputeHistoricalAverageSpread(const ENUM_TIMEFRAMES tf = PERIOD_M5, const int lookback_bars = 500)
   {
      const int bars = MathMax(1, MathMin(lookback_bars, 2000));
      const datetime now     = TimeCurrent();
      const datetime cur_bar = iTime(_Symbol, tf, 0);

      if(m_hist_avg_spread > 0.0 &&
         m_hist_spread_tf == tf &&
         m_hist_spread_lookback == bars &&
         cur_bar > 0 && cur_bar == m_hist_spread_bar_time &&
         m_hist_spread_calc_time > 0 && now >= m_hist_spread_calc_time && (now - m_hist_spread_calc_time) < 60)
      {
         return m_hist_avg_spread;
      }

      double sum = 0.0;
      int valid_cnt = 0;

      int spreads[];
      const int copied = CopySpread(_Symbol, tf, 0, bars, spreads);
      if(copied > 0)
      {
         for(int i = 0; i < copied; i++)
         {
            if(spreads[i] > 0)
            {
               sum += (double)spreads[i];
               valid_cnt++;
            }
         }
      }

      if(valid_cnt == 0)
      {
         MqlRates rates[];
         const int r_copied = CopyRates(_Symbol, tf, 0, bars, rates);
         if(r_copied > 0)
         {
            for(int i = 0; i < r_copied; i++)
            {
               if(rates[i].spread > 0)
               {
                  sum += (double)rates[i].spread;
                  valid_cnt++;
               }
            }
         }
      }

      if(valid_cnt > 0)
      {
         m_hist_avg_spread       = sum / (double)valid_cnt;
         m_hist_spread_bar_time  = cur_bar;
         m_hist_spread_calc_time = now;
         m_hist_spread_tf        = tf;
         m_hist_spread_lookback  = bars;
      }
      else
      {
         const double cur_spread = GetSpreadPoints();
         if(cur_spread > 0.0)
            m_hist_avg_spread = cur_spread;
      }

      return m_hist_avg_spread;
   }

   double GetHistoricalAvgSpread() const
   {
      return m_hist_avg_spread;
   }

   int GetQuoteAgeSeconds() const
   {
      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick) || tick.time <= 0)
         return 999999;
      long age = (long)(TimeCurrent() - tick.time);
      return (age < 0) ? 0 : (int)age;
   }

   double NormalizePrice(const double price) const
   {
      if(!m_spec.is_valid || m_spec.tick_size <= 0.0)
         return NormalizeDouble(price, m_spec.digits);
      double steps = MathRound(price / m_spec.tick_size);
      return NormalizeDouble(steps * m_spec.tick_size, m_spec.digits);
   }

   double NormalizeVolume(const double raw_volume) const
   {
      if(!m_spec.is_valid || raw_volume < m_spec.volume_min)
         return 0.0;
      double clipped = MathMin(raw_volume, m_spec.volume_max);
      double steps   = MathFloor((clipped + 1e-12) / m_spec.volume_step);
      double norm    = steps * m_spec.volume_step;
      if(norm < m_spec.volume_min)
         return 0.0;
      return NormalizeDouble(norm, 8);
   }

   bool IsTradeAllowedOnSymbol() const
   {
      if(!m_spec.is_valid)
         return false;
      return (m_spec.trade_mode == SYMBOL_TRADE_MODE_FULL);
   }

   bool IsHedgingAccount() const
   {
      return (m_spec.margin_mode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   }
};
//=== END BUNDLED: Include/Core/SymbolSpec.mqh ===

//=== BEGIN BUNDLED: Include/Core/Validator.mqh ===
//+------------------------------------------------------------------+
//|                                                    Validator.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Market, Spec, Quote Freshness & Order Parameter Validator   |
//+------------------------------------------------------------------+


class CValidator
{
public:
   static bool IsFinite(const double val)
   {
      return MathIsValidNumber(val);
   }

   static bool ValidateQuote(const CSymbolSpec &spec_mgr,
                             const int max_quote_age_sec,
                             string &out_reason)
   {
      if(!spec_mgr.IsValid())
      {
         out_reason = "SymbolSpec invalid";
         return false;
      }

      MqlTick tick;
      if(!spec_mgr.GetCurrentTick(tick))
      {
         out_reason = "SymbolInfoTick failed";
         return false;
      }

      if(!IsFinite(tick.bid) || !IsFinite(tick.ask) || tick.bid <= 0.0 || tick.ask < tick.bid)
      {
         out_reason = "Invalid bid/ask quote";
         return false;
      }

      int age = spec_mgr.GetQuoteAgeSeconds();
      if(age > max_quote_age_sec)
      {
         out_reason = StringFormat("Stale quote (%ds > %ds)", age, max_quote_age_sec);
         return false;
      }

      if(!spec_mgr.IsTradeAllowedOnSymbol())
      {
         out_reason = "Symbol trade mode disabled/restricted";
         return false;
      }

      out_reason = "OK";
      return true;
   }

   static bool ValidateStopsDistance(const ENUM_SIGNAL_DIRECTION dir,
                                     const double ref_price,
                                     const double sl,
                                     const double tp,
                                     const SymbolSpecInfo &spec,
                                     string &out_reason)
   {
      if(!spec.is_valid || spec.point <= 0.0)
      {
         out_reason = "Invalid symbol spec";
         return false;
      }
      if(!IsFinite(ref_price) || ref_price <= 0.0)
      {
         out_reason = "Invalid reference price";
         return false;
      }

      double min_dist = (double)MathMax(spec.stops_level, spec.freeze_level) * spec.point;

      if(dir == DIR_BUY)
      {
         if(sl > 0.0)
         {
            if(sl >= ref_price)
            {
               out_reason = "BUY SL must be below entry";
               return false;
            }
            if((ref_price - sl) < min_dist)
            {
               out_reason = "BUY SL violates stops_level";
               return false;
            }
         }
         if(tp > 0.0)
         {
            if(tp <= ref_price)
            {
               out_reason = "BUY TP must be above entry";
               return false;
            }
            if((tp - ref_price) < min_dist)
            {
               out_reason = "BUY TP violates stops_level";
               return false;
            }
         }
      }
      else if(dir == DIR_SELL)
      {
         if(sl > 0.0)
         {
            if(sl <= ref_price)
            {
               out_reason = "SELL SL must be above entry";
               return false;
            }
            if((sl - ref_price) < min_dist)
            {
               out_reason = "SELL SL violates stops_level";
               return false;
            }
         }
         if(tp > 0.0)
         {
            if(tp >= ref_price)
            {
               out_reason = "SELL TP must be below entry";
               return false;
            }
            if((ref_price - tp) < min_dist)
            {
               out_reason = "SELL TP violates stops_level";
               return false;
            }
         }
      }
      else
      {
         out_reason = "Direction is NONE";
         return false;
      }

      out_reason = "OK";
      return true;
   }

   static bool ValidateSignal(const SignalStruct &sig,
                              const SymbolSpecInfo &spec,
                              string &out_reason)
   {
      if(!sig.is_valid || (sig.direction != DIR_BUY && sig.direction != DIR_SELL))
      {
         out_reason = "Signal inactive or direction NONE";
         return false;
      }
      if(!IsFinite(sig.entry_price) || !IsFinite(sig.stop_loss) || !IsFinite(sig.take_profit))
      {
         out_reason = "Non-finite signal prices";
         return false;
      }
      if(sig.stop_loss <= 0.0)
      {
         out_reason = "Hard stop_loss required";
         return false;
      }
      return ValidateStopsDistance(sig.direction, sig.entry_price, sig.stop_loss, sig.take_profit, spec, out_reason);
   }
};
//=== END BUNDLED: Include/Core/Validator.mqh ===

//=== BEGIN BUNDLED: Include/Core/AssetProfile.mqh ===
//+------------------------------------------------------------------+
//|                                                 AssetProfile.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Adaptive Asset Classification & Clamped Parameter Bounds    |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Adaptive Trailing & BE Parameters (Derived per Asset/Symbol)     |
//+------------------------------------------------------------------+
struct AdaptiveTrailingConfig
{
   double trail_start_r;          // Start trailing once profit >= trail_start_r * 1R
   double trail_start_atr_mult;   // Minimum ATR multiple before trailing activates
   double trail_dist_atr_mult;    // Trailing stop distance as ATR multiple
   double trail_step_atr_mult;    // Minimum SL step increment as ATR multiple
   double min_trail_dist_points;  // Asset-class floor for trailing distance (points)
   double min_trail_step_points;  // Asset-class floor for trailing step (points)
   double be_trigger_r;           // Breakeven trigger in R-multiple
   double be_offset_atr_mult;     // Breakeven lock-in offset as ATR multiple
   bool   validated;

   void Reset()
   {
      trail_start_r         = 1.0;
      trail_start_atr_mult  = 1.5;
      trail_dist_atr_mult   = 1.1;
      trail_step_atr_mult   = 0.20;
      min_trail_dist_points = 80.0;
      min_trail_step_points = 15.0;
      be_trigger_r          = 0.8;
      be_offset_atr_mult    = 0.05;
      validated             = false;
   }
};

class CAssetProfile
{
private:
   AssetProfileConfig     m_profile;
   AdaptiveTrailingConfig m_trailing;
   double                 m_cached_user_max_spread;
   double                 m_cached_user_deviation;
   double                 m_cached_hist_spread;
   ENUM_TARGET_ASSET      m_cached_target_asset;
   ENUM_SPREAD_MODE       m_cached_spread_mode;
   int                    m_cached_digits;
   ENUM_SYMBOL_CALC_MODE  m_cached_calc_mode;
   string                 m_cached_symbol;

   static double ClampD(const double v, const double lo, const double hi)
   {
      if(v < lo) return lo;
      if(v > hi) return hi;
      return v;
   }

   static bool ContainsAny(const string hay, const string &needles[])
   {
      const int n = ArraySize(needles);
      for(int i = 0; i < n; i++)
      {
         if(StringFind(hay, needles[i]) >= 0)
            return true;
      }
      return false;
   }

   static bool IsBTCSymbol(const string sym_upper)
   {
      return (StringFind(sym_upper, "BTC") >= 0 || StringFind(sym_upper, "BITCOIN") >= 0);
   }

   static bool IsXAUSymbol(const string sym_upper)
   {
      return (StringFind(sym_upper, "XAU") >= 0 || StringFind(sym_upper, "GOLD") >= 0);
   }

   static bool IsXAGSymbol(const string sym_upper)
   {
      return (StringFind(sym_upper, "XAG") >= 0 || StringFind(sym_upper, "SILVER") >= 0);
   }

   static bool IsUS30Symbol(const string sym_upper)
   {
      string us30_tokens[] = {"US30", "DJ30", "WS30", "DOW"};
      return ContainsAny(sym_upper, us30_tokens);
   }

   static bool IsUSOilSymbol(const string sym_upper)
   {
      if(StringFind(sym_upper, "USOIL") >= 0 || StringFind(sym_upper, "WTI") >= 0 || StringFind(sym_upper, "XTI") >= 0)
         return true;
      if(StringFind(sym_upper, "OIL") >= 0 && StringFind(sym_upper, "UKOIL") < 0 && StringFind(sym_upper, "BRENT") < 0)
         return true;
      return false;
   }

   static ENUM_TARGET_ASSET ResolveTargetAsset(const ENUM_TARGET_ASSET requested, const string sym_upper)
   {
      if(requested != ASSET_PICK_AUTO)
         return requested;
      if(IsBTCSymbol(sym_upper))   return ASSET_PICK_BTC;
      if(IsXAUSymbol(sym_upper))   return ASSET_PICK_XAU;
      if(IsXAGSymbol(sym_upper))   return ASSET_PICK_XAG;
      if(IsUS30Symbol(sym_upper))  return ASSET_PICK_US30;
      if(IsUSOilSymbol(sym_upper)) return ASSET_PICK_USOIL;
      return ASSET_PICK_AUTO;
   }

   static bool IsCryptoSymbol(const string sym_upper, const string path_upper)
   {
      if(StringFind(path_upper, "CRYPTO") >= 0)
         return true;
      string crypto_tokens[] = {"BTC", "ETH", "SOL", "XRP", "ADA", "BNB", "DOGE", "LTC", "AVAX", "DOT", "LINK", "BCH", "UNI", "MATIC"};
      return ContainsAny(sym_upper, crypto_tokens);
   }

   static bool IsMetalSymbol(const string sym_upper)
   {
      string metal_tokens[] = {"XAU", "XAG", "GOLD", "SILVER", "XPT", "XPD", "PLATINUM", "PALLADIUM"};
      return ContainsAny(sym_upper, metal_tokens);
   }

   static bool IsEnergySymbol(const string sym_upper)
   {
      string energy_tokens[] = {"WTI", "BRENT", "OIL", "USOIL", "UKOIL", "NGAS", "XTI", "XBR"};
      return ContainsAny(sym_upper, energy_tokens);
   }

   static bool IsIndexSymbol(const string sym_upper, const string path_upper)
   {
      if(StringFind(path_upper, "IND") >= 0)
         return true;
      string index_tokens[] = {"US30", "DJ30", "WS30", "DOW", "US100", "NAS100", "USTEC", "NDX",
                               "US500", "SPX", "SP500", "GER40", "DE40", "GER30", "DE30", "DAX",
                               "UK100", "FTSE", "JP225", "NI225", "HK50", "AUS200", "FRA40", "EU50", "STOXX"};
      return ContainsAny(sym_upper, index_tokens);
   }

   static double ComputeAssetPointScale(const ENUM_ASSET_CLASS asset_class,
                                        const SymbolSpecInfo &spec,
                                        const string sym_upper)
   {
      switch(asset_class)
      {
         case ASSET_FOREX:
            return (spec.digits == 5 || spec.digits == 3) ? 1.0 : 0.1;

         case ASSET_METALS:
            return (spec.digits >= 3) ? 6.0 : 1.0;

         case ASSET_CRYPTO_CFD:
            if(IsBTCSymbol(sym_upper))
            {
               if(spec.digits >= 2) return 10.0;
               if(spec.digits == 1) return 2.0;
               return 1.0;
            }
            return (spec.digits >= 3) ? 4.0 : 1.0;

         case ASSET_INDEX_CFD:
            return (spec.digits >= 2) ? 5.0 : 1.0;

         case ASSET_ENERGY:
            return (spec.digits >= 3) ? 5.0 : 1.0;

         default:
            return 1.0;
      }
   }

   ENUM_ASSET_CLASS DetectAssetClass(const SymbolSpecInfo &spec) const
   {
      ENUM_SYMBOL_SECTOR sector = (ENUM_SYMBOL_SECTOR)SymbolInfoInteger(_Symbol, SYMBOL_SECTOR);
      string path_upper = SymbolInfoString(_Symbol, SYMBOL_PATH);
      StringToUpper(path_upper);
      string sym_upper = _Symbol;
      StringToUpper(sym_upper);

      if(IsMetalSymbol(sym_upper))
         return ASSET_METALS;

      if(sector == SECTOR_CURRENCY_CRYPTO || IsCryptoSymbol(sym_upper, path_upper))
         return ASSET_CRYPTO_CFD;

      if(IsEnergySymbol(sym_upper))
         return ASSET_ENERGY;

      if(sector == SECTOR_INDEXES || IsIndexSymbol(sym_upper, path_upper) ||
         spec.calc_mode == SYMBOL_CALC_MODE_CFDINDEX)
         return ASSET_INDEX_CFD;

      if(sector == SECTOR_CURRENCY || spec.calc_mode == SYMBOL_CALC_MODE_FOREX ||
         spec.calc_mode == SYMBOL_CALC_MODE_FOREX_NO_LEVERAGE)
         return ASSET_FOREX;

      if(sector == SECTOR_COMMODITIES)
         return ASSET_GENERIC_CFD;

      if(spec.calc_mode == SYMBOL_CALC_MODE_EXCH_STOCKS || StringFind(path_upper, "STOCK") >= 0 || StringFind(path_upper, "EQUIT") >= 0)
         return ASSET_STOCK_CFD;

      if(spec.calc_mode == SYMBOL_CALC_MODE_CFD || spec.calc_mode == SYMBOL_CALC_MODE_CFDLEVERAGE)
         return ASSET_GENERIC_CFD;

      return ASSET_UNKNOWN;
   }

public:
   CAssetProfile()
   {
      m_profile.Reset();
      m_trailing.Reset();
      m_cached_user_max_spread = -1.0;
      m_cached_user_deviation  = -1.0;
      m_cached_hist_spread     = -1.0;
      m_cached_target_asset    = ASSET_PICK_AUTO;
      m_cached_spread_mode     = SPREAD_MODE_AUTO_HIST;
      m_cached_digits          = -1;
      m_cached_calc_mode       = (ENUM_SYMBOL_CALC_MODE)-1;
      m_cached_symbol          = "";
   }

   static AdaptiveTrailingConfig ResolveTrailingConfig(const AssetProfileConfig &profile,
                                                       const SymbolSpecInfo &spec,
                                                       const string symbol = "",
                                                       const ENUM_TARGET_ASSET target_asset = ASSET_PICK_AUTO)
   {
      AdaptiveTrailingConfig tr;
      tr.Reset();

      string sym_upper = (symbol != "") ? symbol : spec.symbol;
      if(sym_upper == "")
         sym_upper = _Symbol;
      StringToUpper(sym_upper);

      const ENUM_TARGET_ASSET resolved_asset = ResolveTargetAsset(target_asset, sym_upper);
      const double scale = ComputeAssetPointScale(profile.asset_class, spec, sym_upper);

      if(resolved_asset == ASSET_PICK_BTC)
      {
         tr.be_trigger_r          = 1.00;
         tr.trail_start_r         = 1.30;
         tr.trail_start_atr_mult  = 1.80;
         tr.trail_dist_atr_mult   = 1.40;
         tr.trail_step_atr_mult   = 0.25;
         tr.min_trail_dist_points = 250.0 * scale;
         tr.min_trail_step_points = 40.0 * scale;
         tr.be_offset_atr_mult    = 0.08;
      }
      else if(resolved_asset == ASSET_PICK_XAU)
      {
         tr.be_trigger_r          = 0.85;
         tr.trail_start_r         = 1.10;
         tr.trail_start_atr_mult  = 1.50;
         tr.trail_dist_atr_mult   = 1.20;
         tr.trail_step_atr_mult   = 0.20;
         tr.min_trail_dist_points = 120.0 * scale;
         tr.min_trail_step_points = 20.0 * scale;
         tr.be_offset_atr_mult    = 0.06;
      }
      else if(resolved_asset == ASSET_PICK_XAG)
      {
         tr.be_trigger_r          = 0.95;
         tr.trail_start_r         = 1.20;
         tr.trail_start_atr_mult  = 1.60;
         tr.trail_dist_atr_mult   = 1.30;
         tr.trail_step_atr_mult   = 0.22;
         tr.min_trail_dist_points = 120.0 * scale;
         tr.min_trail_step_points = 20.0 * scale;
         tr.be_offset_atr_mult    = 0.06;
      }
      else if(resolved_asset == ASSET_PICK_US30)
      {
         tr.be_trigger_r          = 0.80;
         tr.trail_start_r         = 1.05;
         tr.trail_start_atr_mult  = 1.40;
         tr.trail_dist_atr_mult   = 1.10;
         tr.trail_step_atr_mult   = 0.20;
         tr.min_trail_dist_points = 100.0 * scale;
         tr.min_trail_step_points = 15.0 * scale;
         tr.be_offset_atr_mult    = 0.05;
      }
      else if(resolved_asset == ASSET_PICK_USOIL)
      {
         tr.be_trigger_r          = 0.85;
         tr.trail_start_r         = 1.10;
         tr.trail_start_atr_mult  = 1.50;
         tr.trail_dist_atr_mult   = 1.15;
         tr.trail_step_atr_mult   = 0.20;
         tr.min_trail_dist_points = 100.0 * scale;
         tr.min_trail_step_points = 15.0 * scale;
         tr.be_offset_atr_mult    = 0.05;
      }
      else
      {
         switch(profile.asset_class)
         {
            case ASSET_FOREX:
               tr.trail_start_r         = 1.0;
               tr.trail_start_atr_mult  = 1.4;
               tr.trail_dist_atr_mult   = 1.0;
               tr.trail_step_atr_mult   = 0.15;
               tr.min_trail_dist_points = MathMax(8.0, 60.0 * scale);
               tr.min_trail_step_points = MathMax(2.0, 10.0 * scale);
               tr.be_trigger_r          = 0.80;
               tr.be_offset_atr_mult    = 0.05;
               break;

            case ASSET_METALS:
               tr.trail_start_r         = 1.10;
               tr.trail_start_atr_mult  = 1.5;
               tr.trail_dist_atr_mult   = 1.2;
               tr.trail_step_atr_mult   = 0.20;
               tr.min_trail_dist_points = 120.0 * scale;
               tr.min_trail_step_points = 20.0 * scale;
               tr.be_trigger_r          = 0.85;
               tr.be_offset_atr_mult    = 0.06;
               break;

            case ASSET_CRYPTO_CFD:
               tr.trail_start_r         = 1.2;
               tr.trail_start_atr_mult  = 1.8;
               tr.trail_dist_atr_mult   = 1.4;
               tr.trail_step_atr_mult   = 0.25;
               tr.min_trail_dist_points = 150.0 * scale;
               tr.min_trail_step_points = 25.0 * scale;
               tr.be_trigger_r          = 0.90;
               tr.be_offset_atr_mult    = 0.08;
               break;

            case ASSET_ENERGY:
            case ASSET_INDEX_CFD:
               tr.trail_start_r         = 1.1;
               tr.trail_start_atr_mult  = 1.5;
               tr.trail_dist_atr_mult   = 1.15;
               tr.trail_step_atr_mult   = 0.20;
               tr.min_trail_dist_points = 100.0 * scale;
               tr.min_trail_step_points = 15.0 * scale;
               tr.be_trigger_r          = 0.85;
               tr.be_offset_atr_mult    = 0.05;
               break;

            default:
               tr.trail_start_r         = 1.0;
               tr.trail_start_atr_mult  = 1.5;
               tr.trail_dist_atr_mult   = 1.1;
               tr.trail_step_atr_mult   = 0.20;
               tr.min_trail_dist_points = 80.0;
               tr.min_trail_step_points = 15.0;
               tr.be_trigger_r          = 0.80;
               tr.be_offset_atr_mult    = 0.05;
               break;
         }
      }

      tr.trail_start_r        = ClampD(tr.trail_start_r, 0.5, 3.0);
      tr.trail_start_atr_mult = ClampD(tr.trail_start_atr_mult, 0.8, 4.0);
      tr.trail_dist_atr_mult  = ClampD(tr.trail_dist_atr_mult, 0.5, 3.5);
      tr.trail_step_atr_mult  = ClampD(tr.trail_step_atr_mult, 0.05, 1.0);
      tr.be_trigger_r         = ClampD(tr.be_trigger_r, 0.4, 2.0);
      tr.be_offset_atr_mult   = ClampD(tr.be_offset_atr_mult, 0.0, 0.5);
      tr.validated            = true;
      return tr;
   }

   bool BuildProfile(CSymbolSpec &spec_mgr,
                     const double user_max_spread_points = 0.0,
                     const ENUM_TARGET_ASSET target_asset = ASSET_PICK_AUTO,
                     const ENUM_SPREAD_MODE spread_mode = SPREAD_MODE_AUTO_HIST,
                     const double user_deviation_points = 0.0)
   {
      SymbolSpecInfo spec = spec_mgr.GetSpec();
      if(!spec.is_valid)
      {
         m_profile.Reset();
         m_trailing.Reset();
         m_cached_user_max_spread = -1.0;
         m_cached_user_deviation  = -1.0;
         m_cached_hist_spread     = -1.0;
         return false;
      }

      const double hist_spread = spec_mgr.ComputeHistoricalAverageSpread();

      if(m_profile.validated &&
         MathAbs(m_cached_user_max_spread - user_max_spread_points) < 1e-9 &&
         MathAbs(m_cached_user_deviation - user_deviation_points) < 1e-9 &&
         MathAbs(m_cached_hist_spread - hist_spread) < 1e-6 &&
         m_cached_target_asset == target_asset &&
         m_cached_spread_mode == spread_mode &&
         m_cached_digits == spec.digits &&
         m_cached_calc_mode == spec.calc_mode &&
         m_cached_symbol == spec.symbol)
      {
         return true;
      }

      string sym_upper = (spec.symbol != "") ? spec.symbol : _Symbol;
      StringToUpper(sym_upper);

      const ENUM_TARGET_ASSET resolved_asset = ResolveTargetAsset(target_asset, sym_upper);

      if(resolved_asset == ASSET_PICK_BTC)        m_profile.asset_class = ASSET_CRYPTO_CFD;
      else if(resolved_asset == ASSET_PICK_XAU)   m_profile.asset_class = ASSET_METALS;
      else if(resolved_asset == ASSET_PICK_XAG)   m_profile.asset_class = ASSET_METALS;
      else if(resolved_asset == ASSET_PICK_US30)  m_profile.asset_class = ASSET_INDEX_CFD;
      else if(resolved_asset == ASSET_PICK_USOIL) m_profile.asset_class = ASSET_ENERGY;
      else                                        m_profile.asset_class = DetectAssetClass(spec);

      const double scale = ComputeAssetPointScale(m_profile.asset_class, spec, sym_upper);

      double hist_spread_mult = 2.2;
      double hist_dev_mult    = 0.50;
      double spread_floor     = 5.0;
      double spread_ceil      = 100000.0;

      // Per-asset research-backed table (#34) + FX/other fallback
      if(resolved_asset == ASSET_PICK_BTC)
      {
         m_profile.max_spread_points     = 500.0 * scale;
         m_profile.max_spread_atr_ratio  = 0.30;
         m_profile.min_atr_points        = 40.0 * scale;
         m_profile.max_atr_points        = 50000.0 * scale;
         m_profile.default_sl_atr_mult   = 2.00;
         m_profile.default_tp_atr_mult   = 4.00;
         m_profile.grid_spacing_atr_mult = 1.60;
         m_profile.max_slippage_points   = 80.0 * scale;
         m_profile.min_expected_r        = 2.0;
         m_profile.weight_structure      = 1.25;
         m_profile.weight_trend          = 1.10;
         m_profile.weight_breakout       = 0.85;
         m_profile.weight_mr             = 0.00;
         m_profile.allow_overnight       = true;
         hist_spread_mult                = 2.5;
         hist_dev_mult                   = 0.60;
         spread_floor                    = 20.0;
      }
      else if(resolved_asset == ASSET_PICK_XAU)
      {
         m_profile.max_spread_points     = 80.0 * scale;
         m_profile.max_spread_atr_ratio  = 0.25;
         m_profile.min_atr_points        = 30.0 * scale;
         m_profile.max_atr_points        = 8000.0 * scale;
         m_profile.default_sl_atr_mult   = 1.60;
         m_profile.default_tp_atr_mult   = 3.20;
         m_profile.grid_spacing_atr_mult = 1.35;
         m_profile.max_slippage_points   = 30.0 * scale;
         m_profile.min_expected_r        = 1.9;
         m_profile.weight_trend          = 1.20;
         m_profile.weight_structure      = 1.15;
         m_profile.weight_breakout       = 1.00;
         m_profile.weight_mr             = 0.65;
         m_profile.allow_overnight       = true;
         hist_spread_mult                = 2.2;
         hist_dev_mult                   = 0.50;
         spread_floor                    = 10.0;
      }
      else if(resolved_asset == ASSET_PICK_XAG)
      {
         m_profile.max_spread_points     = 60.0 * scale;
         m_profile.max_spread_atr_ratio  = 0.25;
         m_profile.min_atr_points        = 30.0 * scale;
         m_profile.max_atr_points        = 8000.0 * scale;
         m_profile.default_sl_atr_mult   = 1.80;
         m_profile.default_tp_atr_mult   = 3.60;
         m_profile.grid_spacing_atr_mult = 1.40;
         m_profile.max_slippage_points   = 30.0 * scale;
         m_profile.min_expected_r        = 2.0;
         m_profile.weight_structure      = 1.20;
         m_profile.weight_breakout       = 1.10;
         m_profile.weight_trend          = 1.00;
         m_profile.weight_mr             = 0.00;
         m_profile.allow_overnight       = true;
         hist_spread_mult                = 2.4;
         hist_dev_mult                   = 0.55;
         spread_floor                    = 10.0;
      }
      else if(resolved_asset == ASSET_PICK_US30)
      {
         m_profile.max_spread_points     = 120.0 * scale;
         m_profile.max_spread_atr_ratio  = 0.25;
         m_profile.min_atr_points        = 25.0 * scale;
         m_profile.max_atr_points        = 15000.0 * scale;
         m_profile.default_sl_atr_mult   = 1.50;
         m_profile.default_tp_atr_mult   = 2.80;
         m_profile.grid_spacing_atr_mult = 1.30;
         m_profile.max_slippage_points   = 40.0 * scale;
         m_profile.min_expected_r        = 1.8;
         m_profile.weight_breakout       = 1.25;
         m_profile.weight_trend          = 1.20;
         m_profile.weight_structure      = 1.05;
         m_profile.weight_mr             = 0.70;
         m_profile.allow_overnight       = true;
         hist_spread_mult                = 2.0;
         hist_dev_mult                   = 0.45;
         spread_floor                    = 10.0;
      }
      else if(resolved_asset == ASSET_PICK_USOIL)
      {
         m_profile.max_spread_points     = 120.0 * scale;
         m_profile.max_spread_atr_ratio  = 0.25;
         m_profile.min_atr_points        = 25.0 * scale;
         m_profile.max_atr_points        = 15000.0 * scale;
         m_profile.default_sl_atr_mult   = 1.60;
         m_profile.default_tp_atr_mult   = 3.00;
         m_profile.grid_spacing_atr_mult = 1.35;
         m_profile.max_slippage_points   = 40.0 * scale;
         m_profile.min_expected_r        = 1.8;
         m_profile.weight_breakout       = 1.15;
         m_profile.weight_structure      = 1.10;
         m_profile.weight_mr             = 0.95;
         m_profile.weight_trend          = 0.95;
         m_profile.allow_overnight       = true;
         hist_spread_mult                = 2.3;
         hist_dev_mult                   = 0.50;
         spread_floor                    = 10.0;
      }
      else
      {
         switch(m_profile.asset_class)
         {
            case ASSET_FOREX:
               m_profile.max_spread_points     = MathMax(5.0, 35.0 * scale);
               m_profile.max_spread_atr_ratio  = 0.22;
               m_profile.min_atr_points        = MathMax(2.0, 15.0 * scale);
               m_profile.max_atr_points        = MathMax(250.0, 2500.0 * scale);
               m_profile.default_sl_atr_mult   = 1.5;
               m_profile.default_tp_atr_mult   = 2.8;
               m_profile.grid_spacing_atr_mult = 1.2;
               m_profile.max_slippage_points   = MathMax(3.0, 15.0 * scale);
               m_profile.allow_overnight       = true;
               hist_spread_mult                = 2.2;
               hist_dev_mult                   = 0.50;
               break;

            case ASSET_METALS:
               m_profile.max_spread_points     = 80.0 * scale;
               m_profile.max_spread_atr_ratio  = 0.25;
               m_profile.min_atr_points        = 30.0 * scale;
               m_profile.max_atr_points        = 8000.0 * scale;
               m_profile.default_sl_atr_mult   = 1.6;
               m_profile.default_tp_atr_mult   = 3.0;
               m_profile.grid_spacing_atr_mult = 1.35;
               m_profile.max_slippage_points   = 30.0 * scale;
               m_profile.allow_overnight       = true;
               break;

            case ASSET_CRYPTO_CFD:
               m_profile.max_spread_points     = 350.0 * scale;
               m_profile.max_spread_atr_ratio  = 0.30;
               m_profile.min_atr_points        = 40.0 * scale;
               m_profile.max_atr_points        = 50000.0 * scale;
               m_profile.default_sl_atr_mult   = 2.0;
               m_profile.default_tp_atr_mult   = 3.8;
               m_profile.grid_spacing_atr_mult = 1.6;
               m_profile.max_slippage_points   = 50.0 * scale;
               m_profile.allow_overnight       = true;
               hist_spread_mult                = 2.5;
               hist_dev_mult                   = 0.60;
               break;

            case ASSET_ENERGY:
            case ASSET_INDEX_CFD:
               m_profile.max_spread_points     = 120.0 * scale;
               m_profile.max_spread_atr_ratio  = 0.25;
               m_profile.min_atr_points        = 25.0 * scale;
               m_profile.max_atr_points        = 15000.0 * scale;
               m_profile.default_sl_atr_mult   = 1.6;
               m_profile.default_tp_atr_mult   = 2.9;
               m_profile.grid_spacing_atr_mult = 1.35;
               m_profile.max_slippage_points   = 40.0 * scale;
               m_profile.allow_overnight       = true;
               break;

            default:
               m_profile.max_spread_points     = 100.0;
               m_profile.max_spread_atr_ratio  = 0.25;
               m_profile.min_atr_points        = 10.0;
               m_profile.max_atr_points        = 10000.0;
               m_profile.default_sl_atr_mult   = 1.5;
               m_profile.default_tp_atr_mult   = 2.8;
               m_profile.grid_spacing_atr_mult = 1.2;
               m_profile.max_slippage_points   = 25.0;
               m_profile.allow_overnight       = true;
               break;
         }
         m_profile.min_expected_r   = 1.8;
         m_profile.weight_trend     = 1.0;
         m_profile.weight_mr        = 1.0;
         m_profile.weight_breakout  = 1.0;
         m_profile.weight_structure = 1.0;
      }

      m_profile.hist_avg_spread_points = hist_spread;

      double auto_max_spread = m_profile.max_spread_points;
      double auto_deviation  = m_profile.max_slippage_points;
      if(hist_spread > 0.0)
      {
         auto_max_spread = ClampD(hist_spread * hist_spread_mult, spread_floor, spread_ceil);
         auto_deviation  = ClampD(hist_spread * hist_dev_mult, 3.0, 500.0);
      }
      m_profile.recommended_deviation_points = auto_deviation;

      if(spread_mode == SPREAD_MODE_AUTO_HIST)
      {
         m_profile.max_spread_points   = auto_max_spread;
         m_profile.max_slippage_points = auto_deviation;
      }
      else
      {
         if(user_max_spread_points > 0.0)
            m_profile.max_spread_points = ClampD(user_max_spread_points, 1.0, 100000.0);
         if(user_deviation_points > 0.0)
            m_profile.max_slippage_points = ClampD(user_deviation_points, 1.0, 10000.0);
      }

      m_profile.default_sl_atr_mult   = ClampD(m_profile.default_sl_atr_mult, 0.8, 4.0);
      m_profile.default_tp_atr_mult   = ClampD(m_profile.default_tp_atr_mult, 1.0, 6.0);
      m_profile.grid_spacing_atr_mult = ClampD(m_profile.grid_spacing_atr_mult, 0.8, 3.0);
      m_profile.min_expected_r        = ClampD(m_profile.min_expected_r, 1.5, 4.0);
      m_profile.validated             = true;

      m_trailing = ResolveTrailingConfig(m_profile, spec, sym_upper, resolved_asset);

      m_cached_user_max_spread        = user_max_spread_points;
      m_cached_user_deviation         = user_deviation_points;
      m_cached_hist_spread            = hist_spread;
      m_cached_target_asset           = target_asset;
      m_cached_spread_mode            = spread_mode;
      m_cached_digits                 = spec.digits;
      m_cached_calc_mode              = spec.calc_mode;
      m_cached_symbol                 = spec.symbol;
      return true;
   }

   bool IsSpreadAcceptable(const double spread_points, const double atr_points) const
   {
      if(!m_profile.validated)
         return false;
      if(spread_points > m_profile.max_spread_points)
         return false;
      if(atr_points > 0.0 && (spread_points / atr_points) > m_profile.max_spread_atr_ratio)
         return false;
      return true;
   }

   AssetProfileConfig     GetProfile()        const { return m_profile; }
   AdaptiveTrailingConfig GetTrailingConfig() const { return m_trailing; }
   ENUM_ASSET_CLASS       GetAssetClass()     const { return m_profile.asset_class; }
};
//=== END BUNDLED: Include/Core/AssetProfile.mqh ===

//=== BEGIN BUNDLED: Include/Core/State.mqh ===
//+------------------------------------------------------------------+
//|                                                        State.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|    Server-Truth Reconciliation & Persistent Daily/HWM State      |
//+------------------------------------------------------------------+


class CStateManager
{
private:
   long     m_account_login;
   string   m_symbol;
   long     m_magic;

   string   m_gv_hwm_key;
   string   m_gv_daily_eq_key;
   string   m_gv_daily_peak_key;
   string   m_gv_daily_day_key;
   string   m_gv_dd_emg_key;
   string   m_gv_safe_mode_key;
   string   m_gv_safe_reason_key;
   string   m_gv_consec_err_key;
   string   m_state_file_rel;

   double   m_equity_hwm;
   double   m_daily_start_equity;
   double   m_daily_peak_equity;
   int      m_server_day_yyyymmdd;
   bool     m_dd_emergency_latched;
   bool     m_safe_mode_latched;
   int      m_safe_reason_latched;
   int      m_consecutive_errors;
   double   m_max_basket_dd_pct;
   bool     m_initialized;

   int GetServerDayYYYYMMDD(const datetime server_time = 0) const
   {
      datetime t = (server_time > 0) ? server_time : TimeTradeServer();
      if(t <= 0)
         t = TimeCurrent();
      MqlDateTime dt;
      TimeToStruct(t, dt);
      return (dt.year * 10000 + dt.mon * 100 + dt.day);
   }

   bool WriteStateFileAtomic() const
   {
      if(!m_initialized || m_state_file_rel == "")
         return false;

      FolderCreate("OmniBrain", 0);
      const string tmp_rel = m_state_file_rel + ".tmp";
      const int fh = FileOpen(tmp_rel, FILE_WRITE | FILE_TXT | FILE_ANSI);
      if(fh == INVALID_HANDLE)
         return false;

      FileWriteString(fh, "version=2\n");
      FileWriteString(fh, StringFormat("account=%I64d\n", m_account_login));
      FileWriteString(fh, StringFormat("hwm=%.8f\n", m_equity_hwm));
      FileWriteString(fh, StringFormat("daily_start=%.8f\n", m_daily_start_equity));
      FileWriteString(fh, StringFormat("daily_peak=%.8f\n", m_daily_peak_equity));
      FileWriteString(fh, StringFormat("server_day=%d\n", m_server_day_yyyymmdd));
      FileWriteString(fh, StringFormat("dd_emergency=%d\n", m_dd_emergency_latched ? 1 : 0));
      FileWriteString(fh, StringFormat("safe_mode=%d\n", m_safe_mode_latched ? 1 : 0));
      FileWriteString(fh, StringFormat("safe_reason=%d\n", m_safe_reason_latched));
      FileWriteString(fh, StringFormat("consec_errors=%d\n", m_consecutive_errors));
      FileFlush(fh);
      FileClose(fh);

      if(!FileMove(tmp_rel, 0, m_state_file_rel, FILE_REWRITE))
      {
         FileDelete(tmp_rel);
         return false;
      }
      return true;
   }

   bool ReadStateFile(double &out_hwm,
                      double &out_daily_start,
                      double &out_daily_peak,
                      int &out_day,
                      bool &out_dd_emg,
                      bool &out_safe_mode,
                      int &out_safe_reason,
                      int &out_consec_err) const
   {
      out_hwm         = 0.0;
      out_daily_start = 0.0;
      out_daily_peak  = 0.0;
      out_day         = 0;
      out_dd_emg      = false;
      out_safe_mode   = false;
      out_safe_reason = 0;
      out_consec_err  = 0;

      if(m_state_file_rel == "" || !FileIsExist(m_state_file_rel))
         return false;

      const int fh = FileOpen(m_state_file_rel, FILE_READ | FILE_TXT | FILE_ANSI);
      if(fh == INVALID_HANDLE)
         return false;

      while(!FileIsEnding(fh))
      {
         string line = FileReadString(fh);
         int eq_pos = StringFind(line, "=");
         if(eq_pos <= 0)
            continue;
         string k = StringSubstr(line, 0, eq_pos);
         string v = StringSubstr(line, eq_pos + 1);
         if(k == "hwm")                out_hwm         = StringToDouble(v);
         else if(k == "daily_start")   out_daily_start = StringToDouble(v);
         else if(k == "daily_peak")    out_daily_peak  = StringToDouble(v);
         else if(k == "server_day")    out_day         = (int)StringToInteger(v);
         else if(k == "dd_emergency")  out_dd_emg      = (StringToInteger(v) != 0);
         else if(k == "safe_mode")     out_safe_mode   = (StringToInteger(v) != 0);
         else if(k == "safe_reason")   out_safe_reason = (int)StringToInteger(v);
         else if(k == "consec_errors") out_consec_err  = (int)StringToInteger(v);
      }
      FileClose(fh);
      return true;
   }

   void PersistState() const
   {
      if(!m_initialized)
         return;
      GlobalVariableSet(m_gv_hwm_key, m_equity_hwm);
      GlobalVariableSet(m_gv_daily_eq_key, m_daily_start_equity);
      GlobalVariableSet(m_gv_daily_peak_key, m_daily_peak_equity);
      GlobalVariableSet(m_gv_daily_day_key, (double)m_server_day_yyyymmdd);
      GlobalVariableSet(m_gv_dd_emg_key, m_dd_emergency_latched ? 1.0 : 0.0);
      GlobalVariableSet(m_gv_safe_mode_key, m_safe_mode_latched ? 1.0 : 0.0);
      GlobalVariableSet(m_gv_safe_reason_key, (double)m_safe_reason_latched);
      GlobalVariableSet(m_gv_consec_err_key, (double)m_consecutive_errors);
      GlobalVariablesFlush();
      WriteStateFileAtomic();
   }

public:
   CStateManager()
   {
      m_account_login        = 0;
      m_symbol               = _Symbol;
      m_magic                = OB_DEFAULT_MAGIC_NUMBER;
      m_gv_hwm_key           = "";
      m_gv_daily_eq_key      = "";
      m_gv_daily_peak_key    = "";
      m_gv_daily_day_key     = "";
      m_gv_dd_emg_key        = "";
      m_gv_safe_mode_key     = "";
      m_gv_safe_reason_key   = "";
      m_gv_consec_err_key    = "";
      m_state_file_rel       = "";
      m_equity_hwm           = 0.0;
      m_daily_start_equity   = 0.0;
      m_daily_peak_equity    = 0.0;
      m_server_day_yyyymmdd  = 0;
      m_dd_emergency_latched = false;
      m_safe_mode_latched    = false;
      m_safe_reason_latched  = 0;
      m_consecutive_errors   = 0;
      m_max_basket_dd_pct    = 0.0;
      m_initialized          = false;
   }

   bool Init(const string symbol, const long magic)
   {
      m_account_login = AccountInfoInteger(ACCOUNT_LOGIN);
      m_symbol        = symbol;
      m_magic         = magic;

      // Account-level keys for equity/drawdown/emergency state (shared across charts on same account)
      string acct_prefix     = StringFormat("OBMAAT_ACCT_%I64d", m_account_login);
      string inst_prefix     = StringFormat("OBMAAT_ST_%I64d_%s_%I64d", m_account_login, m_symbol, m_magic);
      m_gv_hwm_key           = acct_prefix + "_HWM";
      m_gv_daily_eq_key      = acct_prefix + "_DEQ";
      m_gv_daily_peak_key    = acct_prefix + "_DPEQ";
      m_gv_daily_day_key     = acct_prefix + "_DAY";
      m_gv_dd_emg_key        = acct_prefix + "_EMG";
      m_gv_safe_mode_key     = inst_prefix + "_SM";
      m_gv_safe_reason_key   = inst_prefix + "_SMR";
      m_gv_consec_err_key    = inst_prefix + "_ERR";
      m_state_file_rel       = StringFormat("OmniBrain\\state_%I64d_%I64d.dat", m_account_login, m_magic);

      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      double base_eq = (eq > 0.0) ? eq : bal;
      int today = GetServerDayYYYYMMDD();

      double f_hwm = 0.0, f_dstart = 0.0, f_dpeak = 0.0;
      int f_day = 0, f_sreason = 0, f_cerr = 0;
      bool f_emg = false, f_sm = false;
      const bool has_file = ReadStateFile(f_hwm, f_dstart, f_dpeak, f_day, f_emg, f_sm, f_sreason, f_cerr);

      // Restore Account Peak Equity (HWM) - never lower than persisted or current equity
      double gv_hwm = GlobalVariableCheck(m_gv_hwm_key) ? GlobalVariableGet(m_gv_hwm_key) : 0.0;
      // Backward compatibility: migrate legacy per-symbol+magic HWM if present
      string legacy_hwm_key = inst_prefix + "_HWM";
      if(GlobalVariableCheck(legacy_hwm_key))
         gv_hwm = MathMax(gv_hwm, GlobalVariableGet(legacy_hwm_key));
      m_equity_hwm = MathMax(base_eq, MathMax(gv_hwm, f_hwm));

      // Restore Daily Start Equity & Daily Peak Equity for matching server day
      int gv_day = GlobalVariableCheck(m_gv_daily_day_key) ? (int)GlobalVariableGet(m_gv_daily_day_key) : 0;
      double gv_deq = GlobalVariableCheck(m_gv_daily_eq_key) ? GlobalVariableGet(m_gv_daily_eq_key) : 0.0;
      double gv_dpeq = GlobalVariableCheck(m_gv_daily_peak_key) ? GlobalVariableGet(m_gv_daily_peak_key) : 0.0;

      if(gv_day == today && gv_deq > 0.0)
      {
         m_daily_start_equity = gv_deq;
         m_daily_peak_equity  = MathMax(base_eq, MathMax(gv_dpeq, gv_deq));
      }
      else if(has_file && f_day == today && f_dstart > 0.0)
      {
         m_daily_start_equity = f_dstart;
         m_daily_peak_equity  = MathMax(base_eq, MathMax(f_dpeak, f_dstart));
      }
      else
      {
         m_daily_start_equity = MathMax(eq, bal);
         m_daily_peak_equity  = m_daily_start_equity;
      }

      if(has_file && f_day == today)
         m_daily_peak_equity = MathMax(m_daily_peak_equity, f_dpeak);

      // Restore latched DD Emergency & Safe Mode / Error counters
      bool gv_emg = GlobalVariableCheck(m_gv_dd_emg_key) ? (GlobalVariableGet(m_gv_dd_emg_key) > 0.5) : false;
      m_dd_emergency_latched = (gv_emg || f_emg);

      bool gv_sm = GlobalVariableCheck(m_gv_safe_mode_key) ? (GlobalVariableGet(m_gv_safe_mode_key) > 0.5) : false;
      int gv_sr  = GlobalVariableCheck(m_gv_safe_reason_key) ? (int)GlobalVariableGet(m_gv_safe_reason_key) : 0;
      int gv_err = GlobalVariableCheck(m_gv_consec_err_key) ? (int)GlobalVariableGet(m_gv_consec_err_key) : 0;

      m_safe_mode_latched   = (gv_sm || f_sm);
      m_safe_reason_latched = (gv_sm ? gv_sr : (f_sm ? f_sreason : 0));
      m_consecutive_errors  = MathMax(gv_err, f_cerr);

      m_server_day_yyyymmdd = today;
      m_initialized = true;
      PersistState();
      return true;
   }

   void UpdateEquityAndRollover(const datetime server_time = 0)
   {
      if(!m_initialized)
         return;

      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      int today  = GetServerDayYYYYMMDD(server_time);
      bool changed = false;

      if(today != m_server_day_yyyymmdd)
      {
         m_server_day_yyyymmdd = today;
         m_daily_start_equity  = MathMax(eq, bal);
         m_daily_peak_equity   = m_daily_start_equity;
         changed = true;
      }

      if(eq > m_daily_peak_equity)
      {
         m_daily_peak_equity = eq;
         changed = true;
      }

      if(eq > m_equity_hwm)
      {
         m_equity_hwm = eq;
         changed = true;
      }

      if(changed)
         PersistState();
   }

   void SetDrawdownSnapshot(const double daily_start_eq,
                            const double daily_peak_eq,
                            const double acct_peak_eq,
                            const int server_day_key,
                            const bool emergency_triggered)
   {
      if(!m_initialized)
         return;

      bool changed = false;
      if(daily_start_eq > 0.0 && MathAbs(daily_start_eq - m_daily_start_equity) > 1e-6)
      {
         m_daily_start_equity = daily_start_eq;
         changed = true;
      }
      if(daily_peak_eq > 0.0 && MathAbs(daily_peak_eq - m_daily_peak_equity) > 1e-6)
      {
         m_daily_peak_equity = daily_peak_eq;
         changed = true;
      }
      if(acct_peak_eq > 0.0 && MathAbs(acct_peak_eq - m_equity_hwm) > 1e-6)
      {
         m_equity_hwm = acct_peak_eq;
         changed = true;
      }
      if(server_day_key > 0 && server_day_key != m_server_day_yyyymmdd)
      {
         m_server_day_yyyymmdd = server_day_key;
         changed = true;
      }
      if(emergency_triggered != m_dd_emergency_latched)
      {
         m_dd_emergency_latched = emergency_triggered;
         changed = true;
      }
      if(changed)
         PersistState();
   }

   void SetLatchedSafeAndErrors(const bool safe_mode,
                                const int safe_reason,
                                const int consecutive_errors)
   {
      if(!m_initialized)
         return;

      if(safe_mode != m_safe_mode_latched ||
         safe_reason != m_safe_reason_latched ||
         consecutive_errors != m_consecutive_errors)
      {
         m_safe_mode_latched   = safe_mode;
         m_safe_reason_latched = safe_reason;
         m_consecutive_errors  = MathMax(0, consecutive_errors);
         PersistState();
      }
   }

   void ResetDailyStats()
   {
      double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      m_daily_start_equity  = MathMax(eq, bal);
      m_daily_peak_equity   = m_daily_start_equity;
      m_server_day_yyyymmdd = GetServerDayYYYYMMDD();
      PersistState();
   }

   double GetDailyDrawdownPct() const
   {
      if(m_daily_start_equity <= 0.0)
         return 0.0;
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq >= m_daily_start_equity)
         return 0.0;
      return ((m_daily_start_equity - eq) / m_daily_start_equity) * 100.0;
   }

   double GetTotalDrawdownPct() const
   {
      if(m_equity_hwm <= 0.0)
         return 0.0;
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq >= m_equity_hwm)
         return 0.0;
      return ((m_equity_hwm - eq) / m_equity_hwm) * 100.0;
   }

   // Strictly reconciles open positions on _Symbol + magic_number from MT5 server truth
   void ReconcileWithServer(PositionSummary &pos_out, BasketSummary &basket_out)
   {
      pos_out.Reset();
      basket_out.Reset();

      double sum_buy_px_vol  = 0.0;
      double sum_sell_px_vol = 0.0;
      datetime oldest_t = 0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;

         string sym = PositionGetString(POSITION_SYMBOL);
         long   mag = PositionGetInteger(POSITION_MAGIC);
         if(sym != m_symbol || mag != m_magic)
            continue;

         ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double vol    = PositionGetDouble(POSITION_VOLUME);
         double price  = PositionGetDouble(POSITION_PRICE_OPEN);
         double profit = PositionGetDouble(POSITION_PROFIT);
         double swap   = PositionGetDouble(POSITION_SWAP);
         datetime ot   = (datetime)PositionGetInteger(POSITION_TIME);

         pos_out.total_count++;
         pos_out.floating_profit += profit;
         pos_out.floating_swap   += swap;

         if(ptype == POSITION_TYPE_BUY)
         {
            pos_out.buy_count++;
            pos_out.buy_volume += vol;
            sum_buy_px_vol     += price * vol;
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            pos_out.sell_count++;
            pos_out.sell_volume += vol;
            sum_sell_px_vol     += price * vol;
         }

         if(oldest_t == 0 || ot < oldest_t)
         {
            oldest_t = ot;
            pos_out.oldest_ticket = ticket;
         }
         if(ot >= pos_out.last_open_time)
         {
            pos_out.last_open_time = ot;
            pos_out.newest_ticket  = ticket;
         }
      }

      if(pos_out.buy_volume > 0.0)
         pos_out.avg_buy_price = sum_buy_px_vol / pos_out.buy_volume;
      if(pos_out.sell_volume > 0.0)
         pos_out.avg_sell_price = sum_sell_px_vol / pos_out.sell_volume;

      pos_out.net_volume       = pos_out.buy_volume - pos_out.sell_volume;
      pos_out.net_floating_pnl = pos_out.floating_profit + pos_out.floating_swap + pos_out.floating_commission;
      pos_out.last_sync_time   = TimeCurrent();

      // Populate BasketSummary from server truth
      if(pos_out.total_count > 0)
      {
         basket_out.is_active           = true;
         basket_out.total_volume        = pos_out.buy_volume + pos_out.sell_volume;
         basket_out.net_exposure_volume = pos_out.net_volume;
         basket_out.basket_pnl          = pos_out.net_floating_pnl;
         basket_out.opened_at           = oldest_t;

         if(pos_out.buy_volume >= pos_out.sell_volume)
         {
            basket_out.primary_direction = DIR_BUY;
            basket_out.grid_levels       = pos_out.buy_count;
            basket_out.hedge_active      = (pos_out.sell_count > 0);
            basket_out.hedge_volume      = pos_out.sell_volume;
         }
         else
         {
            basket_out.primary_direction = DIR_SELL;
            basket_out.grid_levels       = pos_out.sell_count;
            basket_out.hedge_active      = (pos_out.buy_count > 0);
            basket_out.hedge_volume      = pos_out.buy_volume;
         }

         double eq = AccountInfoDouble(ACCOUNT_EQUITY);
         if(eq > 0.0 && basket_out.basket_pnl < 0.0)
            basket_out.basket_dd_pct = (-basket_out.basket_pnl / eq) * 100.0;
         if(basket_out.basket_dd_pct > m_max_basket_dd_pct)
            m_max_basket_dd_pct = basket_out.basket_dd_pct;
         basket_out.max_basket_dd_pct = m_max_basket_dd_pct;
      }
      else
      {
         m_max_basket_dd_pct = 0.0;
      }
   }

   double GetEquityHWM()         const { return m_equity_hwm; }
   double GetDailyStartEquity()  const { return m_daily_start_equity; }
   double GetDailyPeakEquity()   const { return m_daily_peak_equity; }
   int    GetServerDay()         const { return m_server_day_yyyymmdd; }
   bool   IsDDEmergencyLatched() const { return m_dd_emergency_latched; }
   bool   IsSafeModeLatched()    const { return m_safe_mode_latched; }
   int    GetSafeReasonLatched() const { return m_safe_reason_latched; }
   int    GetConsecutiveErrors() const { return m_consecutive_errors; }
};
//=== END BUNDLED: Include/Core/State.mqh ===

//=== BEGIN BUNDLED: Include/Diagnostics/Logger.mqh ===
//+------------------------------------------------------------------+
//|                                                       Logger.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Structured Event Logger (Bounded Memory, No Credentials)  |
//+------------------------------------------------------------------+


enum ENUM_LOG_LEVEL
{
   LOG_DEBUG = 0,
   LOG_INFO,
   LOG_WARN,
   LOG_ERROR,
   LOG_CRITICAL
};

struct LogEntry
{
   datetime       timestamp;
   ENUM_LOG_LEVEL level;
   string         module;
   string         event_name;
   string         message;
};

class CLogger
{
private:
   string         m_symbol;
   long           m_magic;
   ENUM_LOG_LEVEL m_min_level;
   bool           m_file_enabled;
   int            m_file_handle;
   string         m_log_filename;

   LogEntry       m_ring[OB_MAX_LOG_RING_BUFFER];
   int            m_head;
   int            m_count;

   string         m_last_error_text;
   datetime       m_last_event_time;

   string LevelToString(const ENUM_LOG_LEVEL lvl) const
   {
      switch(lvl)
      {
         case LOG_DEBUG:    return "DEBUG";
         case LOG_INFO:     return "INFO";
         case LOG_WARN:     return "WARN";
         case LOG_ERROR:    return "ERROR";
         case LOG_CRITICAL: return "CRIT";
         default:           return "INFO";
      }
   }

   void PushRing(const LogEntry &entry)
   {
      m_ring[m_head] = entry;
      m_head = (m_head + 1) % OB_MAX_LOG_RING_BUFFER;
      if(m_count < OB_MAX_LOG_RING_BUFFER)
         m_count++;
   }

   void OpenLogFile()
   {
      if(!m_file_enabled || m_file_handle != INVALID_HANDLE)
         return;

      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      m_log_filename = StringFormat("OB_MAAT_%s_%I64d_%04d%02d%02d.log",
                                    m_symbol, m_magic, dt.year, dt.mon, dt.day);
      m_file_handle = FileOpen(m_log_filename,
                               FILE_WRITE | FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(m_file_handle != INVALID_HANDLE)
         FileSeek(m_file_handle, 0, SEEK_END);
   }

public:
   CLogger()
   {
      m_symbol          = _Symbol;
      m_magic           = OB_DEFAULT_MAGIC_NUMBER;
      m_min_level       = LOG_INFO;
      m_file_enabled    = false;
      m_file_handle     = INVALID_HANDLE;
      m_log_filename    = "";
      m_head            = 0;
      m_count           = 0;
      m_last_error_text = "";
      m_last_event_time = 0;
   }

   ~CLogger()
   {
      Deinit();
   }

   void Init(const string symbol,
             const long magic,
             const ENUM_LOG_LEVEL min_level = LOG_INFO,
             const bool enable_file = false)
   {
      m_symbol       = symbol;
      m_magic        = magic;
      m_min_level    = min_level;
      m_file_enabled = enable_file;
      m_head         = 0;
      m_count        = 0;

      // In Strategy Tester optimization passes, suppress file I/O and info/debug chatter
      if(MQLInfoInteger(MQL_OPTIMIZATION))
      {
         m_file_enabled = false;
         if(m_min_level < LOG_WARN)
            m_min_level = LOG_WARN;
      }

      if(m_file_enabled)
         OpenLogFile();
   }

   void Deinit()
   {
      if(m_file_handle != INVALID_HANDLE)
      {
         FileFlush(m_file_handle);
         FileClose(m_file_handle);
         m_file_handle = INVALID_HANDLE;
      }
   }

   void SetMinLevel(const ENUM_LOG_LEVEL lvl) { m_min_level = lvl; }

   void Log(const ENUM_LOG_LEVEL level,
            const string module,
            const string event_name,
            const string details)
   {
      datetime now = TimeCurrent();
      m_last_event_time = now;

      if(level >= LOG_ERROR)
         m_last_error_text = StringFormat("[%s] %s: %s", module, event_name, details);

      if(level < m_min_level)
         return;

      LogEntry entry;
      entry.timestamp  = now;
      entry.level      = level;
      entry.module     = module;
      entry.event_name = event_name;
      entry.message    = details;
      PushRing(entry);

      string line = StringFormat("[OB-MAAT][%s][%I64d][%s][%s][%s] %s",
                                 m_symbol, m_magic, LevelToString(level), module, event_name, details);
      Print(line);

      if(m_file_enabled)
      {
         OpenLogFile();
         if(m_file_handle != INVALID_HANDLE)
         {
            FileWriteString(m_file_handle, TimeToString(now, TIME_DATE | TIME_SECONDS) + " " + line + "\r\n");
            // Avoid synchronous disk flush per line in Strategy Tester (flushed on errors & Deinit)
            if(!MQLInfoInteger(MQL_TESTER) || level >= LOG_ERROR)
               FileFlush(m_file_handle);
         }
      }
   }

   void Debug(const string mod, const string evt, const string msg)    { Log(LOG_DEBUG, mod, evt, msg); }
   void Info(const string mod, const string evt, const string msg)     { Log(LOG_INFO, mod, evt, msg); }
   void Warn(const string mod, const string evt, const string msg)     { Log(LOG_WARN, mod, evt, msg); }
   void Error(const string mod, const string evt, const string msg)    { Log(LOG_ERROR, mod, evt, msg); }
   void Critical(const string mod, const string evt, const string msg) { Log(LOG_CRITICAL, mod, evt, msg); }

   string   GetLastErrorText() const { return m_last_error_text; }
   datetime GetLastEventTime() const { return m_last_event_time; }
   int      GetRecentCount()   const { return m_count; }

   bool GetRecentEntry(const int reverse_idx, LogEntry &out_entry) const
   {
      if(reverse_idx < 0 || reverse_idx >= m_count)
         return false;
      int idx = (m_head - 1 - reverse_idx + OB_MAX_LOG_RING_BUFFER) % OB_MAX_LOG_RING_BUFFER;
      out_entry = m_ring[idx];
      return true;
   }
};
//=== END BUNDLED: Include/Diagnostics/Logger.mqh ===

//=== BEGIN BUNDLED: Include/Diagnostics/Performance.mqh ===
//+------------------------------------------------------------------+
//|                                                  Performance.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Bounded Memory, Handle & Latency Monitor (1 GB VPS Safe)    |
//+------------------------------------------------------------------+


class CPerformanceMonitor
{
private:
   datetime m_start_time;
   ulong    m_cycle_start_us;
   double   m_last_cycle_ms;
   double   m_peak_cycle_ms;
   int      m_active_handles;
   int      m_max_handles;
   int      m_max_chart_objects;
   int      m_memory_limit_mb;
   int      m_used_memory_mb;
   int      m_avail_memory_mb;
   datetime m_last_mem_check;

public:
   CPerformanceMonitor()
   {
      m_start_time        = 0;
      m_cycle_start_us    = 0;
      m_last_cycle_ms     = 0.0;
      m_peak_cycle_ms     = 0.0;
      m_active_handles    = 0;
      m_max_handles       = 16;
      m_max_chart_objects = 250;
      m_memory_limit_mb   = 768;   // Conservative ceiling for 1 GB RAM VPS
      m_used_memory_mb    = 0;
      m_avail_memory_mb   = 0;
      m_last_mem_check    = 0;
   }

   void Init(const int max_handles = 16,
             const int max_chart_objects = 250,
             const int memory_limit_mb = 768)
   {
      m_start_time        = TimeCurrent();
      m_last_cycle_ms     = 0.0;
      m_peak_cycle_ms     = 0.0;
      m_active_handles    = 0;
      m_max_handles       = MathMax(4, max_handles);
      m_max_chart_objects = MathMax(50, max_chart_objects);
      m_memory_limit_mb   = MathMax(256, memory_limit_mb);
      RefreshMemoryStats();
   }

   void BeginCycle()
   {
      m_cycle_start_us = GetMicrosecondCount();
   }

   void EndCycle()
   {
      ulong elapsed_us = GetMicrosecondCount() - m_cycle_start_us;
      m_last_cycle_ms = (double)elapsed_us / 1000.0;
      if(m_last_cycle_ms > m_peak_cycle_ms)
         m_peak_cycle_ms = m_last_cycle_ms;
   }

   void RefreshMemoryStats()
   {
      datetime now = TimeCurrent();
      if(m_last_mem_check > 0 && (now - m_last_mem_check) < 10)
         return;
      m_last_mem_check  = now;
      m_used_memory_mb  = (int)TerminalInfoInteger(TERMINAL_MEMORY_USED);
      m_avail_memory_mb = (int)TerminalInfoInteger(TERMINAL_MEMORY_AVAILABLE);
   }

   void RegisterHandle()
   {
      m_active_handles++;
   }

   void UnregisterHandle()
   {
      if(m_active_handles > 0)
         m_active_handles--;
   }

   bool IsMemoryHealthy()
   {
      RefreshMemoryStats();
      if(m_used_memory_mb > 0 && m_used_memory_mb >= m_memory_limit_mb)
         return false;
      if(m_active_handles > m_max_handles)
         return false;
      return true;
   }

   bool IsChartObjectCountHealthy(const long chart_id = 0) const
   {
      int total = ObjectsTotal(chart_id);
      return (total <= m_max_chart_objects);
   }

   long   GetUptimeSeconds() const
   {
      if(m_start_time <= 0)
         return 0;
      return MathMax(0, (long)(TimeCurrent() - m_start_time));
   }

   double GetLastCycleMs()   const { return m_last_cycle_ms; }
   double GetPeakCycleMs()   const { return m_peak_cycle_ms; }
   int    GetActiveHandles() const { return m_active_handles; }
   int    GetUsedMemoryMB()  const { return m_used_memory_mb; }
   int    GetAvailMemoryMB() const { return m_avail_memory_mb; }
};
//=== END BUNDLED: Include/Diagnostics/Performance.mqh ===

//=== BEGIN BUNDLED: Include/AI/ONNX.mqh ===
//+------------------------------------------------------------------+
//|                                                         ONNX.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Native MQL5 Binary Model (.obm OBM2) Loader & Inference Engine |
//|   (Zero ONNX Runtime / Zero Python Service Dependency)           |
//+------------------------------------------------------------------+


#define OB_OBM_HEADER_BYTES   24
#define OB_OBM_MAX_FILE_BYTES (25 * 1024 * 1024)
#define OB_OBM_MAX_TREES      2000
#define OB_OBM_MAX_NODES      500000
#define OB_OBM_MAX_DEPTH      256

union _OBMBytes32
{
   uint  u;
   int   i;
   float f;
};

//+------------------------------------------------------------------+
//| Model Specification & Validation Contract                        |
//+------------------------------------------------------------------+
struct ONNXModelSpec
{
   string model_key;
   string file_path;
   string version;
   string expected_sha256;
   string input_name;
   string output_name;
   int    input_dim;
   int    output_dim;
   bool   required;

   void Reset()
   {
      model_key       = "";
      file_path       = "";
      version         = "2.0.0";
      expected_sha256 = "";
      input_name      = "features";
      output_name     = "probabilities";
      input_dim       = 24;
      output_dim      = 3;
      required        = false;
   }
};

//+------------------------------------------------------------------+
//| Native Pure-MQL5 OBM2 Model Runner (Zero External Runtime)       |
//+------------------------------------------------------------------+
class CONNXModelRunner
{
private:
   ONNXModelSpec      m_spec;
   bool               m_loaded;
   ENUM_SYSTEM_STATUS m_status;
   string             m_last_error;
   double             m_last_inference_ms;
   datetime           m_last_inference_at;
   string             m_computed_sha256;

   // OBM2 flat model state
   int                m_n_features;
   int                m_n_classes;
   int                m_n_trees;
   int                m_total_nodes;
   double             m_model_temperature;
   double             m_scaler_mean[];
   double             m_scaler_scale[];
   int                m_tree_offsets[];
   int                m_node_left[];
   int                m_node_right[];
   int                m_node_feat[];
   float              m_node_thresh[];
   float              m_node_probs[];

   static ushort      ReadU16(const uchar &buf[], const int pos)
   {
      return (ushort)((uint)buf[pos] | ((uint)buf[pos + 1] << 8));
   }

   static uint        ReadU32(const uchar &buf[], const int pos)
   {
      return ((uint)buf[pos] |
              ((uint)buf[pos + 1] << 8) |
              ((uint)buf[pos + 2] << 16) |
              ((uint)buf[pos + 3] << 24));
   }

   static int         ReadI32(const uchar &buf[], const int pos)
   {
      _OBMBytes32 c;
      c.u = ReadU32(buf, pos);
      return c.i;
   }

   static float       ReadF32(const uchar &buf[], const int pos)
   {
      _OBMBytes32 c;
      c.u = ReadU32(buf, pos);
      return c.f;
   }

   bool               ResolveFileLocation(const string rel_path, int &common_flag) const
   {
      bool has_local  = FileIsExist(rel_path, 0);
      bool has_common = FileIsExist(rel_path, FILE_COMMON);
      if(has_local && has_common)
      {
         long t_local  = (long)FileGetInteger(rel_path, FILE_MODIFY_DATE, false);
         long t_common = (long)FileGetInteger(rel_path, FILE_MODIFY_DATE, true);
         common_flag   = (t_common > t_local) ? FILE_COMMON : 0;
         return true;
      }
      if(has_local)
      {
         common_flag = 0;
         return true;
      }
      if(has_common)
      {
         common_flag = FILE_COMMON;
         return true;
      }
      return false;
   }

   bool               LoadAndValidateOBM(const string rel_path, const int common_flag)
   {
      int fh = FileOpen(rel_path, FILE_READ | FILE_BIN | common_flag);
      if(fh == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Cannot open OBM2 model: %s (err=%d)", rel_path, GetLastError());
         return false;
      }

      ulong fsize = FileSize(fh);
      if(fsize < OB_OBM_HEADER_BYTES || fsize > OB_OBM_MAX_FILE_BYTES)
      {
         FileClose(fh);
         m_last_error = StringFormat("Invalid OBM2 file size (%I64u bytes): %s", fsize, rel_path);
         return false;
      }

      uchar data[];
      ArrayResize(data, (int)fsize);
      uint read_bytes = FileReadArray(fh, data, 0, (int)fsize);
      FileClose(fh);

      if(read_bytes != (uint)fsize)
      {
         m_last_error = StringFormat("Failed to read OBM2 bytes (%u/%I64u): %s", read_bytes, fsize, rel_path);
         return false;
      }

      // Compute SHA-256 and enforce manifest checksum
      uchar empty_key[];
      uchar hash[];
      int hash_len = CryptEncode(CRYPT_HASH_SHA256, data, empty_key, hash);
      if(hash_len <= 0)
      {
         m_last_error = StringFormat("SHA-256 computation failed (err=%d)", GetLastError());
         return false;
      }
      m_computed_sha256 = "";
      for(int i = 0; i < hash_len; i++)
         m_computed_sha256 += StringFormat("%02x", hash[i]);

      if(StringLen(m_spec.expected_sha256) > 0)
      {
         string expected_lower = m_spec.expected_sha256;
         StringToLower(expected_lower);
         if(m_computed_sha256 != expected_lower)
         {
            m_last_error = StringFormat("OBM2 SHA-256 mismatch for %s", rel_path);
            return false;
         }
      }

      // Validate OBM2 24-byte header
      if(data[0] != 'O' || data[1] != 'B' || data[2] != 'M' || data[3] != '2')
      {
         m_last_error = StringFormat("Invalid OBM2 magic header in %s", rel_path);
         return false;
      }

      int fmt_ver    = (int)ReadU16(data, 4);
      int model_type = (int)ReadU16(data, 6);
      int n_feat     = (int)ReadU16(data, 8);
      int n_cls      = (int)ReadU16(data, 10);
      uint n_trees_u = ReadU32(data, 12);
      uint n_nodes_u = ReadU32(data, 16);
      float temp_f   = ReadF32(data, 20);

      if(fmt_ver != 2 || model_type != 1)
      {
         m_last_error = StringFormat("Unsupported OBM2 version/type (v=%d, type=%d)", fmt_ver, model_type);
         return false;
      }
      if(n_feat != m_spec.input_dim || n_cls != m_spec.output_dim)
      {
         m_last_error = StringFormat("OBM2 shape mismatch: got (%d,%d), expected (%d,%d)",
                                     n_feat, n_cls, m_spec.input_dim, m_spec.output_dim);
         return false;
      }
      if(n_trees_u == 0 || n_trees_u > OB_OBM_MAX_TREES || n_nodes_u == 0 || n_nodes_u > OB_OBM_MAX_NODES)
      {
         m_last_error = StringFormat("OBM2 tree/node bounds exceeded (trees=%u, nodes=%u)", n_trees_u, n_nodes_u);
         return false;
      }
      if(!MathIsValidNumber(temp_f) || temp_f <= 0.0f)
      {
         m_last_error = "OBM2 invalid temperature";
         return false;
      }

      int n_trees     = (int)n_trees_u;
      int total_nodes = (int)n_nodes_u;
      ulong expected_bytes = (ulong)OB_OBM_HEADER_BYTES +
                             4ULL * (ulong)(2 * n_feat + n_trees + 4 * total_nodes + total_nodes * n_cls);
      if(fsize != expected_bytes)
      {
         m_last_error = StringFormat("OBM2 truncated/corrupt size (%I64u != %I64u)", fsize, expected_bytes);
         return false;
      }

      m_n_features        = n_feat;
      m_n_classes         = n_cls;
      m_n_trees           = n_trees;
      m_total_nodes       = total_nodes;
      m_model_temperature = (double)temp_f;

      ArrayResize(m_scaler_mean, m_n_features);
      ArrayResize(m_scaler_scale, m_n_features);
      ArrayResize(m_tree_offsets, m_n_trees);
      ArrayResize(m_node_left, m_total_nodes);
      ArrayResize(m_node_right, m_total_nodes);
      ArrayResize(m_node_feat, m_total_nodes);
      ArrayResize(m_node_thresh, m_total_nodes);
      ArrayResize(m_node_probs, m_total_nodes * m_n_classes);

      int pos = OB_OBM_HEADER_BYTES;
      for(int f = 0; f < m_n_features; f++)
      {
         float v = ReadF32(data, pos); pos += 4;
         if(!MathIsValidNumber(v)) { m_last_error = "OBM2 NaN scaler mean"; return false; }
         m_scaler_mean[f] = (double)v;
      }
      for(int f = 0; f < m_n_features; f++)
      {
         float v = ReadF32(data, pos); pos += 4;
         if(!MathIsValidNumber(v)) { m_last_error = "OBM2 NaN scaler scale"; return false; }
         m_scaler_scale[f] = (MathAbs((double)v) > 1e-12) ? (double)v : 1.0;
      }
      for(int t = 0; t < m_n_trees; t++)
      {
         int off = ReadI32(data, pos); pos += 4;
         if(off < 0 || off >= m_total_nodes) { m_last_error = "OBM2 tree offset out of bounds"; return false; }
         m_tree_offsets[t] = off;
      }
      for(int n = 0; n < m_total_nodes; n++) { m_node_left[n]  = ReadI32(data, pos); pos += 4; }
      for(int n = 0; n < m_total_nodes; n++) { m_node_right[n] = ReadI32(data, pos); pos += 4; }
      for(int n = 0; n < m_total_nodes; n++) { m_node_feat[n]  = ReadI32(data, pos); pos += 4; }
      for(int n = 0; n < m_total_nodes; n++) { m_node_thresh[n]= ReadF32(data, pos); pos += 4; }

      int total_probs = m_total_nodes * m_n_classes;
      for(int p = 0; p < total_probs; p++)
      {
         float pv = ReadF32(data, pos); pos += 4;
         if(!MathIsValidNumber(pv) || pv < 0.0f)
         {
            m_last_error = "OBM2 invalid node probability";
            return false;
         }
         m_node_probs[p] = pv;
      }

      // Structural node-bounds validation
      for(int n = 0; n < m_total_nodes; n++)
      {
         int feat = m_node_feat[n];
         if(feat == -1)
            continue;
         if(feat < 0 || feat >= m_n_features)
         {
            m_last_error = StringFormat("OBM2 node[%d] feature out of bounds (%d)", n, feat);
            return false;
         }
         if(m_node_left[n] < 0 || m_node_left[n] >= m_total_nodes ||
            m_node_right[n] < 0 || m_node_right[n] >= m_total_nodes)
         {
            m_last_error = StringFormat("OBM2 node[%d] child index out of bounds", n);
            return false;
         }
         if(!MathIsValidNumber(m_node_thresh[n]))
         {
            m_last_error = StringFormat("OBM2 node[%d] NaN threshold", n);
            return false;
         }
      }

      return true;
   }

public:
                      CONNXModelRunner()
   {
      m_spec.Reset();
      m_loaded            = false;
      m_status            = STATUS_NOT_AVAILABLE;
      m_last_error        = "Not initialized";
      m_last_inference_ms = 0.0;
      m_last_inference_at = 0;
      m_computed_sha256   = "";
      m_n_features        = 0;
      m_n_classes         = 0;
      m_n_trees           = 0;
      m_total_nodes       = 0;
      m_model_temperature = 1.0;
   }

                     ~CONNXModelRunner()
   {
      Release();
   }

   bool               Init(const ONNXModelSpec &spec)
   {
      Release();
      m_spec = spec;

      if(StringLen(m_spec.file_path) == 0)
      {
         m_status     = STATUS_NOT_AVAILABLE;
         m_last_error = "Empty model path";
         return false;
      }

      int common_flag = 0;
      if(!ResolveFileLocation(m_spec.file_path, common_flag))
      {
         m_status     = STATUS_NOT_AVAILABLE;
         m_last_error = StringFormat("OBM2 model absent: %s", m_spec.file_path);
         return false;
      }

      if(!LoadAndValidateOBM(m_spec.file_path, common_flag))
      {
         Release();
         m_status = STATUS_ERROR;
         return false;
      }

      m_loaded     = true;
      m_status     = STATUS_ACTIVE;
      m_last_error = "";
      return true;
   }

   void               Release()
   {
      m_loaded      = false;
      m_n_features  = 0;
      m_n_classes   = 0;
      m_n_trees     = 0;
      m_total_nodes = 0;
      ArrayFree(m_scaler_mean);
      ArrayFree(m_scaler_scale);
      ArrayFree(m_tree_offsets);
      ArrayFree(m_node_left);
      ArrayFree(m_node_right);
      ArrayFree(m_node_feat);
      ArrayFree(m_node_thresh);
      ArrayFree(m_node_probs);
      if(m_status == STATUS_ACTIVE)
         m_status = STATUS_INACTIVE;
   }

   bool               Run(const float &input_vec[], float &output_vec[])
   {
      if(m_status != STATUS_ACTIVE || !m_loaded || m_n_trees <= 0)
      {
         if(StringLen(m_last_error) == 0)
            m_last_error = "OBM2 model not active";
         return false;
      }

      if(ArraySize(input_vec) != m_spec.input_dim)
      {
         m_last_error = StringFormat("Input vector size mismatch (%d != %d)", ArraySize(input_vec), m_spec.input_dim);
         return false;
      }

      double xs[64];
      for(int i = 0; i < m_n_features; i++)
      {
         if(!MathIsValidNumber(input_vec[i]))
         {
            m_last_error = StringFormat("Input feature[%d] is NaN/Inf", i);
            return false;
         }
         xs[i] = ((double)input_vec[i] - m_scaler_mean[i]) / m_scaler_scale[i];
      }

      double acc[16];
      for(int c = 0; c < m_n_classes; c++)
         acc[c] = 0.0;

      ulong t0 = GetMicrosecondCount();
      for(int t = 0; t < m_n_trees; t++)
      {
         int node = m_tree_offsets[t];
         bool reached_leaf = false;
         for(int step = 0; step < OB_OBM_MAX_DEPTH; step++)
         {
            int feat = m_node_feat[node];
            if(feat < 0)
            {
               int base = node * m_n_classes;
               for(int c = 0; c < m_n_classes; c++)
                  acc[c] += (double)m_node_probs[base + c];
               reached_leaf = true;
               break;
            }
            if(xs[feat] <= (double)m_node_thresh[node])
               node = m_node_left[node];
            else
               node = m_node_right[node];
         }
         if(!reached_leaf)
         {
            m_last_error = "OBM2 tree traversal exceeded max depth";
            return false;
         }
      }
      ulong dt = GetMicrosecondCount() - t0;

      ArrayResize(output_vec, m_n_classes);
      double inv_trees = 1.0 / (double)m_n_trees;
      for(int c = 0; c < m_n_classes; c++)
      {
         output_vec[c] = (float)(acc[c] * inv_trees);
         if(!MathIsValidNumber(output_vec[c]))
         {
            m_last_error = StringFormat("OBM2 output[%d] is NaN/Inf", c);
            return false;
         }
      }

      m_last_inference_ms = (double)dt / 1000.0;
      m_last_inference_at = TimeCurrent();
      m_last_error        = "";
      return true;
   }

   static string      SanitizeSymbolToken(const string symbol)
   {
      int len = StringLen(symbol);
      if(len <= 0)
         return "UNKNOWN";

      string out = "";
      for(int i = 0; i < len; i++)
      {
         ushort ch = StringGetCharacter(symbol, i);
         if(ch < 32 || ch == '/' || ch == '\\' || ch == ':' || ch == '*' ||
            ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|' || ch == ' ')
            out += "_";
         else
            out += ShortToString(ch);
      }
      return (StringLen(out) > 0) ? out : "UNKNOWN";
   }

   static bool        IsJsonNumberChar(const ushort ch)
   {
      return ((ch >= '0' && ch <= '9') || ch == '.' || ch == '-' || ch == '+' || ch == 'e' || ch == 'E');
   }

   // Minimal JSON number reader for Models/calibration*.json (no external parser needed)
   static bool        ReadJsonNumber(const string rel_path, const string key, double &out_value)
   {
      out_value = 0.0;
      const int common_flag = FileIsExist(rel_path, 0) ? 0 : FILE_COMMON;
      if(!FileIsExist(rel_path, common_flag))
         return false;

      int fh = FileOpen(rel_path, FILE_READ | FILE_TXT | FILE_ANSI | common_flag);
      if(fh == INVALID_HANDLE)
         return false;

      string txt = "";
      while(!FileIsEnding(fh) && StringLen(txt) < 65536)
         txt += FileReadString(fh) + "\n";
      FileClose(fh);

      const string needle = "\"" + key + "\"";
      const int pos = StringFind(txt, needle);
      if(pos < 0)
         return false;

      const int colon = StringFind(txt, ":", pos + StringLen(needle));
      if(colon < 0)
         return false;

      const int len = StringLen(txt);
      int start = colon + 1;
      while(start < len && StringGetCharacter(txt, start) <= ' ')
         start++;

      int end = start;
      while(end < len && IsJsonNumberChar(StringGetCharacter(txt, end)))
         end++;

      if(end <= start)
         return false;

      const double value = StringToDouble(StringSubstr(txt, start, end - start));
      if(!MathIsValidNumber(value))
         return false;

      out_value = value;
      return true;
   }

   // Resolve calibration temperature: per-symbol file first, then shared file
   static double      ResolveCalibrationTemperature(const string key, const string symbol)
   {
      double value = 0.0;
      const string sym_token = SanitizeSymbolToken(symbol);
      if(StringLen(sym_token) > 0 && sym_token != "UNKNOWN"
         && ReadJsonNumber("Models/calibration_" + sym_token + ".json", key, value))
         return value;
      if(ReadJsonNumber("Models/calibration.json", key, value))
         return value;
      return 1.0;
   }

   static bool        ModelFileExists(const string rel_path)
   {
      if(StringLen(rel_path) == 0)
         return false;
      return (FileIsExist(rel_path, 0) || FileIsExist(rel_path, FILE_COMMON));
   }

   static string      ResolveSymbolModelPath(const string base_prefix, const string symbol, const string version_suffix = "_v2.obm")
   {
      string sym_token = SanitizeSymbolToken(symbol);
      if(StringLen(sym_token) > 0 && sym_token != "UNKNOWN")
      {
         string sym_path = base_prefix + "_" + sym_token + version_suffix;
         if(ModelFileExists(sym_path))
            return sym_path;
      }
      return base_prefix + version_suffix;
   }

   // Extract a JSON object block "{...}" for a given key starting from search_from
   static bool        ExtractJsonObjectBlock(const string &txt, const string key, const int search_from, string &out_block)
   {
      out_block = "";
      const string needle = "\"" + key + "\"";
      const int pos = StringFind(txt, needle, search_from);
      if(pos < 0)
         return false;
      const int colon = StringFind(txt, ":", pos + StringLen(needle));
      if(colon < 0)
         return false;
      const int brace_start = StringFind(txt, "{", colon + 1);
      if(brace_start < 0)
         return false;

      const int len = StringLen(txt);
      int depth = 0;
      bool in_str = false;
      for(int i = brace_start; i < len; i++)
      {
         ushort ch = StringGetCharacter(txt, i);
         if(ch == '"' && (i == 0 || StringGetCharacter(txt, i - 1) != '\\'))
            in_str = !in_str;
         if(in_str)
            continue;
         if(ch == '{')
            depth++;
         else if(ch == '}')
         {
            depth--;
            if(depth == 0)
            {
               out_block = StringSubstr(txt, brace_start, i - brace_start + 1);
               return true;
            }
         }
      }
      return false;
   }

   static bool        ExtractJsonStringValue(const string &txt, const string key, string &out_val)
   {
      out_val = "";
      const string needle = "\"" + key + "\"";
      const int pos = StringFind(txt, needle);
      if(pos < 0)
         return false;
      const int colon = StringFind(txt, ":", pos + StringLen(needle));
      if(colon < 0)
         return false;
      const int q1 = StringFind(txt, "\"", colon + 1);
      if(q1 < 0)
         return false;
      const int q2 = StringFind(txt, "\"", q1 + 1);
      if(q2 < 0)
         return false;
      out_val = StringSubstr(txt, q1 + 1, q2 - q1 - 1);
      return true;
   }

   // DEF-009: Resolve expected file, version, and SHA-256 from Models/manifest.json
   static bool        ResolveManifestModelSpec(const string model_key,
                                               const string symbol,
                                               string &out_file,
                                               string &out_version,
                                               string &out_sha256)
   {
      out_file    = "";
      out_version = "2.0.0";
      out_sha256  = "";

      const string manifest_path = "Models/manifest.json";
      bool has_local  = FileIsExist(manifest_path, 0);
      bool has_common = FileIsExist(manifest_path, FILE_COMMON);
      if(!has_local && !has_common)
         return false;

      int common_flag = 0;
      if(has_local && has_common)
      {
         long t_local  = (long)FileGetInteger(manifest_path, FILE_MODIFY_DATE, false);
         long t_common = (long)FileGetInteger(manifest_path, FILE_MODIFY_DATE, true);
         common_flag   = (t_common > t_local) ? FILE_COMMON : 0;
      }
      else if(has_common)
         common_flag = FILE_COMMON;

      int fh = FileOpen(manifest_path, FILE_READ | FILE_TXT | FILE_ANSI | common_flag);
      if(fh == INVALID_HANDLE)
         return false;

      string txt = "";
      while(!FileIsEnding(fh) && StringLen(txt) < 262144)
         txt += FileReadString(fh) + "\n";
      FileClose(fh);

      string target_block = "";
      const string sym_token = SanitizeSymbolToken(symbol);
      string sym_models_block = "";
      if(StringLen(sym_token) > 0 && sym_token != "UNKNOWN" &&
         ExtractJsonObjectBlock(txt, "symbol_models", 0, sym_models_block))
      {
         string sym_block = "";
         if(ExtractJsonObjectBlock(sym_models_block, sym_token, 0, sym_block))
            ExtractJsonObjectBlock(sym_block, model_key, 0, target_block);
      }

      if(StringLen(target_block) == 0)
      {
         string models_block = "";
         if(ExtractJsonObjectBlock(txt, "models", 0, models_block))
            ExtractJsonObjectBlock(models_block, model_key, 0, target_block);
      }

      if(StringLen(target_block) == 0)
         return false;

      ExtractJsonStringValue(target_block, "file", out_file);
      string ver = "";
      if(ExtractJsonStringValue(target_block, "version", ver) && StringLen(ver) > 0)
         out_version = ver;
      ExtractJsonStringValue(target_block, "sha256", out_sha256);
      return (StringLen(out_file) > 0);
   }

   ENUM_SYSTEM_STATUS GetStatus() const          { return m_status; }
   string             GetModelVersion() const    { return m_spec.version; }
   string             GetFilePath() const        { return m_spec.file_path; }
   string             GetComputedSHA256() const  { return m_computed_sha256; }
   double             GetLastInferenceMs() const { return m_last_inference_ms; }
   datetime           GetLastInferenceAt() const { return m_last_inference_at; }
   string             GetLastErrorText() const   { return m_last_error; }
   bool               IsActive() const           { return (m_status == STATUS_ACTIVE && m_loaded); }
};
//=== END BUNDLED: Include/AI/ONNX.mqh ===

//=== BEGIN BUNDLED: Include/AI/Features.mqh ===
//+------------------------------------------------------------------+
//|                                                     Features.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Local Feature Extraction & Schema Normalization          |
//+------------------------------------------------------------------+


#define OB_AI_FEATURE_SCHEMA_VERSION "1.0.0"
#define OB_AI_MARKET_FEATURE_COUNT   24
#define OB_AI_RECOVERY_FEATURE_COUNT 32
#define OB_AI_FEATURE_CLIP_MIN       -5.0
#define OB_AI_FEATURE_CLIP_MAX       5.0

//+------------------------------------------------------------------+
//| Single-Symbol Feature Extractor (No Market Watch Scanning)       |
//+------------------------------------------------------------------+
class CAIFeatureExtractor
{
private:
   ENUM_TIMEFRAMES m_tf;
   bool            m_initialized;
   string          m_last_error;
   int             m_last_clipped_count;
   double          m_last_drift_ratio;

   // Cached indicator handles (strictly _Symbol)
   int             m_h_atr;
   int             m_h_ema20;
   int             m_h_ema50;
   int             m_h_ema200;
   int             m_h_rsi14;
   int             m_h_adx14;
   int             m_h_bands;
   int             m_h_h1_ema20;
   int             m_h_h1_ema50;
   int             m_h_h1_atr;

   double          ClampFeature(const double val, int &clipped_count) const
   {
      if(!MathIsValidNumber(val))
      {
         clipped_count++;
         return 0.0;
      }
      if(val < OB_AI_FEATURE_CLIP_MIN) { clipped_count++; return OB_AI_FEATURE_CLIP_MIN; }
      if(val > OB_AI_FEATURE_CLIP_MAX) { clipped_count++; return OB_AI_FEATURE_CLIP_MAX; }
      return val;
   }

   double          ClampFeature(const double val) const
   {
      int dummy = 0;
      return ClampFeature(val, dummy);
   }

   bool            ReadBuffer(const int handle, const int buffer_idx, const int start_pos, const int count, double &dst[])
   {
      if(handle == INVALID_HANDLE)
      {
         m_last_error = "Invalid indicator handle";
         return false;
      }
      ArrayResize(dst, count);
      ArraySetAsSeries(dst, true);
      int copied = CopyBuffer(handle, buffer_idx, start_pos, count, dst);
      if(copied < count)
      {
         m_last_error = StringFormat("CopyBuffer insufficient bars (%d < %d)", copied, count);
         return false;
      }
      for(int i = 0; i < count; i++)
      {
         if(!MathIsValidNumber(dst[i]))
         {
            m_last_error = "Indicator buffer contains NaN/Inf";
            return false;
         }
      }
      return true;
   }

   void            ReleaseHandle(int &handle)
   {
      if(handle != INVALID_HANDLE)
      {
         IndicatorRelease(handle);
         handle = INVALID_HANDLE;
      }
   }

public:
                   CAIFeatureExtractor()
   {
      m_tf                 = PERIOD_CURRENT;
      m_initialized        = false;
      m_last_error         = "";
      m_last_clipped_count = 0;
      m_last_drift_ratio   = 0.0;
      m_h_atr       = INVALID_HANDLE;
      m_h_ema20     = INVALID_HANDLE;
      m_h_ema50     = INVALID_HANDLE;
      m_h_ema200    = INVALID_HANDLE;
      m_h_rsi14     = INVALID_HANDLE;
      m_h_adx14     = INVALID_HANDLE;
      m_h_bands     = INVALID_HANDLE;
      m_h_h1_ema20  = INVALID_HANDLE;
      m_h_h1_ema50  = INVALID_HANDLE;
      m_h_h1_atr    = INVALID_HANDLE;
   }

                  ~CAIFeatureExtractor()
   {
      Deinit();
   }

   bool            Init(const ENUM_TIMEFRAMES tf = PERIOD_CURRENT)
   {
      Deinit();
      m_tf = tf;

      // Strictly _Symbol only
      m_h_atr      = iATR(_Symbol, m_tf, 14);
      m_h_ema20    = iMA(_Symbol, m_tf, 20, 0, MODE_EMA, PRICE_CLOSE);
      m_h_ema50    = iMA(_Symbol, m_tf, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_h_ema200   = iMA(_Symbol, m_tf, 200, 0, MODE_EMA, PRICE_CLOSE);
      m_h_rsi14    = iRSI(_Symbol, m_tf, 14, PRICE_CLOSE);
      m_h_adx14    = iADX(_Symbol, m_tf, 14);
      m_h_bands    = iBands(_Symbol, m_tf, 20, 0, 2.0, PRICE_CLOSE);

      m_h_h1_ema20 = iMA(_Symbol, PERIOD_H1, 20, 0, MODE_EMA, PRICE_CLOSE);
      m_h_h1_ema50 = iMA(_Symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_h_h1_atr   = iATR(_Symbol, PERIOD_H1, 14);

      if(m_h_atr == INVALID_HANDLE || m_h_ema20 == INVALID_HANDLE || m_h_ema50 == INVALID_HANDLE ||
         m_h_ema200 == INVALID_HANDLE || m_h_rsi14 == INVALID_HANDLE || m_h_adx14 == INVALID_HANDLE ||
         m_h_bands == INVALID_HANDLE || m_h_h1_ema20 == INVALID_HANDLE || m_h_h1_ema50 == INVALID_HANDLE ||
         m_h_h1_atr == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Failed to create indicator handles for %s (err=%d)", _Symbol, GetLastError());
         Deinit();
         return false;
      }

      m_initialized = true;
      m_last_error  = "";
      return true;
   }

   void            Deinit()
   {
      ReleaseHandle(m_h_atr);
      ReleaseHandle(m_h_ema20);
      ReleaseHandle(m_h_ema50);
      ReleaseHandle(m_h_ema200);
      ReleaseHandle(m_h_rsi14);
      ReleaseHandle(m_h_adx14);
      ReleaseHandle(m_h_bands);
      ReleaseHandle(m_h_h1_ema20);
      ReleaseHandle(m_h_h1_ema50);
      ReleaseHandle(m_h_h1_atr);
      m_initialized = false;
   }

   string          GetSchemaVersion() const { return OB_AI_FEATURE_SCHEMA_VERSION; }
   string          GetLastErrorText() const { return m_last_error; }
   bool            IsInitialized() const    { return m_initialized; }
   int             GetLastClippedCount() const { return m_last_clipped_count; }
   double          GetLastDriftRatio() const   { return m_last_drift_ratio; }

   // Build 24 normalized market features from closed bars (shift >= 1)
   bool            ExtractMarketFeatures(float &out_features[])
   {
      if(!m_initialized)
      {
         m_last_error = "FeatureExtractor not initialized";
         return false;
      }

      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      const int bars_needed = 25;
      if(CopyRates(_Symbol, m_tf, 1, bars_needed, rates) < bars_needed)
      {
         m_last_error = StringFormat("Insufficient rates for %s (%d needed)", _Symbol, bars_needed);
         return false;
      }

      double atr[], ema20[], ema50[], ema200[], rsi[], adx_main[], adx_plus[], adx_minus[];
      double bb_mid[], bb_upper[], bb_lower[], h1_ema20[], h1_ema50[], h1_atr[];

      if(!ReadBuffer(m_h_atr, 0, 1, 21, atr))         return false;
      if(!ReadBuffer(m_h_ema20, 0, 1, 5, ema20))      return false;
      if(!ReadBuffer(m_h_ema50, 0, 1, 2, ema50))      return false;
      if(!ReadBuffer(m_h_ema200, 0, 1, 2, ema200))    return false;
      if(!ReadBuffer(m_h_rsi14, 0, 1, 2, rsi))        return false;
      if(!ReadBuffer(m_h_adx14, 0, 1, 2, adx_main))   return false;
      if(!ReadBuffer(m_h_adx14, 1, 1, 2, adx_plus))   return false;
      if(!ReadBuffer(m_h_adx14, 2, 1, 2, adx_minus))  return false;
      if(!ReadBuffer(m_h_bands, 0, 1, 2, bb_mid))     return false;
      if(!ReadBuffer(m_h_bands, 1, 1, 2, bb_upper))   return false;
      if(!ReadBuffer(m_h_bands, 2, 1, 2, bb_lower))   return false;
      if(!ReadBuffer(m_h_h1_ema20, 0, 1, 2, h1_ema20))return false;
      if(!ReadBuffer(m_h_h1_ema50, 0, 1, 2, h1_ema50))return false;
      if(!ReadBuffer(m_h_h1_atr, 0, 1, 2, h1_atr))    return false;

      double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      if(point <= 0.0) point = 0.00001;

      double atr_cur = MathMax(atr[0], point);
      double close0  = rates[0].close;
      if(close0 <= 0.0)
      {
         m_last_error = "Invalid close price";
         return false;
      }

      double atr_sum = 0.0;
      double vol_sum = 0.0;
      for(int i = 0; i < 20; i++)
      {
         atr_sum += atr[i];
         vol_sum += (double)rates[i].tick_volume;
      }
      double atr_mean = MathMax(atr_sum / 20.0, point);
      double vol_mean = MathMax(vol_sum / 20.0, 1.0);

      double bar_range = MathMax(rates[0].high - rates[0].low, point);
      double bb_half   = MathMax(0.5 * (bb_upper[0] - bb_lower[0]), point);
      // DEF-009: Use closed bar's historical spread to match training feature df["spread"]
      double spread_pts= (rates[0].spread > 0) ? (double)rates[0].spread : (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
      double spread_px = spread_pts * point;

      MqlDateTime dt;
      TimeToStruct(rates[0].time, dt);
      double hour_rad = 2.0 * M_PI * ((double)dt.hour / 24.0);
      double h1_atr0  = MathMax(h1_atr[0], point);

      int clipped = 0;
      ArrayResize(out_features, OB_AI_MARKET_FEATURE_COUNT);
      out_features[0]  = (float)ClampFeature((rates[0].close - rates[1].close) / atr_cur, clipped);
      out_features[1]  = (float)ClampFeature((rates[0].close - rates[3].close) / atr_cur, clipped);
      out_features[2]  = (float)ClampFeature((rates[0].close - rates[10].close) / atr_cur, clipped);
      out_features[3]  = (float)ClampFeature((close0 - ema20[0]) / atr_cur, clipped);
      out_features[4]  = (float)ClampFeature((close0 - ema50[0]) / atr_cur, clipped);
      out_features[5]  = (float)ClampFeature((close0 - ema200[0]) / atr_cur, clipped);
      out_features[6]  = (float)ClampFeature((ema20[0] - ema50[0]) / atr_cur, clipped);
      out_features[7]  = (float)ClampFeature((ema20[0] - ema20[3]) / (3.0 * atr_cur), clipped);
      out_features[8]  = (float)ClampFeature((rsi[0] - 50.0) / 25.0, clipped);
      out_features[9]  = (float)ClampFeature((adx_main[0] - 25.0) / 15.0, clipped);
      out_features[10] = (float)ClampFeature((adx_plus[0] - adx_minus[0]) / 50.0, clipped);
      out_features[11] = (float)ClampFeature((atr_cur / close0) * 100.0, clipped);
      out_features[12] = (float)ClampFeature((atr_cur / atr_mean) - 1.0, clipped);
      out_features[13] = (float)ClampFeature(((bb_upper[0] - bb_lower[0]) / close0) * 100.0, clipped);
      out_features[14] = (float)ClampFeature((close0 - bb_mid[0]) / bb_half, clipped);
      out_features[15] = (float)ClampFeature((bar_range / atr_cur) - 1.0, clipped);
      out_features[16] = (float)ClampFeature((rates[0].close - rates[0].open) / bar_range, clipped);
      out_features[17] = (float)ClampFeature((rates[0].high - MathMax(rates[0].open, rates[0].close)) / bar_range, clipped);
      out_features[18] = (float)ClampFeature((MathMin(rates[0].open, rates[0].close) - rates[0].low) / bar_range, clipped);
      out_features[19] = (float)ClampFeature(spread_px / atr_cur, clipped);
      out_features[20] = (float)ClampFeature(((double)rates[0].tick_volume / vol_mean) - 1.0, clipped);
      out_features[21] = (float)ClampFeature((h1_ema20[0] - h1_ema50[0]) / h1_atr0, clipped);
      out_features[22] = (float)ClampFeature(MathSin(hour_rad), clipped);
      out_features[23] = (float)ClampFeature(MathCos(hour_rad), clipped);
      m_last_clipped_count = clipped;
      m_last_drift_ratio   = (double)clipped / (double)OB_AI_MARKET_FEATURE_COUNT;

      for(int i = 0; i < OB_AI_MARKET_FEATURE_COUNT; i++)
      {
         if(!MathIsValidNumber(out_features[i]))
         {
            m_last_error = StringFormat("Feature[%d] is NaN/Inf", i);
            return false;
         }
      }

      m_last_error = "";
      return true;
   }

   // Build 32 normalized features (24 market + 8 position/basket context)
   bool            ExtractRecoveryFeatures(const PositionSummary &pos,
                                           const BasketSummary &basket,
                                           const double equity,
                                           const double margin_level,
                                           float &out_features[])
   {
      float mkt[];
      if(!ExtractMarketFeatures(mkt))
         return false;

      ArrayResize(out_features, OB_AI_RECOVERY_FEATURE_COUNT);
      for(int i = 0; i < OB_AI_MARKET_FEATURE_COUNT; i++)
         out_features[i] = mkt[i];

      double safe_equity = MathMax(equity, 1.0);
      double has_pos     = (pos.total_count > 0) ? 1.0 : 0.0;
      double net_dir     = 0.0;
      if(pos.net_volume > 1e-9)       net_dir = 1.0;
      else if(pos.net_volume < -1e-9) net_dir = -1.0;

      double total_lots  = pos.buy_volume + pos.sell_volume;
      double pnl_pct     = (pos.net_floating_pnl / safe_equity) * 100.0;
      double ml_norm     = (margin_level > 0.0) ? (margin_level / 1000.0) : 0.0;

      out_features[24] = (float)ClampFeature(has_pos);
      out_features[25] = (float)ClampFeature(net_dir);
      out_features[26] = (float)ClampFeature(total_lots);
      out_features[27] = (float)ClampFeature((double)basket.grid_levels / 5.0);
      out_features[28] = (float)ClampFeature(basket.hedge_active ? 1.0 : 0.0);
      out_features[29] = (float)ClampFeature(pnl_pct);
      out_features[30] = (float)ClampFeature(basket.basket_dd_pct / 10.0);
      out_features[31] = (float)ClampFeature(ml_norm);

      for(int i = 0; i < OB_AI_RECOVERY_FEATURE_COUNT; i++)
      {
         if(!MathIsValidNumber(out_features[i]))
         {
            m_last_error = StringFormat("Recovery feature[%d] is NaN/Inf", i);
            return false;
         }
      }

      m_last_error = "";
      return true;
   }
};
//=== END BUNDLED: Include/AI/Features.mqh ===

//=== BEGIN BUNDLED: Include/AI/Direction.mqh ===
//+------------------------------------------------------------------+
//|                                                    Direction.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|              AI Direction Adapter (BUY / SELL / HOLD)            |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Direction Inference Adapter (New-Bar / Event Cadence Only)       |
//+------------------------------------------------------------------+
class CAIDirectionAdapter
{
private:
   CONNXModelRunner m_runner;
   datetime         m_last_bar_time;
   double           m_prob_buy;
   double           m_prob_sell;
   double           m_prob_hold;
   double           m_prob_margin;
   double           m_temperature;
   string           m_direction_label;
   string           m_last_error;

   void             ClearResult()
   {
      m_last_bar_time   = 0;
      m_prob_buy        = 0.0;
      m_prob_sell       = 0.0;
      m_prob_hold       = 0.0;
      m_prob_margin     = 0.0;
      m_direction_label = "HOLD";
      m_last_error      = "";
   }

   // Temperature (power) calibration: T>1 softens, T<1 sharpens the probabilities
   void             Calibrate(double &p_buy, double &p_sell, double &p_hold) const
   {
      if(m_temperature == 1.0)
         return; // Raw probabilities (identical to v1.4.0 behaviour)

      const double inv_t = 1.0 / m_temperature;
      const double e_buy  = MathPow(MathMax(p_buy, 1e-12), inv_t);
      const double e_sell = MathPow(MathMax(p_sell, 1e-12), inv_t);
      const double e_hold = MathPow(MathMax(p_hold, 1e-12), inv_t);
      const double e_sum  = e_buy + e_sell + e_hold;

      p_buy  = e_buy / e_sum;
      p_sell = e_sell / e_sum;
      p_hold = e_hold / e_sum;
   }

   // Gap between the top-1 and the top-2 probability (0..1)
   void             UpdateMargin()
   {
      const double hi  = MathMax(m_prob_buy, MathMax(m_prob_sell, m_prob_hold));
      const double lo  = MathMin(m_prob_buy, MathMin(m_prob_sell, m_prob_hold));
      const double mid = m_prob_buy + m_prob_sell + m_prob_hold - hi - lo;
      m_prob_margin = MathMax(0.0, hi - mid);
   }

   bool             ValidateAndNormalizeProbs(const float &raw[], double &p_buy, double &p_sell, double &p_hold)
   {
      if(ArraySize(raw) != 3)
      {
         m_last_error = "Direction output size != 3";
         return false;
      }

      for(int i = 0; i < 3; i++)
      {
         if(!MathIsValidNumber(raw[i]) || raw[i] < 0.0f)
         {
            m_last_error = "Direction output contains NaN/Inf/negative probability";
            return false;
         }
      }

      double sum = (double)raw[0] + (double)raw[1] + (double)raw[2];
      if(!MathIsValidNumber(sum) || sum <= 1e-9)
      {
         m_last_error = "Direction probabilities sum to zero or invalid";
         return false;
      }

      p_buy  = (double)raw[0] / sum;
      p_sell = (double)raw[1] / sum;
      p_hold = (double)raw[2] / sum;
      return true;
   }

public:
                    CAIDirectionAdapter()
   {
      ClearResult();
      m_temperature = 1.0;
   }

                   ~CAIDirectionAdapter()
   {
      Deinit();
   }

   bool             Init(const string model_path = "Models/ob_maat_direction_v2.obm",
                         const string expected_sha256 = "",
                         const string model_version = "2.0.0",
                         const bool required = true,
                         const double temperature = 1.0)
   {
      ONNXModelSpec spec;
      spec.Reset();
      spec.model_key       = "direction";
      spec.file_path       = model_path;
      spec.version         = model_version;
      spec.expected_sha256 = expected_sha256;
      spec.input_name      = "features";
      spec.output_name     = "probabilities";
      spec.input_dim       = 24;
      spec.output_dim      = 3;
      spec.required        = required;

      ClearResult();
      m_temperature = 1.0;
      if(temperature > 0.0)
         m_temperature = MathMax(OB_AI_CALIBRATION_MIN_T, MathMin(OB_AI_CALIBRATION_MAX_T, temperature));

      bool ok = m_runner.Init(spec);
      m_last_error = m_runner.GetLastErrorText();
      return ok;
   }

   void             Deinit()
   {
      m_runner.Release();
   }

   // Runs ONLY on new bar or explicit event trigger; never every tick
   bool             Evaluate(const datetime bar_time, const float &features[], const bool force_event = false)
   {
      if(!m_runner.IsActive())
      {
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      if(!force_event && bar_time > 0 && bar_time == m_last_bar_time)
         return true; // Return cached result on intra-bar ticks

      float raw_out[];
      if(!m_runner.Run(features, raw_out))
      {
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      double pb = 0.0, ps = 0.0, ph = 0.0;
      if(!ValidateAndNormalizeProbs(raw_out, pb, ps, ph))
         return false;

      Calibrate(pb, ps, ph);

      m_prob_buy  = pb;
      m_prob_sell = ps;
      m_prob_hold = ph;
      UpdateMargin();

      if(m_prob_buy > m_prob_sell && m_prob_buy > m_prob_hold)
         m_direction_label = "BUY";
      else if(m_prob_sell > m_prob_buy && m_prob_sell > m_prob_hold)
         m_direction_label = "SELL";
      else
         m_direction_label = "HOLD";

      if(bar_time > 0)
         m_last_bar_time = bar_time;
      m_last_error = "";
      return true;
   }

   ENUM_SYSTEM_STATUS GetStatus() const          { return m_runner.GetStatus(); }
   string             GetModelVersion() const    { return m_runner.GetModelVersion(); }
   string             GetDirectionLabel() const  { return m_direction_label; }
   double             GetProbBuy() const         { return m_prob_buy; }
   double             GetProbSell() const        { return m_prob_sell; }
   double             GetProbHold() const        { return m_prob_hold; }
   double             GetEdgeMargin() const      { return m_prob_margin; }
   double             GetTemperature() const     { return m_temperature; }
   double             GetLastInferenceMs() const { return m_runner.GetLastInferenceMs(); }
   datetime           GetLastInferenceAt() const { return m_runner.GetLastInferenceAt(); }
   string             GetLastErrorText() const   { return (StringLen(m_last_error) > 0) ? m_last_error : m_runner.GetLastErrorText(); }
};
//=== END BUNDLED: Include/AI/Direction.mqh ===

//=== BEGIN BUNDLED: Include/AI/Regime.mqh ===
//+------------------------------------------------------------------+
//|                                                       Regime.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|                AI Regime Adapter (5-Class Regime)                |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Regime Inference Adapter (New-Bar / Event Cadence Only)          |
//+------------------------------------------------------------------+
class CAIRegimeAdapter
{
private:
   CONNXModelRunner m_runner;
   datetime         m_last_bar_time;
   ENUM_REGIME_TYPE m_regime;
   double           m_probs[5];
   string           m_last_error;

   ENUM_REGIME_TYPE IndexToRegime(const int idx) const
   {
      switch(idx)
      {
         case 0: return REGIME_SIDEWAY;
         case 1: return REGIME_BULL_TREND;
         case 2: return REGIME_BEAR_TREND;
         case 3: return REGIME_HIGH_VOLATILITY;
         case 4: return REGIME_ABNORMAL;
         default: return REGIME_UNKNOWN;
      }
   }

public:
                    CAIRegimeAdapter()
   {
      m_last_bar_time = 0;
      m_regime        = REGIME_UNKNOWN;
      ArrayInitialize(m_probs, 0.0);
      m_last_error    = "";
   }

                   ~CAIRegimeAdapter()
   {
      Deinit();
   }

   bool             Init(const string model_path = "Models/ob_maat_regime_v2.obm",
                         const string expected_sha256 = "",
                         const string model_version = "2.0.0",
                         const bool required = false)
   {
      ONNXModelSpec spec;
      spec.Reset();
      spec.model_key       = "regime";
      spec.file_path       = model_path;
      spec.version         = model_version;
      spec.expected_sha256 = expected_sha256;
      spec.input_name      = "features";
      spec.output_name     = "regime_probs";
      spec.input_dim       = 24;
      spec.output_dim      = 5;
      spec.required        = required;

      m_last_bar_time = 0;
      m_regime        = REGIME_UNKNOWN;
      ArrayInitialize(m_probs, 0.0);

      bool ok = m_runner.Init(spec);
      m_last_error = m_runner.GetLastErrorText();
      return ok;
   }

   void             Deinit()
   {
      m_runner.Release();
   }

   // Runs ONLY on new bar or explicit event trigger; never every tick
   bool             Evaluate(const datetime bar_time, const float &features[], const bool force_event = false)
   {
      if(!m_runner.IsActive())
      {
         m_regime     = REGIME_UNKNOWN;
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      if(!force_event && bar_time > 0 && bar_time == m_last_bar_time)
         return true;

      float raw_out[];
      if(!m_runner.Run(features, raw_out))
      {
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      if(ArraySize(raw_out) != 5)
      {
         m_last_error = "Regime output size != 5";
         return false;
      }

      double sum = 0.0;
      for(int i = 0; i < 5; i++)
      {
         if(!MathIsValidNumber(raw_out[i]) || raw_out[i] < 0.0f)
         {
            m_last_error = "Regime output contains NaN/Inf/negative";
            return false;
         }
         sum += (double)raw_out[i];
      }

      if(!MathIsValidNumber(sum) || sum <= 1e-9)
      {
         m_last_error = "Regime probabilities sum invalid";
         return false;
      }

      int best_idx = 0;
      double best_p = -1.0;
      for(int i = 0; i < 5; i++)
      {
         m_probs[i] = (double)raw_out[i] / sum;
         if(m_probs[i] > best_p)
         {
            best_p   = m_probs[i];
            best_idx = i;
         }
      }

      m_regime = IndexToRegime(best_idx);
      if(bar_time > 0)
         m_last_bar_time = bar_time;
      m_last_error = "";
      return true;
   }

   ENUM_SYSTEM_STATUS GetStatus() const          { return m_runner.GetStatus(); }
   ENUM_REGIME_TYPE   GetRegime() const          { return m_regime; }
   double             GetLastInferenceMs() const { return m_runner.GetLastInferenceMs(); }
   string             GetLastErrorText() const   { return (StringLen(m_last_error) > 0) ? m_last_error : m_runner.GetLastErrorText(); }
};
//=== END BUNDLED: Include/AI/Regime.mqh ===

//=== BEGIN BUNDLED: Include/AI/Recovery.mqh ===
//+------------------------------------------------------------------+
//|                                                     Recovery.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         AI Recovery Adapter & Unified AI Coordinator             |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Recovery Inference Adapter (HOLD/REDUCE/GRID/HEDGE/EXIT)         |
//+------------------------------------------------------------------+
class CAIRecoveryAdapter
{
private:
   CONNXModelRunner        m_runner;
   datetime                m_last_bar_time;
   int                     m_last_pos_count;
   int                     m_last_grid_levels;
   bool                    m_last_hedge_active;
   ENUM_AI_RECOVERY_ACTION m_action;
   double                  m_probs[5];
   string                  m_last_error;

   ENUM_AI_RECOVERY_ACTION IndexToAction(const int idx) const
   {
      switch(idx)
      {
         case 0: return AI_REC_HOLD;
         case 1: return AI_REC_REDUCE;
         case 2: return AI_REC_GRID;
         case 3: return AI_REC_HEDGE;
         case 4: return AI_REC_EXIT;
         default: return AI_REC_HOLD;
      }
   }

public:
                           CAIRecoveryAdapter()
   {
      m_last_bar_time     = 0;
      m_last_pos_count    = -1;
      m_last_grid_levels  = -1;
      m_last_hedge_active = false;
      m_action            = AI_REC_HOLD;
      ArrayInitialize(m_probs, 0.0);
      m_last_error        = "";
   }

                          ~CAIRecoveryAdapter()
   {
      Deinit();
   }

   bool                    Init(const string model_path = "Models/ob_maat_recovery_v2.obm",
                                const string expected_sha256 = "",
                                const string model_version = "2.0.0",
                                const bool required = false)
   {
      ONNXModelSpec spec;
      spec.Reset();
      spec.model_key       = "recovery";
      spec.file_path       = model_path;
      spec.version         = model_version;
      spec.expected_sha256 = expected_sha256;
      spec.input_name      = "features";
      spec.output_name     = "recovery_probs";
      spec.input_dim       = 32;
      spec.output_dim      = 5;
      spec.required        = required;

      m_last_bar_time     = 0;
      m_last_pos_count    = -1;
      m_last_grid_levels  = -1;
      m_last_hedge_active = false;
      m_action            = AI_REC_HOLD;
      ArrayInitialize(m_probs, 0.0);

      bool ok = m_runner.Init(spec);
      m_last_error = m_runner.GetLastErrorText();
      return ok;
   }

   void                    Deinit()
   {
      m_runner.Release();
   }

   // Runs ONLY on new bar or position/basket state change event
   bool                    Evaluate(const datetime bar_time,
                                    const PositionSummary &pos,
                                    const BasketSummary &basket,
                                    const float &recovery_features[],
                                    const bool force_event = false)
   {
      if(!m_runner.IsActive())
      {
         m_action     = AI_REC_HOLD;
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      bool state_changed = (pos.total_count != m_last_pos_count ||
                            basket.grid_levels != m_last_grid_levels ||
                            basket.hedge_active != m_last_hedge_active);

      if(!force_event && !state_changed && bar_time > 0 && bar_time == m_last_bar_time)
         return true;

      float raw_out[];
      if(!m_runner.Run(recovery_features, raw_out))
      {
         m_last_error = m_runner.GetLastErrorText();
         return false;
      }

      if(ArraySize(raw_out) != 5)
      {
         m_last_error = "Recovery output size != 5";
         return false;
      }

      double sum = 0.0;
      for(int i = 0; i < 5; i++)
      {
         if(!MathIsValidNumber(raw_out[i]) || raw_out[i] < 0.0f)
         {
            m_last_error = "Recovery output contains NaN/Inf/negative";
            return false;
         }
         sum += (double)raw_out[i];
      }

      if(!MathIsValidNumber(sum) || sum <= 1e-9)
      {
         m_last_error = "Recovery probabilities sum invalid";
         return false;
      }

      int best_idx = 0;
      double best_p = -1.0;
      for(int i = 0; i < 5; i++)
      {
         m_probs[i] = (double)raw_out[i] / sum;
         if(m_probs[i] > best_p)
         {
            best_p   = m_probs[i];
            best_idx = i;
         }
      }

      m_action            = IndexToAction(best_idx);
      m_last_pos_count    = pos.total_count;
      m_last_grid_levels  = basket.grid_levels;
      m_last_hedge_active = basket.hedge_active;
      if(bar_time > 0)
         m_last_bar_time = bar_time;
      m_last_error = "";
      return true;
   }

   ENUM_SYSTEM_STATUS      GetStatus() const          { return m_runner.GetStatus(); }
   ENUM_AI_RECOVERY_ACTION GetAction() const          { return m_action; }
   double                  GetLastInferenceMs() const { return m_runner.GetLastInferenceMs(); }
   string                  GetLastErrorText() const   { return (StringLen(m_last_error) > 0) ? m_last_error : m_runner.GetLastErrorText(); }
};

//+------------------------------------------------------------------+
//| Unified AI Manager Facade (Advisory Only, Local ONNX Only)       |
//+------------------------------------------------------------------+
class CAIManager
{
private:
   CAIFeatureExtractor m_features;
   CAIDirectionAdapter m_direction;
   CAIRegimeAdapter    m_regime;
   CAIRecoveryAdapter  m_recovery;
   AIStatusInfo        m_status_info;
   bool                m_onnx_required;
   datetime            m_last_bar_time;
   double              m_feature_drift_ema;
   double              m_confidence_ema;
   int                 m_eval_count;

   void                ResolveSpecForKey(const string model_key,
                                         const string fallback_prefix,
                                         const string explicit_sha,
                                         string &out_path,
                                         string &out_version,
                                         string &out_sha) const
   {
      out_path    = CONNXModelRunner::ResolveSymbolModelPath(fallback_prefix, _Symbol);
      out_version = "2.0.0";
      out_sha     = explicit_sha;

      string mf_file = "", mf_ver = "1.0.0", mf_sha = "";
      if(CONNXModelRunner::ResolveManifestModelSpec(model_key, _Symbol, mf_file, mf_ver, mf_sha))
      {
         if(CONNXModelRunner::ModelFileExists(mf_file))
            out_path = mf_file;
         out_version = mf_ver;
         if(StringLen(out_sha) == 0 && StringLen(mf_sha) > 0 && out_path == mf_file)
            out_sha = mf_sha;
      }
   }

public:
                       CAIManager()
   {
      m_onnx_required     = true;
      m_last_bar_time     = 0;
      m_feature_drift_ema = 0.0;
      m_confidence_ema    = 0.0;
      m_eval_count        = 0;
      m_status_info.Reset();
   }

                      ~CAIManager()
   {
      Deinit();
   }

   bool                Init(const ENUM_TIMEFRAMES tf, const bool onnx_required)
   {
      Deinit();
      m_onnx_required = onnx_required;
      m_status_info.Reset();

      bool feat_ok = m_features.Init(tf);
      string dir_path = "", dir_ver = "1.0.0", dir_sha = "";
      string reg_path = "", reg_ver = "1.0.0", reg_sha = "";
      string rec_path = "", rec_ver = "1.0.0", rec_sha = "";
      ResolveSpecForKey("direction", "Models/ob_maat_direction", "", dir_path, dir_ver, dir_sha);
      ResolveSpecForKey("regime",    "Models/ob_maat_regime",    "", reg_path, reg_ver, reg_sha);
      ResolveSpecForKey("recovery",  "Models/ob_maat_recovery",  "", rec_path, rec_ver, rec_sha);

      bool dir_ok  = m_direction.Init(dir_path, dir_sha, dir_ver, onnx_required,
                                      CONNXModelRunner::ResolveCalibrationTemperature("direction_temperature", _Symbol));
      bool reg_ok  = m_regime.Init(reg_path, reg_sha, reg_ver, false);
      bool rec_ok  = m_recovery.Init(rec_path, rec_sha, rec_ver, false);

      RefreshStatus();
      if(!feat_ok)
      {
         m_status_info.status     = STATUS_ERROR;
         m_status_info.last_error = m_features.GetLastErrorText();
         return false;
      }

      if(m_onnx_required && !dir_ok)
         return false;

      return (dir_ok || reg_ok || rec_ok || !m_onnx_required);
   }

   void                Deinit()
   {
      m_direction.Deinit();
      m_regime.Deinit();
      m_recovery.Deinit();
      m_features.Deinit();
   }

   //--- Hot-reload ONNX models (e.g., after local retraining) without dropping feature handles
   bool                ReloadModels(const string dir_sha256 = "", const string reg_sha256 = "")
   {
      m_last_bar_time = 0;
      string dir_path = "", dir_ver = "1.0.0", dir_sha = "";
      string reg_path = "", reg_ver = "1.0.0", reg_sha = "";
      string rec_path = "", rec_ver = "1.0.0", rec_sha = "";
      ResolveSpecForKey("direction", "Models/ob_maat_direction", dir_sha256, dir_path, dir_ver, dir_sha);
      ResolveSpecForKey("regime",    "Models/ob_maat_regime",    reg_sha256, reg_path, reg_ver, reg_sha);
      ResolveSpecForKey("recovery",  "Models/ob_maat_recovery",  "",         rec_path, rec_ver, rec_sha);

      bool dir_ok = m_direction.Init(dir_path, dir_sha, dir_ver, m_onnx_required,
                                     CONNXModelRunner::ResolveCalibrationTemperature("direction_temperature", _Symbol));
      bool reg_ok = m_regime.Init(reg_path, reg_sha, reg_ver, false);
      bool rec_ok = m_recovery.Init(rec_path, rec_sha, rec_ver, false);

      RefreshStatus();
      if(m_onnx_required && !dir_ok)
         return false;

      return (dir_ok || reg_ok || rec_ok || !m_onnx_required);
   }

   // Evaluate on new bar or explicit event; never runs inference every tick
   void                Update(const datetime bar_time,
                              const PositionSummary &pos,
                              const BasketSummary &basket,
                              const double equity,
                              const double margin_level,
                              const bool force_event = false)
   {
      if(!force_event && bar_time > 0 && bar_time == m_last_bar_time)
         return;

      if(!m_features.IsInitialized())
      {
         m_status_info.status     = STATUS_ERROR;
         m_status_info.last_error = m_features.GetLastErrorText();
         return;
      }

      // Only extract features if at least one ONNX model is active
      if(m_direction.GetStatus() == STATUS_ACTIVE ||
         m_regime.GetStatus() == STATUS_ACTIVE ||
         m_recovery.GetStatus() == STATUS_ACTIVE)
      {
         float mkt_feat[];
         if(m_features.ExtractMarketFeatures(mkt_feat))
         {
            const double cur_drift = m_features.GetLastDriftRatio();
            m_feature_drift_ema = (m_eval_count == 0) ? cur_drift : (0.95 * m_feature_drift_ema + 0.05 * cur_drift);
            if(m_direction.GetStatus() == STATUS_ACTIVE)
            {
               if(m_direction.Evaluate(bar_time, mkt_feat, force_event))
               {
                  const double cur_margin = m_direction.GetEdgeMargin();
                  m_confidence_ema = (m_eval_count == 0) ? cur_margin : (0.95 * m_confidence_ema + 0.05 * cur_margin);
               }
            }
            if(m_regime.GetStatus() == STATUS_ACTIVE)
               m_regime.Evaluate(bar_time, mkt_feat, force_event);
            m_eval_count++;
         }

         if(m_recovery.GetStatus() == STATUS_ACTIVE)
         {
            float rec_feat[];
            if(m_features.ExtractRecoveryFeatures(pos, basket, equity, margin_level, rec_feat))
               m_recovery.Evaluate(bar_time, pos, basket, rec_feat, force_event);
         }
      }

      if(bar_time > 0)
         m_last_bar_time = bar_time;

      RefreshStatus();
   }

   void                RefreshStatus()
   {
      ENUM_SYSTEM_STATUS dir_st = m_direction.GetStatus();
      m_status_info.status            = dir_st;
      m_status_info.model_version     = (dir_st == STATUS_ACTIVE) ? m_direction.GetModelVersion() : "N/A";
      m_status_info.direction_label   = m_direction.GetDirectionLabel();
      m_status_info.prob_buy          = m_direction.GetProbBuy();
      m_status_info.prob_sell         = m_direction.GetProbSell();
      m_status_info.prob_hold         = m_direction.GetProbHold();
      m_status_info.prob_margin       = m_direction.GetEdgeMargin();
      m_status_info.calibration_temp  = m_direction.GetTemperature();
      m_status_info.ai_regime         = m_regime.GetRegime();
      m_status_info.ai_recovery       = m_recovery.GetAction();
      m_status_info.inference_ms      = m_direction.GetLastInferenceMs() + m_regime.GetLastInferenceMs() + m_recovery.GetLastInferenceMs();
      m_status_info.last_inference_at = m_direction.GetLastInferenceAt();
      m_status_info.last_error        = m_direction.GetLastErrorText();
   }

   AIStatusInfo        GetStatusInfo() const { return m_status_info; }
   double              GetFeatureDriftEMA() const { return m_feature_drift_ema; }
   double              GetConfidenceEMA() const   { return m_confidence_ema; }
   bool                IsDriftWarning() const     { return (m_eval_count >= 20 && (m_feature_drift_ema > 0.15 || m_confidence_ema < 0.04)); }
   bool                IsMandatoryMissingOrError() const
   {
      return (m_onnx_required && m_status_info.status != STATUS_ACTIVE);
   }
};
//=== END BUNDLED: Include/AI/Recovery.mqh ===

//=== BEGIN BUNDLED: Include/AI/ModelTrainer.mqh ===
//+------------------------------------------------------------------+
//|                                                 ModelTrainer.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      MT5 Bar Export, Async Python Training Bridge & Status Poll  |
//+------------------------------------------------------------------+


#define OB_TRAIN_DIR          "OB_MAAT"
#define OB_TRAIN_M5_CSV       "OB_MAAT\\train_m5.csv"
#define OB_TRAIN_H1_CSV       "OB_MAAT\\train_h1.csv"
#define OB_TRAIN_REQ_JSON     "OB_MAAT\\train_request.json"
#define OB_TRAIN_STATUS_JSON  "OB_MAAT\\train_status.json"

#import "shell32.dll"
   long ShellExecuteW(long hwnd, string lpOperation, string lpFile, string lpParameters, string lpDirectory, int nShowCmd);
#import

//+------------------------------------------------------------------+
//| CModelTrainer: Exports OHLCV CSVs & tracks async Python training |
//+------------------------------------------------------------------+
class CModelTrainer
{
private:
   ENUM_TRAIN_STATUS m_status;
   string            m_status_text;
   string            m_last_error;
   long              m_active_request_id;
   datetime          m_started_at;
   int               m_timeout_sec;
   int               m_bars_m5;
   int               m_bars_h1;
   int               m_horizon;
   ENUM_TIMEFRAMES   m_entry_tf;
   string            m_python_path;
   string            m_train_script;
   string            m_dir_file;
   string            m_reg_file;
   string            m_dir_sha256;
   string            m_reg_sha256;
   double            m_dir_acc;
   double            m_reg_acc;

   //--- Sanitize symbol name into a safe filename token
   string            SanitizeSymbolToken(const string symbol) const
   {
      int len = StringLen(symbol);
      if(len <= 0)
         return "UNKNOWN";
      string out = "";
      for(int i = 0; i < len; i++)
      {
         ushort ch = StringGetCharacter(symbol, i);
         if(ch < 32 || ch == '/' || ch == '\\' || ch == ':' || ch == '*' ||
            ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|' || ch == ' ')
            out += "_";
         else
            out += ShortToString(ch);
      }
      return (StringLen(out) > 0) ? out : "UNKNOWN";
   }

   //--- Escape backslashes and quotes for JSON string literals
   string            EscapeJsonString(const string s) const
   {
      int len = StringLen(s);
      string out = "";
      for(int i = 0; i < len; i++)
      {
         ushort ch = StringGetCharacter(s, i);
         if(ch == '\\')
            out += "\\\\";
         else if(ch == '"')
            out += "\\\"";
         else
            out += ShortToString(ch);
      }
      return out;
   }

   //--- Minimal JSON string value extractor (flat key-value JSON)
   string            ExtractJsonString(const string json, const string key) const
   {
      string pattern = "\"" + key + "\"";
      int pos = StringFind(json, pattern);
      if(pos < 0)
         return "";
      int colon = StringFind(json, ":", pos + StringLen(pattern));
      if(colon < 0)
         return "";
      int q1 = StringFind(json, "\"", colon + 1);
      if(q1 < 0)
         return "";
      int q2 = StringFind(json, "\"", q1 + 1);
      if(q2 < 0)
         return "";
      return StringSubstr(json, q1 + 1, q2 - q1 - 1);
   }

   //--- Minimal JSON numeric value extractor (flat key-value JSON)
   string            ExtractJsonToken(const string json, const string key) const
   {
      string pattern = "\"" + key + "\"";
      int pos = StringFind(json, pattern);
      if(pos < 0)
         return "";
      int colon = StringFind(json, ":", pos + StringLen(pattern));
      if(colon < 0)
         return "";
      int start = colon + 1;
      int len = StringLen(json);
      while(start < len)
      {
         ushort ch = StringGetCharacter(json, start);
         if(ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n')
            break;
         start++;
      }
      int end = start;
      while(end < len)
      {
         ushort ch = StringGetCharacter(json, end);
         if(ch == ',' || ch == '}' || ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n')
            break;
         end++;
      }
      return StringSubstr(json, start, end - start);
   }

   bool              ExportRatesCSV(const string rel_path, const ENUM_TIMEFRAMES tf, const int max_bars, int &exported_count)
   {
      exported_count = 0;
      MqlRates rates[];
      ArraySetAsSeries(rates, false); // Chronological oldest -> newest

      int avail = Bars(_Symbol, tf);
      int req_bars = (avail > 1) ? MathMin(max_bars, avail - 1) : max_bars;
      if(req_bars <= 0)
         req_bars = max_bars;

      int copied = CopyRates(_Symbol, tf, 1, req_bars, rates);
      if(copied <= 0 && avail > 1)
         copied = CopyRates(_Symbol, tf, 1, avail - 1, rates);

      int min_required = (tf == PERIOD_H1) ? 100 : 500;
      if(copied < min_required)
      {
         m_last_error = StringFormat("Insufficient %s history for %s (%d bars, need %d)",
                                     EnumToString(tf), _Symbol, copied, min_required);
         return false;
      }

      int fh = FileOpen(rel_path, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Cannot write %s (err=%d)", rel_path, GetLastError());
         return false;
      }

      FileWriteString(fh, "time,open,high,low,close,tick_volume,spread\n");
      int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      if(digits < 0 || digits > 8)
         digits = 5;

      for(int i = 0; i < copied; i++)
      {
         string line = StringFormat("%I64d,%s,%s,%s,%s,%I64d,%d\n",
                                    (long)rates[i].time,
                                    DoubleToString(rates[i].open, digits),
                                    DoubleToString(rates[i].high, digits),
                                    DoubleToString(rates[i].low, digits),
                                    DoubleToString(rates[i].close, digits),
                                    rates[i].tick_volume,
                                    rates[i].spread);
         FileWriteString(fh, line);
      }

      FileClose(fh);
      exported_count = copied;
      return true;
   }

   bool              WriteRequestJson(const long req_id, const int m5_count, const int h1_count)
   {
      if(FileIsExist(OB_TRAIN_STATUS_JSON, FILE_COMMON))
         FileDelete(OB_TRAIN_STATUS_JSON, FILE_COMMON);

      int fh = FileOpen(OB_TRAIN_REQ_JSON, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Cannot write %s (err=%d)", OB_TRAIN_REQ_JSON, GetLastError());
         return false;
      }

      double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      if(point <= 0.0)
         point = 0.00001;

      string sym_token = SanitizeSymbolToken(_Symbol);
      string term_data_path = TerminalInfoString(TERMINAL_DATA_PATH);
      string json = StringFormat(
         "{\n"
         "  \"request_id\": %I64d,\n"
         "  \"symbol\": \"%s\",\n"
         "  \"symbol_token\": \"%s\",\n"
         "  \"point\": %.10g,\n"
         "  \"bars_m5\": %d,\n"
         "  \"bars_h1\": %d,\n"
         "  \"horizon\": %d,\n"
         "  \"m5_csv\": \"%s\",\n"
         "  \"h1_csv\": \"%s\",\n"
         "  \"terminal_data_path\": \"%s\",\n"
         "  \"status\": \"PENDING\"\n"
         "}\n",
         req_id,
         EscapeJsonString(_Symbol),
         EscapeJsonString(sym_token),
         point,
         m5_count,
         h1_count,
         m_horizon,
         "train_m5.csv",
         "train_h1.csv",
         EscapeJsonString(term_data_path));

      FileWriteString(fh, json);
      FileClose(fh);
      return true;
   }

public:
                     CModelTrainer()
   {
      m_status            = TRAIN_IDLE;
      m_status_text       = "Idle";
      m_last_error        = "";
      m_active_request_id = 0;
      m_started_at        = 0;
      m_timeout_sec       = 120;
      m_bars_m5           = 20000;
      m_bars_h1           = 2500;
      m_horizon           = 6;
      m_entry_tf          = PERIOD_M5;
      m_python_path       = "python";
      m_train_script      = "Training\\train_watcher.py";
      m_dir_file          = "";
      m_reg_file          = "";
      m_dir_sha256        = "";
      m_reg_sha256        = "";
      m_dir_acc           = 0.0;
      m_reg_acc           = 0.0;
   }

   void              Configure(const int m5_bars = 20000, const int h1_bars = 2500,
                               const int horizon = 6, const int timeout_sec = 120,
                               const string python_path = "", const string script_path = "",
                               const ENUM_TIMEFRAMES entry_tf = PERIOD_M5)
   {
      m_bars_m5     = MathMax(500, m5_bars);
      m_bars_h1     = MathMax(100, h1_bars);
      m_horizon     = MathMax(1, horizon);
      m_timeout_sec = MathMax(15, timeout_sec);
      m_entry_tf    = (entry_tf == PERIOD_CURRENT) ? Period() : entry_tf;
      if(StringLen(python_path) > 0)
         m_python_path = python_path;
      if(StringLen(script_path) > 0)
         m_train_script = script_path;
   }

   bool              IsBusy() const
   {
      return (m_status == TRAIN_EXPORTING ||
              m_status == TRAIN_WAITING_PYTHON ||
              m_status == TRAIN_TRAINING);
   }

   //--- Trigger data export + async training request
   bool              StartTraining()
   {
      if(MQLInfoInteger(MQL_TESTER))
      {
         m_status      = TRAIN_BLOCKED_TESTER;
         m_status_text = "Blocked in Strategy Tester";
         m_last_error  = "Model training is disabled in Strategy Tester";
         return false;
      }

      if(IsBusy())
      {
         m_last_error = "Training already in progress";
         return false;
      }

      FolderCreate(OB_TRAIN_DIR, FILE_COMMON);

      m_status      = TRAIN_EXPORTING;
      m_status_text = "Exporting bars...";
      m_last_error  = "";

      int m5_count = 0, h1_count = 0;
      if(!ExportRatesCSV(OB_TRAIN_M5_CSV, m_entry_tf, m_bars_m5, m5_count))
      {
         m_status      = TRAIN_ERROR;
         m_status_text = "Export M5 failed";
         return false;
      }
      if(!ExportRatesCSV(OB_TRAIN_H1_CSV, PERIOD_H1, m_bars_h1, h1_count))
      {
         m_status      = TRAIN_ERROR;
         m_status_text = "Export H1 failed";
         return false;
      }

      long req_id = (long)TimeCurrent() * 1000L + (long)(GetTickCount64() % 1000ULL);
      if(!WriteRequestJson(req_id, m5_count, h1_count))
      {
         m_status      = TRAIN_ERROR;
         m_status_text = "Request write failed";
         return false;
      }

      m_active_request_id = req_id;
      m_started_at        = TimeCurrent();
      m_status            = TRAIN_WAITING_PYTHON;

      bool dlls_allowed = (MQLInfoInteger(MQL_DLLS_ALLOWED) != 0) &&
                          (TerminalInfoInteger(TERMINAL_DLLS_ALLOWED) != 0) &&
                          (MQLInfoInteger(MQL_TESTER) == 0);
      if(dlls_allowed)
      {
         string common_files = TerminalInfoString(TERMINAL_COMMONDATA_PATH) + "\\Files";
         string term_data    = TerminalInfoString(TERMINAL_DATA_PATH);
         string params       = "";

         if(StringFind(m_train_script, "train_onnx.py") >= 0)
         {
            double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
            if(point <= 0.0)
               point = 0.00001;
            params = StringFormat(
               "\"%s\" --from-csv --symbol \"%s\" --point %.10g --horizon %d --m5-csv \"%s\\%s\" --h1-csv \"%s\\%s\" --common-files \"%s\" --terminal-data-path \"%s\"",
               m_train_script, _Symbol, point, m_horizon,
               common_files, OB_TRAIN_M5_CSV,
               common_files, OB_TRAIN_H1_CSV,
               common_files, term_data);
         }
         else
         {
            params = StringFormat(
               "\"%s\" --once --common-files \"%s\" --terminal-data-path \"%s\"",
               m_train_script, common_files, term_data);
         }

         long rc = ShellExecuteW(0, "open", m_python_path, params, "", 0);
         if(rc > 32)
         {
            m_status_text = "Launched Python trainer...";
            PrintFormat("[ModelTrainer] Launched Python trainer: %s %s", m_python_path, params);
         }
         else
         {
            m_status_text = StringFormat("Auto-launch failed (rc=%I64d); waiting for watcher", rc);
            PrintFormat("[ModelTrainer] ShellExecuteW failed (rc=%I64d). Waiting for external train_watcher.py.", rc);
         }
      }
      else
      {
         m_status_text = "Waiting for train_watcher.py (DLLs disabled)";
         Print("[ModelTrainer] DLLs disabled; wrote train_request.json. Run Training/train_watcher.py to train.");
      }

      return true;
   }

   //--- Poll train_status.json (call at 1 Hz from OnTimer). Returns true once when DONE.
   bool              Poll(bool &out_just_finished, bool &out_just_failed)
   {
      out_just_finished = false;
      out_just_failed   = false;

      if(MQLInfoInteger(MQL_TESTER) || !IsBusy())
         return false;

      if(m_started_at > 0 && (TimeCurrent() - m_started_at) > m_timeout_sec)
      {
         m_status      = TRAIN_ERROR;
         m_status_text = "Training timeout";
         m_last_error  = "Python trainer timeout (start Training/train_watcher.py)";
         out_just_failed = true;
         return false;
      }

      if(!FileIsExist(OB_TRAIN_STATUS_JSON, FILE_COMMON))
         return false;

      int fh = FileOpen(OB_TRAIN_STATUS_JSON, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE)
         return false;

      string json = "";
      while(!FileIsEnding(fh))
         json += FileReadString(fh) + "\n";
      FileClose(fh);

      string req_tok = ExtractJsonToken(json, "request_id");
      if(StringLen(req_tok) == 0 || StringToInteger(req_tok) != m_active_request_id)
         return false;

      string st = ExtractJsonString(json, "status");
      if(st == "TRAINING")
      {
         m_status      = TRAIN_TRAINING;
         m_status_text = "Training ONNX...";
         return false;
      }
      if(st == "DONE")
      {
         m_dir_file    = ExtractJsonString(json, "dir_file");
         m_reg_file    = ExtractJsonString(json, "reg_file");
         m_dir_sha256  = ExtractJsonString(json, "dir_sha256");
         m_reg_sha256  = ExtractJsonString(json, "reg_sha256");
         string d_acc  = ExtractJsonToken(json, "dir_acc");
         string r_acc  = ExtractJsonToken(json, "reg_acc");
         m_dir_acc     = (StringLen(d_acc) > 0) ? StringToDouble(d_acc) : 0.0;
         m_reg_acc     = (StringLen(r_acc) > 0) ? StringToDouble(r_acc) : 0.0;
         m_status      = TRAIN_READY;
         m_status_text = StringFormat("Done: DirAcc %.1f%% | RegAcc %.1f%%", m_dir_acc * 100.0, m_reg_acc * 100.0);
         m_last_error  = "";
         out_just_finished = true;
         return true;
      }
      if(st == "ERROR")
      {
         string err = ExtractJsonString(json, "error");
         m_status      = TRAIN_ERROR;
         m_status_text = "Training failed";
         m_last_error  = (StringLen(err) > 0) ? err : "Python training failed";
         out_just_failed = true;
         return false;
      }

      return false;
   }

   ENUM_TRAIN_STATUS GetStatus() const      { return m_status; }
   string            GetStatusText() const  { return m_status_text; }
   string            GetLastError() const   { return m_last_error; }
   string            GetDirFile() const     { return m_dir_file; }
   string            GetRegFile() const     { return m_reg_file; }
   string            GetDirSHA256() const   { return m_dir_sha256; }
   string            GetRegSHA256() const   { return m_reg_sha256; }
   double            GetDirAccuracy() const { return m_dir_acc; }
   double            GetRegAccuracy() const { return m_reg_acc; }
};
//=== END BUNDLED: Include/AI/ModelTrainer.mqh ===

//=== BEGIN BUNDLED: Include/Strategy/Regime.mqh ===
//+------------------------------------------------------------------+
//|                                                       Regime.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|              Market Regime Engine (Indicators + AI + Hysteresis) |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Internal Strategy Candidate Output                               |
//+------------------------------------------------------------------+
struct StrategyCandidate
{
   ENUM_SIGNAL_DIRECTION direction;
   string                strategy_name;
   string                rationale;
   string                invalidation;
   double                entry_price;
   double                stop_loss;
   double                take_profit;
   double                expected_r;
   double                score;        // 0.0 .. 100.0
   bool                  is_valid;
   datetime              bar_time;

   void Reset()
   {
      direction     = DIR_NONE;
      strategy_name = "NONE";
      rationale     = "";
      invalidation  = "";
      entry_price   = 0.0;
      stop_loss     = 0.0;
      take_profit   = 0.0;
      expected_r    = 0.0;
      score         = 0.0;
      is_valid      = false;
      bar_time      = 0;
   }
};

//+------------------------------------------------------------------+
//| Regime Evaluation Snapshot                                       |
//+------------------------------------------------------------------+
struct RegimeSnapshot
{
   ENUM_REGIME_TYPE regime;
   ENUM_REGIME_TYPE raw_regime;
   int              persistence_bars;
   double           adx_value;
   double           plus_di;
   double           minus_di;
   double           ema_fast;
   double           ema_slow;
   double           ema_slope_atr;
   double           atr_points;
   double           realized_vol_points;
   double           atr_rv_ratio;
   double           range_compression_ratio;
   double           spread_points;
   double           spread_atr_ratio;
   double           gap_atr_ratio;
   bool             is_abnormal;
   string           abnormal_reason;
   bool             data_ready;
   datetime         bar_time;

   void Reset()
   {
      regime                  = REGIME_UNKNOWN;
      raw_regime              = REGIME_UNKNOWN;
      persistence_bars        = 0;
      adx_value               = 0.0;
      plus_di                 = 0.0;
      minus_di                = 0.0;
      ema_fast                = 0.0;
      ema_slow                = 0.0;
      ema_slope_atr           = 0.0;
      atr_points              = 0.0;
      realized_vol_points     = 0.0;
      atr_rv_ratio            = 1.0;
      range_compression_ratio = 1.0;
      spread_points           = 0.0;
      spread_atr_ratio        = 0.0;
      gap_atr_ratio           = 0.0;
      is_abnormal             = false;
      abnormal_reason         = "";
      data_ready              = false;
      bar_time                = 0;
   }
};

//+------------------------------------------------------------------+
//| CRegimeEngine: Strictly _Symbol, Cached Handles, Bounded History |
//+------------------------------------------------------------------+
class CRegimeEngine
{
private:
   ENUM_TIMEFRAMES  m_tf;
   int              m_adx_handle;
   int              m_ema_fast_handle;
   int              m_ema_slow_handle;
   int              m_atr_handle;

   int              m_min_persistence_bars;
   ENUM_REGIME_TYPE m_confirmed_regime;
   ENUM_REGIME_TYPE m_pending_regime;
   int              m_pending_count;
   datetime         m_last_bar_time;

   datetime         m_cached_bar_time;
   bool             m_cache_valid;
   double           m_cached_atr_price;
   RegimeSnapshot   m_cached_base;

   void ReleaseHandles()
   {
      if(m_adx_handle != INVALID_HANDLE)      { IndicatorRelease(m_adx_handle);      m_adx_handle = INVALID_HANDLE; }
      if(m_ema_fast_handle != INVALID_HANDLE) { IndicatorRelease(m_ema_fast_handle); m_ema_fast_handle = INVALID_HANDLE; }
      if(m_ema_slow_handle != INVALID_HANDLE) { IndicatorRelease(m_ema_slow_handle); m_ema_slow_handle = INVALID_HANDLE; }
      if(m_atr_handle != INVALID_HANDLE)      { IndicatorRelease(m_atr_handle);      m_atr_handle = INVALID_HANDLE; }
   }

public:
   CRegimeEngine()
   {
      m_tf                   = PERIOD_H1;
      m_adx_handle           = INVALID_HANDLE;
      m_ema_fast_handle      = INVALID_HANDLE;
      m_ema_slow_handle      = INVALID_HANDLE;
      m_atr_handle           = INVALID_HANDLE;
      m_min_persistence_bars = 2;
      m_confirmed_regime     = REGIME_UNKNOWN;
      m_pending_regime       = REGIME_UNKNOWN;
      m_pending_count        = 0;
      m_last_bar_time        = 0;
      m_cached_bar_time      = 0;
      m_cache_valid          = false;
      m_cached_atr_price     = 0.0;
      m_cached_base.Reset();
   }

   ~CRegimeEngine()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_H1, const int persistence_bars = 2)
   {
      Deinit();
      m_tf                   = tf;
      m_min_persistence_bars = MathMax(1, MathMin(5, persistence_bars));

      // Strictly _Symbol only
      m_adx_handle      = iADX(_Symbol, m_tf, 14);
      m_ema_fast_handle = iMA(_Symbol, m_tf, 20, 0, MODE_EMA, PRICE_CLOSE);
      m_ema_slow_handle = iMA(_Symbol, m_tf, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_atr_handle      = iATR(_Symbol, m_tf, 14);

      if(m_adx_handle == INVALID_HANDLE || m_ema_fast_handle == INVALID_HANDLE ||
         m_ema_slow_handle == INVALID_HANDLE || m_atr_handle == INVALID_HANDLE)
      {
         ReleaseHandles();
         return false;
      }
      return true;
   }

   void Deinit()
   {
      ReleaseHandles();
      m_confirmed_regime = REGIME_UNKNOWN;
      m_pending_regime   = REGIME_UNKNOWN;
      m_pending_count    = 0;
      m_last_bar_time    = 0;
      m_cached_bar_time  = 0;
      m_cache_valid      = false;
      m_cached_atr_price = 0.0;
      m_cached_base.Reset();
   }

   int GetHandleCount() const
   {
      int c = 0;
      if(m_adx_handle != INVALID_HANDLE)      c++;
      if(m_ema_fast_handle != INVALID_HANDLE) c++;
      if(m_ema_slow_handle != INVALID_HANDLE) c++;
      if(m_atr_handle != INVALID_HANDLE)      c++;
      return c;
   }

   //--- Shared lightweight Wilder ATR(14) on closed bars [1..] from series MqlRates
   static double ComputeWilderATR(const MqlRates &rates[], const int total_bars, const int period = 14)
   {
      if(total_bars < period + 2)
         return 0.0;

      const int oldest = total_bars - 2;
      double sum_tr = 0.0;
      for(int k = oldest; k > oldest - period; k--)
      {
         const double hl = rates[k].high - rates[k].low;
         const double hc = MathAbs(rates[k].high - rates[k + 1].close);
         const double lc = MathAbs(rates[k].low  - rates[k + 1].close);
         sum_tr += MathMax(hl, MathMax(hc, lc));
      }
      double atr = sum_tr / (double)period;

      for(int k = oldest - period; k >= 1; k--)
      {
         const double hl = rates[k].high - rates[k].low;
         const double hc = MathAbs(rates[k].high - rates[k + 1].close);
         const double lc = MathAbs(rates[k].low  - rates[k + 1].close);
         const double tr = MathMax(hl, MathMax(hc, lc));
         atr = (atr * (double)(period - 1) + tr) / (double)period;
      }
      return atr;
   }

   //--- Shared lightweight EMA on closed bars [1..] from series MqlRates (returns bar[1] and bar[shift_out])
   static bool ComputeEMA(const MqlRates &rates[], const int total_bars, const int period,
                          double &out_bar1, double &out_bar_shift, const int shift_idx = 3)
   {
      out_bar1 = 0.0;
      out_bar_shift = 0.0;
      if(total_bars < period + shift_idx + 2 || period <= 0)
         return false;

      const int oldest = total_bars - 1;
      double sum = 0.0;
      for(int k = oldest; k > oldest - period; k--)
         sum += rates[k].close;

      double ema = sum / (double)period;
      const double alpha = 2.0 / ((double)period + 1.0);

      for(int k = oldest - period; k >= 1; k--)
      {
         ema = alpha * rates[k].close + (1.0 - alpha) * ema;
         if(k == shift_idx)
            out_bar_shift = ema;
         if(k == 1)
            out_bar1 = ema;
      }
      return (out_bar1 > 0.0);
   }

   bool Evaluate(const SymbolSpecInfo &spec,
                 const AssetProfileConfig &profile,
                 const AIStatusInfo &ai,
                 const double current_spread_points,
                 RegimeSnapshot &out)
   {
      out.Reset();
      out.spread_points = current_spread_points;

      if(!spec.is_valid || spec.point <= 0.0)
      {
         out.is_abnormal     = true;
         out.abnormal_reason = "INVALID_SYMBOL_SPEC";
         out.raw_regime      = REGIME_ABNORMAL;
         out.regime          = REGIME_ABNORMAL;
         m_confirmed_regime  = REGIME_ABNORMAL;
         return false;
      }

      if(m_adx_handle == INVALID_HANDLE || m_ema_fast_handle == INVALID_HANDLE ||
         m_ema_slow_handle == INVALID_HANDLE || m_atr_handle == INVALID_HANDLE)
      {
         return false;
      }

      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(m_cache_valid && cur_bar > 0 && cur_bar == m_cached_bar_time)
      {
         out               = m_cached_base;
         out.spread_points = current_spread_points;
         if(m_cached_atr_price > 0.0)
            out.spread_atr_ratio = current_spread_points / MathMax(1.0, out.atr_points);
      }
      else
      {
         const int bars_needed = 40;
         if(bars_needed > OB_MAX_INDICATOR_BARS)
            return false;

         if(Bars(_Symbol, m_tf) < bars_needed ||
            BarsCalculated(m_adx_handle) < bars_needed ||
            BarsCalculated(m_ema_fast_handle) < bars_needed ||
            BarsCalculated(m_ema_slow_handle) < bars_needed ||
            BarsCalculated(m_atr_handle) < bars_needed)
         {
            return false;
         }

         MqlRates rates[];
         double adx_main[], adx_plus[], adx_minus[];
         double ema_fast[], ema_slow[], atr_buf[];

         ArraySetAsSeries(rates, true);
         ArraySetAsSeries(adx_main, true);
         ArraySetAsSeries(adx_plus, true);
         ArraySetAsSeries(adx_minus, true);
         ArraySetAsSeries(ema_fast, true);
         ArraySetAsSeries(ema_slow, true);
         ArraySetAsSeries(atr_buf, true);

         if(CopyRates(_Symbol, m_tf, 0, bars_needed, rates) < bars_needed)
            return false;
         if(CopyBuffer(m_adx_handle, 0, 0, 10, adx_main) < 10)
            return false;
         if(CopyBuffer(m_adx_handle, 1, 0, 10, adx_plus) < 10)
            return false;
         if(CopyBuffer(m_adx_handle, 2, 0, 10, adx_minus) < 10)
            return false;
         if(CopyBuffer(m_ema_fast_handle, 0, 0, 10, ema_fast) < 10)
            return false;
         if(CopyBuffer(m_ema_slow_handle, 0, 0, 10, ema_slow) < 10)
            return false;
         if(CopyBuffer(m_atr_handle, 0, 0, 10, atr_buf) < 10)
            return false;

         // Use last closed bar [1] for stability
         out.data_ready = true;
         out.bar_time   = rates[1].time;
         out.adx_value  = adx_main[1];
         out.plus_di    = adx_plus[1];
         out.minus_di   = adx_minus[1];
         out.ema_fast   = ema_fast[1];
         out.ema_slow   = ema_slow[1];

         const double atr_price = atr_buf[1];
         out.atr_points = atr_price / spec.point;

         if(atr_price > 0.0)
         {
            out.ema_slope_atr    = (ema_fast[1] - ema_fast[4]) / (3.0 * atr_price);
            out.spread_atr_ratio = current_spread_points / MathMax(1.0, out.atr_points);
            out.gap_atr_ratio    = MathAbs(rates[1].open - rates[2].close) / atr_price;
         }

         // Realized volatility (20-bar std dev of close-to-close changes in points)
         double diffs[20];
         double sum_diff = 0.0;
         for(int i = 1; i <= 20; i++)
         {
            diffs[i - 1] = (rates[i].close - rates[i + 1].close) / spec.point;
            sum_diff += diffs[i - 1];
         }
         const double mean_diff = sum_diff / 20.0;
         double var_sum = 0.0;
         for(int i = 0; i < 20; i++)
         {
            const double d = diffs[i] - mean_diff;
            var_sum += d * d;
         }
         out.realized_vol_points = MathSqrt(var_sum / 20.0);
         if(out.realized_vol_points > 0.0)
            out.atr_rv_ratio = out.atr_points / out.realized_vol_points;
         else
            out.atr_rv_ratio = 1.0;

         // Range compression/expansion: recent 5 closed bars vs prior 20 closed bars
         double recent_range = 0.0;
         for(int i = 1; i <= 5; i++)
            recent_range += (rates[i].high - rates[i].low);
         recent_range /= 5.0;

         double base_range = 0.0;
         for(int i = 6; i <= 25; i++)
            base_range += (rates[i].high - rates[i].low);
         base_range /= 20.0;

         if(base_range > 0.0)
            out.range_compression_ratio = recent_range / base_range;
         else
            out.range_compression_ratio = 1.0;

         if(cur_bar > 0)
         {
            m_cached_bar_time  = cur_bar;
            m_cached_atr_price = atr_price;
            m_cached_base      = out;
            m_cache_valid      = true;
         }
      }

      // Abnormal market checks (ABNORMAL blocks new exposure)
      string ab_reason = "";
      if(profile.max_spread_points > 0.0 && current_spread_points > profile.max_spread_points)
         ab_reason = "SPREAD_EXCEEDS_MAX";
      else if(out.atr_points > 0.0 && profile.max_spread_atr_ratio > 0.0 &&
              out.spread_atr_ratio > profile.max_spread_atr_ratio)
         ab_reason = "SPREAD_ATR_RATIO_HIGH";
      else if(out.gap_atr_ratio > 2.5)
         ab_reason = "GAP_ANOMALY";
      else if(out.realized_vol_points > 0.0 && (out.atr_rv_ratio > 3.0 || out.atr_rv_ratio < 0.25))
         ab_reason = "ATR_RV_ANOMALY";
      else if(profile.min_atr_points > 0.0 && out.atr_points < profile.min_atr_points * 0.25)
         ab_reason = "DEAD_VOLATILITY";
      else if(profile.max_atr_points > 0.0 && out.atr_points > profile.max_atr_points)
         ab_reason = "EXTREME_VOLATILITY";
      else if(ai.status == STATUS_ACTIVE && ai.ai_regime == REGIME_ABNORMAL)
         ab_reason = "AI_ABNORMAL_FLAG";

      if(ab_reason != "")
      {
         out.is_abnormal     = true;
         out.abnormal_reason = ab_reason;
         out.raw_regime      = REGIME_ABNORMAL;
      }
      else if(out.atr_rv_ratio > 1.80 || out.range_compression_ratio > 1.75)
      {
         out.raw_regime = REGIME_HIGH_VOLATILITY;
      }
      else if(out.adx_value >= 22.0 && out.ema_fast > out.ema_slow &&
              out.ema_slope_atr > 0.05 && out.plus_di > out.minus_di)
      {
         out.raw_regime = REGIME_BULL_TREND;
      }
      else if(out.adx_value >= 22.0 && out.ema_fast < out.ema_slow &&
              out.ema_slope_atr < -0.05 && out.minus_di > out.plus_di)
      {
         out.raw_regime = REGIME_BEAR_TREND;
      }
      else if(out.adx_value < 22.0 && MathAbs(out.ema_slope_atr) < 0.12)
      {
         out.raw_regime = REGIME_SIDEWAY;
      }
      else if(ai.status == STATUS_ACTIVE && ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN &&
              ai.ai_regime != REGIME_UNKNOWN && ai.ai_regime != REGIME_ABNORMAL)
      {
         // Advisory AI tie-breaker when indicators are transitional
         out.raw_regime = ai.ai_regime;
      }
      else if(out.ema_fast > out.ema_slow && out.plus_di >= out.minus_di)
      {
         out.raw_regime = REGIME_BULL_TREND;
      }
      else if(out.ema_fast < out.ema_slow && out.minus_di > out.plus_di)
      {
         out.raw_regime = REGIME_BEAR_TREND;
      }
      else
      {
         out.raw_regime = REGIME_SIDEWAY;
      }

      // Persistence / Hysteresis
      if(out.is_abnormal)
      {
         // Immediate switch to ABNORMAL for safety
         m_confirmed_regime = REGIME_ABNORMAL;
         m_pending_regime   = REGIME_ABNORMAL;
         m_pending_count    = m_min_persistence_bars;
         m_last_bar_time    = out.bar_time;
      }
      else if(m_confirmed_regime == REGIME_UNKNOWN)
      {
         m_confirmed_regime = out.raw_regime;
         m_pending_regime   = out.raw_regime;
         m_pending_count    = 1;
         m_last_bar_time    = out.bar_time;
      }
      else if(out.bar_time != m_last_bar_time)
      {
         m_last_bar_time = out.bar_time;
         if(out.raw_regime == m_confirmed_regime)
         {
            m_pending_regime = out.raw_regime;
            m_pending_count  = m_min_persistence_bars;
         }
         else
         {
            if(out.raw_regime == m_pending_regime)
               m_pending_count++;
            else
            {
               m_pending_regime = out.raw_regime;
               m_pending_count  = 1;
            }

            if(m_pending_count >= m_min_persistence_bars)
               m_confirmed_regime = m_pending_regime;
         }
      }

      out.regime           = m_confirmed_regime;
      out.persistence_bars = m_pending_count;
      return true;
   }
};
//=== END BUNDLED: Include/Strategy/Regime.mqh ===

//=== BEGIN BUNDLED: Include/Strategy/MTF.mqh ===
//+------------------------------------------------------------------+
//|                                                          MTF.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Multi-Timeframe Context Analyzer (D1/H4/H1/M15/M5)       |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Single Timeframe Context                                         |
//+------------------------------------------------------------------+
struct TFContext
{
   ENUM_TIMEFRAMES       timeframe;
   bool                  has_history;
   ENUM_SIGNAL_DIRECTION bias;
   double                close_price;
   double                ema_fast;
   double                ema_slow;
   double                atr_price;
   double                slope_atr;
   datetime              bar_time;

   void Reset(const ENUM_TIMEFRAMES tf = PERIOD_CURRENT)
   {
      timeframe   = tf;
      has_history = false;
      bias        = DIR_NONE;
      close_price = 0.0;
      ema_fast    = 0.0;
      ema_slow    = 0.0;
      atr_price   = 0.0;
      slope_atr   = 0.0;
      bar_time    = 0;
   }
};

//+------------------------------------------------------------------+
//| Multi-Timeframe Aggregated Context                               |
//+------------------------------------------------------------------+
struct MTFContext
{
   TFContext d1;
   TFContext h4;
   TFContext h1;
   TFContext m15;
   TFContext m5;

   bool      all_ready;
   bool      blocks_signals;
   string    missing_tfs;
   string    bias_label;
   int       bull_score;
   int       bear_score;
   bool      buy_aligned;
   bool      sell_aligned;

   void Reset()
   {
      d1.Reset(PERIOD_D1);
      h4.Reset(PERIOD_H4);
      h1.Reset(PERIOD_H1);
      m15.Reset(PERIOD_M15);
      m5.Reset(PERIOD_M5);
      all_ready      = false;
      blocks_signals = true;
      missing_tfs    = "ALL";
      bias_label     = "NO_DATA";
      bull_score     = 0;
      bear_score     = 0;
      buy_aligned    = false;
      sell_aligned   = false;
   }
};

//+------------------------------------------------------------------+
//| CMTFAnalyzer: Strictly _Symbol, Cached Handles, Bounded History  |
//+------------------------------------------------------------------+
class CMTFAnalyzer
{
private:
   struct TFHandles
   {
      ENUM_TIMEFRAMES tf;
      string          name;
      int             ema_fast;
      int             ema_slow;
      int             atr;

      void Reset(const ENUM_TIMEFRAMES t = PERIOD_CURRENT, const string n = "")
      {
         tf       = t;
         name     = n;
         ema_fast = INVALID_HANDLE;
         ema_slow = INVALID_HANDLE;
         atr      = INVALID_HANDLE;
      }
   };

   TFHandles m_tf[5];
   datetime  m_cached_bar_time[5];
   TFContext m_cached_ctx[5];

   void ReleaseAll()
   {
      for(int i = 0; i < 5; i++)
      {
         m_tf[i].ema_fast = INVALID_HANDLE;
         m_tf[i].ema_slow = INVALID_HANDLE;
         m_tf[i].atr      = INVALID_HANDLE;
         m_cached_bar_time[i] = 0;
         m_cached_ctx[i].Reset(m_tf[i].tf);
      }
   }

   bool EvaluateOne(const int idx, TFContext &out)
   {
      out.Reset(m_tf[idx].tf);

      const datetime cur_bar = iTime(_Symbol, m_tf[idx].tf, 0);
      if(cur_bar > 0 && cur_bar == m_cached_bar_time[idx] && m_cached_ctx[idx].has_history)
      {
         out = m_cached_ctx[idx];
         return true;
      }

      const int bars_needed = 120;
      if(bars_needed > OB_MAX_INDICATOR_BARS)
         return false;

      if(Bars(_Symbol, m_tf[idx].tf) < 60)
         return false;

      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      const int copied = CopyRates(_Symbol, m_tf[idx].tf, 0, bars_needed, rates);
      if(copied < 60)
         return false;

      double ema_f1 = 0.0, ema_f3 = 0.0, ema_s1 = 0.0, ema_s3 = 0.0;
      if(!CRegimeEngine::ComputeEMA(rates, copied, 20, ema_f1, ema_f3, 3) ||
         !CRegimeEngine::ComputeEMA(rates, copied, 50, ema_s1, ema_s3, 3))
      {
         return false;
      }

      const double atr_val = CRegimeEngine::ComputeWilderATR(rates, copied, 14);
      if(atr_val <= 0.0)
         return false;

      out.has_history = true;
      out.close_price = rates[1].close;
      out.ema_fast    = ema_f1;
      out.ema_slow    = ema_s1;
      out.atr_price   = atr_val;
      out.slope_atr   = (ema_f1 - ema_f3) / (2.0 * atr_val);
      out.bar_time    = rates[1].time;

      if(out.close_price > out.ema_fast && out.ema_fast > out.ema_slow && out.slope_atr > 0.01)
         out.bias = DIR_BUY;
      else if(out.close_price < out.ema_fast && out.ema_fast < out.ema_slow && out.slope_atr < -0.01)
         out.bias = DIR_SELL;
      else
         out.bias = DIR_NONE;

      if(cur_bar > 0)
      {
         m_cached_bar_time[idx] = cur_bar;
         m_cached_ctx[idx]      = out;
      }
      return true;
   }

public:
   CMTFAnalyzer()
   {
      m_tf[0].Reset(PERIOD_D1,  "D1");
      m_tf[1].Reset(PERIOD_H4,  "H4");
      m_tf[2].Reset(PERIOD_H1,  "H1");
      m_tf[3].Reset(PERIOD_M15, "M15");
      m_tf[4].Reset(PERIOD_M5,  "M5");
      for(int i = 0; i < 5; i++)
      {
         m_cached_bar_time[i] = 0;
         m_cached_ctx[i].Reset(m_tf[i].tf);
      }
   }

   ~CMTFAnalyzer()
   {
      Deinit();
   }

   bool Init()
   {
      Deinit();
      return true;
   }

   int GetHandleCount() const { return 0; }

   void Deinit()
   {
      ReleaseAll();
   }

   bool Evaluate(MTFContext &out)
   {
      out.Reset();

      const bool ok_d1  = EvaluateOne(0, out.d1);
      const bool ok_h4  = EvaluateOne(1, out.h4);
      const bool ok_h1  = EvaluateOne(2, out.h1);
      const bool ok_m15 = EvaluateOne(3, out.m15);
      const bool ok_m5  = EvaluateOne(4, out.m5);

      string missing = "";
      if(!ok_d1)  missing += "D1 ";
      if(!ok_h4)  missing += "H4 ";
      if(!ok_h1)  missing += "H1 ";
      if(!ok_m15) missing += "M15 ";
      if(!ok_m5)  missing += "M5 ";
      StringTrimRight(missing);

      out.missing_tfs    = (missing == "") ? "NONE" : missing;
      out.all_ready      = (ok_d1 && ok_h4 && ok_h1 && ok_m15 && ok_m5);

      // Core requirement: H1 + at least one entry TF (M15 or M5). Missing D1/H4 degrades gracefully.
      const bool core_ready = (ok_h1 && (ok_m15 || ok_m5));
      out.blocks_signals = !core_ready;

      if(!core_ready)
      {
         out.bias_label = "NO_DATA";
         return false;
      }

      // Weighted bias: D1(3), H4(3), H1(2), M15(1), M5(1)
      int bull = 0, bear = 0, max_w = 0;
      if(ok_d1)  { max_w += 3; if(out.d1.bias  == DIR_BUY) bull += 3; else if(out.d1.bias  == DIR_SELL) bear += 3; }
      if(ok_h4)  { max_w += 3; if(out.h4.bias  == DIR_BUY) bull += 3; else if(out.h4.bias  == DIR_SELL) bear += 3; }
      if(ok_h1)  { max_w += 2; if(out.h1.bias  == DIR_BUY) bull += 2; else if(out.h1.bias  == DIR_SELL) bear += 2; }
      if(ok_m15) { max_w += 1; if(out.m15.bias == DIR_BUY) bull += 1; else if(out.m15.bias == DIR_SELL) bear += 1; }
      if(ok_m5)  { max_w += 1; if(out.m5.bias  == DIR_BUY) bull += 1; else if(out.m5.bias  == DIR_SELL) bear += 1; }

      out.bull_score = bull;
      out.bear_score = bear;

      // Alignment: available HTF (D1/H4) must not oppose, and H1/M15/M5 confirm
      const bool htf_no_sell = ((!ok_d1 || out.d1.bias != DIR_SELL) && (!ok_h4 || out.h4.bias != DIR_SELL));
      const bool htf_no_buy  = ((!ok_d1 || out.d1.bias != DIR_BUY)  && (!ok_h4 || out.h4.bias != DIR_BUY));
      const int  req_score   = (max_w >= 8) ? 5 : MathMax(2, (int)MathCeil((double)max_w * 0.5));

      out.buy_aligned  = (htf_no_sell && bull >= req_score &&
                          (out.h1.bias == DIR_BUY  || out.m15.bias == DIR_BUY  || out.m5.bias == DIR_BUY));
      out.sell_aligned = (htf_no_buy  && bear >= req_score &&
                          (out.h1.bias == DIR_SELL || out.m15.bias == DIR_SELL || out.m5.bias == DIR_SELL));

      if(bull >= req_score + 1 && bear <= 2)
         out.bias_label = "BULLISH";
      else if(bear >= req_score + 1 && bull <= 2)
         out.bias_label = "BEARISH";
      else if(bull > 0 && bear > 0)
         out.bias_label = "MIXED";
      else
         out.bias_label = "NEUTRAL";

      return true;
   }
};
//=== END BUNDLED: Include/Strategy/MTF.mqh ===

//=== BEGIN BUNDLED: Include/Strategy/Trend.mqh ===
//+------------------------------------------------------------------+
//|                                                        Trend.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|              Trend / Pullback Strategy (Non-Redundant Checks)    |
//+------------------------------------------------------------------+


class CTrendStrategy
{
private:
   ENUM_TIMEFRAMES m_tf;
   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   int             m_copied_bars;
   double          m_ema_f1;
   double          m_ema_f2;
   double          m_ema_s1;
   double          m_atr_val;
   string          m_last_reject_reason;

   bool Reject(const string reason)
   {
      m_last_reject_reason = reason;
      return false;
   }

public:
   CTrendStrategy()
   {
      m_tf                 = PERIOD_M15;
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_copied_bars        = 0;
      m_ema_f1             = 0.0;
      m_ema_f2             = 0.0;
      m_ema_s1             = 0.0;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   ~CTrendStrategy()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_M15)
   {
      Deinit();
      m_tf = tf;
      return true;
   }

   int    GetHandleCount()      const { return 0; }
   string GetLastRejectReason() const { return m_last_reject_reason; }

   void Deinit()
   {
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_copied_bars        = 0;
      m_last_reject_reason = "";
   }

   bool Evaluate(const SymbolSpecInfo &spec,
                 const AssetProfileConfig &profile,
                 const RegimeSnapshot &regime,
                 const MTFContext &mtf,
                 const double bid,
                 const double ask,
                 StrategyCandidate &out)
   {
      out.Reset();
      m_last_reject_reason = "";

      if(!spec.is_valid || spec.point <= 0.0 || !regime.data_ready || regime.is_abnormal)
         return Reject("REGIME_OR_SPEC_INVALID");
      if(mtf.blocks_signals || !mtf.h1.has_history)
         return Reject("MTF_NOT_READY");

      const bool high_vol_trend = (regime.regime == REGIME_HIGH_VOLATILITY && regime.adx_value >= 25.0);
      if(regime.regime != REGIME_BULL_TREND && regime.regime != REGIME_BEAR_TREND && !high_vol_trend)
         return Reject("REGIME_NOT_TREND");

      const int bars_needed = 120;
      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < 60)
            return Reject("INSUFFICIENT_BARS");

         ArraySetAsSeries(m_rates, true);
         m_copied_bars = CopyRates(_Symbol, m_tf, 0, bars_needed, m_rates);
         if(m_copied_bars < 60)
            return Reject("COPY_RATES_FAIL");

         double ema_s2 = 0.0;
         if(!CRegimeEngine::ComputeEMA(m_rates, m_copied_bars, 20, m_ema_f1, m_ema_f2, 2) ||
            !CRegimeEngine::ComputeEMA(m_rates, m_copied_bars, 50, m_ema_s1, ema_s2, 2))
            return Reject("EMA_CALC_FAIL");

         m_atr_val = CRegimeEngine::ComputeWilderATR(m_rates, m_copied_bars, 14);
         if(m_atr_val <= 0.0)
            return Reject("ATR_ZERO");

         if(cur_bar > 0)
         {
            m_cached_bar_time = cur_bar;
            m_cache_valid     = true;
         }
      }

      const double atr = m_atr_val;
      if(atr <= 0.0)
         return Reject("ATR_ZERO");

      const double range1 = m_rates[1].high - m_rates[1].low;
      const double body1  = MathAbs(m_rates[1].close - m_rates[1].open);
      if(range1 <= 0.0)
         return Reject("ZERO_RANGE");

      const double base_sl_mult = (profile.default_sl_atr_mult > 0.5) ? profile.default_sl_atr_mult : 1.5;
      const double sl_mult = high_vol_trend ? (base_sl_mult * 1.25) : base_sl_mult;
      const double tp_mult = (profile.default_tp_atr_mult > 1.0) ? profile.default_tp_atr_mult : 2.5;
      const double min_r   = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      const bool bull_regime = (regime.regime == REGIME_BULL_TREND ||
                                (high_vol_trend && regime.ema_fast > regime.ema_slow && regime.plus_di > regime.minus_di));
      const bool bear_regime = (regime.regime == REGIME_BEAR_TREND ||
                                (high_vol_trend && regime.ema_fast < regime.ema_slow && regime.minus_di > regime.plus_di));

      // BUY: Bull regime + MTF aligned + pullback into EMA20/50 zone + bullish resumption
      if(bull_regime && mtf.buy_aligned && m_ema_f1 > m_ema_s1)
      {
         const bool pulled_back = (m_rates[1].low <= m_ema_f1 + 0.25 * atr || m_rates[2].low <= m_ema_f2 + 0.25 * atr) &&
                                  (m_rates[1].low >= m_ema_s1 - 0.50 * atr);
         const bool resumed     = (m_rates[1].close > m_rates[1].open) &&
                                  (m_rates[1].close > m_ema_f1) &&
                                  (body1 >= 0.35 * range1);

         if(pulled_back && resumed)
         {
            double swing_low = m_rates[1].low;
            for(int i = 2; i <= 6; i++)
               swing_low = MathMin(swing_low, m_rates[i].low);

            const double entry    = ask;
            const double sl_atr   = entry - sl_mult * atr;
            const double sl_swing = swing_low - 0.25 * atr;
            const double sl       = NormalizeDouble(MathMin(sl_atr, MathMax(sl_swing, entry - 2.5 * atr)), spec.digits);
            const double risk     = entry - sl;
            if(risk <= spec.point)
               return Reject("RISK_TOO_SMALL");

            const double tp_dist  = MathMax(tp_mult * atr, min_r * risk);
            if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
               return Reject("TP_BELOW_3X_SPREAD");
            const double tp       = NormalizeDouble(entry + tp_dist, spec.digits);

            out.direction     = DIR_BUY;
            out.strategy_name = "TREND_PULLBACK";
            out.entry_price   = NormalizeDouble(entry, spec.digits);
            out.stop_loss     = sl;
            out.take_profit   = tp;
            out.expected_r    = (tp - entry) / risk;
            out.score         = 66.0 + MathMin(14.0, MathMax(0.0, regime.adx_value - 22.0) * 0.6) + (mtf.bull_score >= 8 ? 6.0 : 0.0);
            out.rationale     = StringFormat("Bull trend pullback to EMA20/50; ADX=%.1f; MTF=%s", regime.adx_value, mtf.bias_label);
            out.invalidation  = StringFormat("Close below %.5f (pullback swing low)", sl);
            out.bar_time      = m_rates[1].time;
            out.is_valid      = (out.expected_r >= min_r);
            if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
            return out.is_valid;
         }
         return Reject("NO_PULLBACK_OR_RESUME");
      }

      // SELL: Bear regime + MTF aligned + pullback into EMA20/50 zone + bearish resumption
      if(bear_regime && mtf.sell_aligned && m_ema_f1 < m_ema_s1)
      {
         const bool pulled_back = (m_rates[1].high >= m_ema_f1 - 0.25 * atr || m_rates[2].high >= m_ema_f2 - 0.25 * atr) &&
                                  (m_rates[1].high <= m_ema_s1 + 0.50 * atr);
         const bool resumed     = (m_rates[1].close < m_rates[1].open) &&
                                  (m_rates[1].close < m_ema_f1) &&
                                  (body1 >= 0.35 * range1);

         if(pulled_back && resumed)
         {
            double swing_high = m_rates[1].high;
            for(int i = 2; i <= 6; i++)
               swing_high = MathMax(swing_high, m_rates[i].high);

            const double entry    = bid;
            const double sl_atr   = entry + sl_mult * atr;
            const double sl_swing = swing_high + 0.25 * atr;
            const double sl       = NormalizeDouble(MathMax(sl_atr, MathMin(sl_swing, entry + 2.5 * atr)), spec.digits);
            const double risk     = sl - entry;
            if(risk <= spec.point)
               return Reject("RISK_TOO_SMALL");

            const double tp_dist  = MathMax(tp_mult * atr, min_r * risk);
            if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
               return Reject("TP_BELOW_3X_SPREAD");
            const double tp       = NormalizeDouble(entry - tp_dist, spec.digits);

            out.direction     = DIR_SELL;
            out.strategy_name = "TREND_PULLBACK";
            out.entry_price   = NormalizeDouble(entry, spec.digits);
            out.stop_loss     = sl;
            out.take_profit   = tp;
            out.expected_r    = (entry - tp) / risk;
            out.score         = 66.0 + MathMin(14.0, MathMax(0.0, regime.adx_value - 22.0) * 0.6) + (mtf.bear_score >= 8 ? 6.0 : 0.0);
            out.rationale     = StringFormat("Bear trend pullback to EMA20/50; ADX=%.1f; MTF=%s", regime.adx_value, mtf.bias_label);
            out.invalidation  = StringFormat("Close above %.5f (pullback swing high)", sl);
            out.bar_time      = m_rates[1].time;
            out.is_valid      = (out.expected_r >= min_r);
            if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
            return out.is_valid;
         }
         return Reject("NO_PULLBACK_OR_RESUME");
      }

      return Reject("MTF_OR_EMA_NOT_ALIGNED");
   }
};
//=== END BUNDLED: Include/Strategy/Trend.mqh ===

//=== BEGIN BUNDLED: Include/Strategy/MeanReversion.mqh ===
//+------------------------------------------------------------------+
//|                                                MeanReversion.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Mean Reversion Strategy (Validated Range Only)           |
//+------------------------------------------------------------------+


class CMeanReversionStrategy
{
private:
   ENUM_TIMEFRAMES m_tf;
   int             m_bands_handle;

   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   double          m_bb_mid[];
   double          m_bb_upper[];
   double          m_bb_lower[];
   double          m_atr_val;
   string          m_last_reject_reason;

   void ReleaseHandles()
   {
      if(m_bands_handle != INVALID_HANDLE) { IndicatorRelease(m_bands_handle); m_bands_handle = INVALID_HANDLE; }
   }

   bool Reject(const string reason)
   {
      m_last_reject_reason = reason;
      return false;
   }

public:
   CMeanReversionStrategy()
   {
      m_tf                 = PERIOD_M15;
      m_bands_handle       = INVALID_HANDLE;
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   ~CMeanReversionStrategy()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_M15)
   {
      Deinit();
      m_tf = tf;
      // Strictly _Symbol only
      m_bands_handle = iBands(_Symbol, m_tf, 20, 0, 2.0, PRICE_CLOSE);
      if(m_bands_handle == INVALID_HANDLE)
         return false;
      return true;
   }

   int    GetHandleCount()      const { return (m_bands_handle != INVALID_HANDLE) ? 1 : 0; }
   string GetLastRejectReason() const { return m_last_reject_reason; }

   void Deinit()
   {
      ReleaseHandles();
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   bool Evaluate(const SymbolSpecInfo &spec,
                 const AssetProfileConfig &profile,
                 const RegimeSnapshot &regime,
                 const MTFContext &mtf,
                 const double bid,
                 const double ask,
                 StrategyCandidate &out)
   {
      out.Reset();
      m_last_reject_reason = "";

      // Strictly validated range only
      if(!spec.is_valid || spec.point <= 0.0 || !regime.data_ready || regime.is_abnormal)
         return Reject("REGIME_OR_SPEC_INVALID");
      if(mtf.blocks_signals || !mtf.h1.has_history)
         return Reject("MTF_NOT_READY");
      if(regime.regime != REGIME_SIDEWAY || regime.adx_value >= 22.0 || regime.range_compression_ratio > 1.25)
         return Reject("NOT_SIDEWAY_RANGE");

      const int bars_needed = 35;
      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < bars_needed || BarsCalculated(m_bands_handle) < 30)
            return Reject("INSUFFICIENT_BARS");

         ArraySetAsSeries(m_rates, true);
         ArraySetAsSeries(m_bb_mid, true);
         ArraySetAsSeries(m_bb_upper, true);
         ArraySetAsSeries(m_bb_lower, true);

         const int copied = CopyRates(_Symbol, m_tf, 0, bars_needed, m_rates);
         if(copied < bars_needed)                             return Reject("COPY_RATES_FAIL");
         if(CopyBuffer(m_bands_handle, 0, 0, 5, m_bb_mid) < 5)   return Reject("BB_COPY_FAIL");
         if(CopyBuffer(m_bands_handle, 1, 0, 5, m_bb_upper) < 5) return Reject("BB_COPY_FAIL");
         if(CopyBuffer(m_bands_handle, 2, 0, 5, m_bb_lower) < 5) return Reject("BB_COPY_FAIL");

         m_atr_val = CRegimeEngine::ComputeWilderATR(m_rates, copied, 14);
         if(m_atr_val <= 0.0)
            return Reject("ATR_ZERO");

         if(cur_bar > 0)
         {
            m_cached_bar_time = cur_bar;
            m_cache_valid     = true;
         }
      }

      const double atr = m_atr_val;
      if(atr <= 0.0)
         return Reject("ATR_ZERO");

      const double band_width = m_bb_upper[1] - m_bb_lower[1];
      if(band_width < 1.5 * atr)
         return Reject("BAND_TOO_NARROW");

      const double mr_min_r   = MathMin(MathMax(1.25, profile.min_expected_r), 1.25);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      // BUY fade at lower band with rejection close back inside
      const bool touched_lower = (m_rates[1].low <= m_bb_lower[1] || m_rates[2].low <= m_bb_lower[2]);
      const bool bull_reject   = (m_rates[1].close > m_bb_lower[1] && m_rates[1].close > m_rates[1].open && m_rates[1].close < m_bb_mid[1]);
      if(touched_lower && bull_reject)
      {
         const double entry = ask;
         const double extreme_low = MathMin(m_rates[1].low, m_rates[2].low);
         const double sl_raw = MathMax(entry - 1.25 * atr, extreme_low - 0.25 * atr);
         const double sl     = NormalizeDouble(MathMin(sl_raw, entry - 0.65 * atr), spec.digits);
         const double risk   = entry - sl;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         double tp = NormalizeDouble(m_bb_mid[1], spec.digits);
         if(tp <= entry || ((tp - entry) / risk) < mr_min_r)
            tp = NormalizeDouble(m_bb_mid[1] + 0.35 * (m_bb_upper[1] - m_bb_mid[1]), spec.digits);
         if(tp <= entry)
            return Reject("TP_BELOW_ENTRY");

         const double exp_r = (tp - entry) / risk;
         if(exp_r < mr_min_r)
            return Reject("EXP_R_LOW");
         if(spread_pts > 0.0 && ((tp - entry) / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");

         out.direction     = DIR_BUY;
         out.strategy_name = "MEAN_REVERSION";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = exp_r;
         out.score         = 64.0 + MathMin(12.0, (22.0 - regime.adx_value) * 0.8) + MathMin(6.0, MathMax(0.0, exp_r - 1.2) * 5.0);
         out.rationale     = StringFormat("Validated SIDEWAY range (ADX=%.1f); lower BB rejection toward mid/upper", regime.adx_value);
         out.invalidation  = StringFormat("Close below %.5f (range breakdown)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = true;
         return true;
      }

      // SELL fade at upper band with rejection close back inside
      const bool touched_upper = (m_rates[1].high >= m_bb_upper[1] || m_rates[2].high >= m_bb_upper[2]);
      const bool bear_reject   = (m_rates[1].close < m_bb_upper[1] && m_rates[1].close < m_rates[1].open && m_rates[1].close > m_bb_mid[1]);
      if(touched_upper && bear_reject)
      {
         const double entry = bid;
         const double extreme_high = MathMax(m_rates[1].high, m_rates[2].high);
         const double sl_raw = MathMin(entry + 1.25 * atr, extreme_high + 0.25 * atr);
         const double sl     = NormalizeDouble(MathMax(sl_raw, entry + 0.65 * atr), spec.digits);
         const double risk   = sl - entry;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         double tp = NormalizeDouble(m_bb_mid[1], spec.digits);
         if(tp >= entry || ((entry - tp) / risk) < mr_min_r)
            tp = NormalizeDouble(m_bb_mid[1] - 0.35 * (m_bb_mid[1] - m_bb_lower[1]), spec.digits);
         if(tp >= entry)
            return Reject("TP_ABOVE_ENTRY");

         const double exp_r = (entry - tp) / risk;
         if(exp_r < mr_min_r)
            return Reject("EXP_R_LOW");
         if(spread_pts > 0.0 && ((entry - tp) / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");

         out.direction     = DIR_SELL;
         out.strategy_name = "MEAN_REVERSION";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = exp_r;
         out.score         = 64.0 + MathMin(12.0, (22.0 - regime.adx_value) * 0.8) + MathMin(6.0, MathMax(0.0, exp_r - 1.2) * 5.0);
         out.rationale     = StringFormat("Validated SIDEWAY range (ADX=%.1f); upper BB rejection toward mid/lower", regime.adx_value);
         out.invalidation  = StringFormat("Close above %.5f (range breakout)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = true;
         return true;
      }

      return Reject("NO_BB_REJECTION");
   }
};
//=== END BUNDLED: Include/Strategy/MeanReversion.mqh ===

//=== BEGIN BUNDLED: Include/Strategy/Breakout.mqh ===
//+------------------------------------------------------------------+
//|                                                     Breakout.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|              Compression Breakout Strategy                       |
//+------------------------------------------------------------------+


class CBreakoutStrategy
{
private:
   ENUM_TIMEFRAMES m_tf;
   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   double          m_atr_val;
   string          m_last_reject_reason;

   bool Reject(const string reason)
   {
      m_last_reject_reason = reason;
      return false;
   }

public:
   CBreakoutStrategy()
   {
      m_tf                 = PERIOD_M15;
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   ~CBreakoutStrategy()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_M15)
   {
      Deinit();
      m_tf = tf;
      return true;
   }

   int    GetHandleCount()      const { return 0; }
   string GetLastRejectReason() const { return m_last_reject_reason; }

   void Deinit()
   {
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   bool Evaluate(const SymbolSpecInfo &spec,
                 const AssetProfileConfig &profile,
                 const RegimeSnapshot &regime,
                 const MTFContext &mtf,
                 const double bid,
                 const double ask,
                 StrategyCandidate &out)
   {
      out.Reset();
      m_last_reject_reason = "";

      if(!spec.is_valid || spec.point <= 0.0 || !regime.data_ready || regime.is_abnormal)
         return Reject("REGIME_OR_SPEC_INVALID");
      if(mtf.blocks_signals || !mtf.h1.has_history)
         return Reject("MTF_NOT_READY");
      if(regime.regime == REGIME_ABNORMAL || regime.regime == REGIME_UNKNOWN)
         return Reject("REGIME_BLOCKED");

      const int bars_needed = 35;
      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < bars_needed)
            return Reject("INSUFFICIENT_BARS");

         ArraySetAsSeries(m_rates, true);
         const int copied = CopyRates(_Symbol, m_tf, 0, bars_needed, m_rates);
         if(copied < bars_needed)
            return Reject("COPY_RATES_FAIL");

         m_atr_val = CRegimeEngine::ComputeWilderATR(m_rates, copied, 14);
         if(m_atr_val <= 0.0)
            return Reject("ATR_ZERO");

         if(cur_bar > 0)
         {
            m_cached_bar_time = cur_bar;
            m_cache_valid     = true;
         }
      }

      const double atr = m_atr_val;
      if(atr <= 0.0)
         return Reject("ATR_ZERO");

      // Prior 15-bar compression box [2..16]
      double box_high = m_rates[2].high;
      double box_low  = m_rates[2].low;
      for(int i = 3; i <= 16; i++)
      {
         box_high = MathMax(box_high, m_rates[i].high);
         box_low  = MathMin(box_low, m_rates[i].low);
      }

      const double max_box_atr = (regime.regime == REGIME_HIGH_VOLATILITY) ? 3.2 : 2.8;
      const double box_height  = box_high - box_low;
      if(box_height <= 0.0 || box_height > max_box_atr * atr)
         return Reject("NO_COMPRESSION_BOX"); // Not compressed enough

      const double bar_range = m_rates[1].high - m_rates[1].low;
      if(bar_range < 1.05 * atr)
         return Reject("NO_EXPANSION_BAR"); // Breakout bar lacks expansion

      const double tp_mult = MathMax(2.0, profile.default_tp_atr_mult);
      const double min_r   = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      // Bullish breakout above compressed box
      if(m_rates[1].close > box_high && m_rates[1].close > m_rates[1].open &&
         (m_rates[1].close - m_rates[1].low) >= 0.65 * bar_range)
      {
         // Do not break out directly into aligned bearish HTF (D1+H4 both SELL)
         if(mtf.d1.bias == DIR_SELL && mtf.h4.bias == DIR_SELL)
            return Reject("HTF_OPPOSING_SELL");

         const double entry = ask;
         const double sl_box = box_low - 0.15 * atr;
         const double sl_cap = entry - 1.8 * atr;
         const double sl     = NormalizeDouble(MathMax(sl_box, sl_cap), spec.digits);
         const double risk   = entry - sl;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         const double tp_dist = MathMax(min_r * risk, tp_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");
         const double tp = NormalizeDouble(entry + tp_dist, spec.digits);

         out.direction     = DIR_BUY;
         out.strategy_name = "COMPRESSION_BREAKOUT";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (tp - entry) / risk;
         out.score         = 65.0 + (mtf.buy_aligned ? 8.0 : 0.0) + MathMin(8.0, MathMax(0.0, max_box_atr - box_height / atr) * 5.0);
         out.rationale     = StringFormat("15-bar box compression (%.2f ATR) broken upward with expansion", box_height / atr);
         out.invalidation  = StringFormat("Close back below %.5f (failed breakout)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
         return out.is_valid;
      }

      // Bearish breakout below compressed box
      if(m_rates[1].close < box_low && m_rates[1].close < m_rates[1].open &&
         (m_rates[1].high - m_rates[1].close) >= 0.65 * bar_range)
      {
         if(mtf.d1.bias == DIR_BUY && mtf.h4.bias == DIR_BUY)
            return Reject("HTF_OPPOSING_BUY");

         const double entry = bid;
         const double sl_box = box_high + 0.15 * atr;
         const double sl_cap = entry + 1.8 * atr;
         const double sl     = NormalizeDouble(MathMin(sl_box, sl_cap), spec.digits);
         const double risk   = sl - entry;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         const double tp_dist = MathMax(min_r * risk, tp_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");
         const double tp = NormalizeDouble(entry - tp_dist, spec.digits);

         out.direction     = DIR_SELL;
         out.strategy_name = "COMPRESSION_BREAKOUT";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (entry - tp) / risk;
         out.score         = 65.0 + (mtf.sell_aligned ? 8.0 : 0.0) + MathMin(8.0, MathMax(0.0, max_box_atr - box_height / atr) * 5.0);
         out.rationale     = StringFormat("15-bar box compression (%.2f ATR) broken downward with expansion", box_height / atr);
         out.invalidation  = StringFormat("Close back above %.5f (failed breakout)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
         return out.is_valid;
      }

      return Reject("NO_BOX_BREAK");
   }
};
//=== END BUNDLED: Include/Strategy/Breakout.mqh ===

//=== BEGIN BUNDLED: Include/Strategy/Structure.mqh ===
//+------------------------------------------------------------------+
//|                                                    Structure.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Market Structure Strategy (BOS/CHoCH, Sweep, FVG)         |
//+------------------------------------------------------------------+


class CStructureStrategy
{
private:
   ENUM_TIMEFRAMES m_tf;
   datetime        m_cached_bar_time;
   bool            m_cache_valid;
   MqlRates        m_rates[];
   double          m_atr_val;
   string          m_last_reject_reason;

   bool Reject(const string reason)
   {
      m_last_reject_reason = reason;
      return false;
   }

public:
   CStructureStrategy()
   {
      m_tf                 = PERIOD_M15;
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   ~CStructureStrategy()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES tf = PERIOD_M15)
   {
      Deinit();
      m_tf = tf;
      return true;
   }

   int    GetHandleCount()      const { return 0; }
   string GetLastRejectReason() const { return m_last_reject_reason; }

   void Deinit()
   {
      m_cached_bar_time    = 0;
      m_cache_valid        = false;
      m_atr_val            = 0.0;
      m_last_reject_reason = "";
   }

   bool Evaluate(const SymbolSpecInfo &spec,
                 const AssetProfileConfig &profile,
                 const RegimeSnapshot &regime,
                 const MTFContext &mtf,
                 const double bid,
                 const double ask,
                 StrategyCandidate &out)
   {
      out.Reset();
      m_last_reject_reason = "";

      if(!spec.is_valid || spec.point <= 0.0 || !regime.data_ready || regime.is_abnormal)
         return Reject("REGIME_OR_SPEC_INVALID");
      if(mtf.blocks_signals || !mtf.h1.has_history)
         return Reject("MTF_NOT_READY");
      if(regime.regime == REGIME_ABNORMAL || regime.regime == REGIME_UNKNOWN)
         return Reject("REGIME_BLOCKED");

      const int bars_needed = 50;
      const datetime cur_bar = iTime(_Symbol, m_tf, 0);
      if(!m_cache_valid || cur_bar <= 0 || cur_bar != m_cached_bar_time)
      {
         m_cache_valid = false;
         if(Bars(_Symbol, m_tf) < bars_needed)
            return Reject("INSUFFICIENT_BARS");

         ArraySetAsSeries(m_rates, true);
         const int copied = CopyRates(_Symbol, m_tf, 0, bars_needed, m_rates);
         if(copied < bars_needed)
            return Reject("COPY_RATES_FAIL");

         m_atr_val = CRegimeEngine::ComputeWilderATR(m_rates, copied, 14);
         if(m_atr_val <= 0.0)
            return Reject("ATR_ZERO");

         if(cur_bar > 0)
         {
            m_cached_bar_time = cur_bar;
            m_cache_valid     = true;
         }
      }

      const double atr = m_atr_val;
      if(atr <= 0.0)
         return Reject("ATR_ZERO");

      const double min_r      = MathMax(1.8, profile.min_expected_r);
      const double spread_pts = (ask > bid && spec.point > 0.0) ? ((ask - bid) / spec.point) : 0.0;

      // Find most recent confirmed swing high and swing low (2-bar fractal, starting from bar 3)
      double last_swing_high = 0.0;
      double prev_swing_high = 0.0;
      double last_swing_low  = 0.0;
      double prev_swing_low  = 0.0;

      for(int i = 3; i < bars_needed - 2; i++)
      {
         if(m_rates[i].high > m_rates[i - 1].high && m_rates[i].high > m_rates[i - 2].high &&
            m_rates[i].high > m_rates[i + 1].high && m_rates[i].high > m_rates[i + 2].high)
         {
            if(last_swing_high == 0.0) last_swing_high = m_rates[i].high;
            else if(prev_swing_high == 0.0) prev_swing_high = m_rates[i].high;
         }

         if(m_rates[i].low < m_rates[i - 1].low && m_rates[i].low < m_rates[i - 2].low &&
            m_rates[i].low < m_rates[i + 1].low && m_rates[i].low < m_rates[i + 2].low)
         {
            if(last_swing_low == 0.0) last_swing_low = m_rates[i].low;
            else if(prev_swing_low == 0.0) prev_swing_low = m_rates[i].low;
         }

         if(prev_swing_high > 0.0 && prev_swing_low > 0.0)
            break;
      }

      if(last_swing_high <= 0.0 || last_swing_low <= 0.0)
         return Reject("NO_SWING_FOUND");

      // Detect recent FVG (bars 1..5)
      bool has_bull_fvg = false;
      bool has_bear_fvg = false;
      for(int i = 1; i <= 3; i++)
      {
         if(m_rates[i].low > m_rates[i + 2].high + 0.1 * atr)
            has_bull_fvg = true;
         if(m_rates[i].high < m_rates[i + 2].low - 0.1 * atr)
            has_bear_fvg = true;
      }

      // Bullish structure events:
      // 1) BOS/CHoCH: close[1] breaks above last_swing_high (and close[2] <= last_swing_high)
      const bool bull_bos = (m_rates[1].close > last_swing_high && m_rates[2].close <= last_swing_high);
      // 2) Liquidity sweep: wick below last_swing_low, close back above it + bullish close
      const bool bull_sweep = (m_rates[1].low < last_swing_low && m_rates[1].close > last_swing_low && m_rates[1].close > m_rates[1].open);

      int bull_events = 0;
      if(bull_bos)     bull_events++;
      if(bull_sweep)   bull_events++;
      if(has_bull_fvg) bull_events++;

      if(bull_events >= 2 && (bull_bos || bull_sweep) && !(mtf.d1.bias == DIR_SELL && mtf.h4.bias == DIR_SELL))
      {
         const double entry = ask;
         const double sl_ref = bull_sweep ? (m_rates[1].low - 0.25 * atr) : (last_swing_low - 0.25 * atr);
         const double sl     = NormalizeDouble(MathMax(entry - 2.0 * atr, MathMin(entry - 1.0 * atr, sl_ref)), spec.digits);
         const double risk   = entry - sl;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         const double tp_dist = MathMax(min_r * risk, profile.default_tp_atr_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");
         const double tp = NormalizeDouble(entry + tp_dist, spec.digits);

         out.direction     = DIR_BUY;
         out.strategy_name = "STRUCTURE_SMC";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (tp - entry) / risk;
         out.score         = 65.0 + (bull_events >= 3 ? 8.0 : 4.0) + (mtf.buy_aligned ? 6.0 : 0.0);
         out.rationale     = StringFormat("Bullish structure (%s%s%s)",
                                          bull_bos ? "BOS/CHoCH " : "",
                                          bull_sweep ? "LiqSweep " : "",
                                          has_bull_fvg ? "FVG" : "");
         out.invalidation  = StringFormat("Close below %.5f (swing/sweep low)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
         return out.is_valid;
      }

      // Bearish structure events:
      const bool bear_bos   = (m_rates[1].close < last_swing_low && m_rates[2].close >= last_swing_low);
      const bool bear_sweep = (m_rates[1].high > last_swing_high && m_rates[1].close < last_swing_high && m_rates[1].close < m_rates[1].open);

      int bear_events = 0;
      if(bear_bos)     bear_events++;
      if(bear_sweep)   bear_events++;
      if(has_bear_fvg) bear_events++;

      if(bear_events >= 2 && (bear_bos || bear_sweep) && !(mtf.d1.bias == DIR_BUY && mtf.h4.bias == DIR_BUY))
      {
         const double entry = bid;
         const double sl_ref = bear_sweep ? (m_rates[1].high + 0.25 * atr) : (last_swing_high + 0.25 * atr);
         const double sl     = NormalizeDouble(MathMin(entry + 2.0 * atr, MathMax(entry + 1.0 * atr, sl_ref)), spec.digits);
         const double risk   = sl - entry;
         if(risk <= spec.point)
            return Reject("RISK_TOO_SMALL");

         const double tp_dist = MathMax(min_r * risk, profile.default_tp_atr_mult * atr);
         if(spread_pts > 0.0 && (tp_dist / spec.point) < 3.0 * spread_pts)
            return Reject("TP_BELOW_3X_SPREAD");
         const double tp = NormalizeDouble(entry - tp_dist, spec.digits);

         out.direction     = DIR_SELL;
         out.strategy_name = "STRUCTURE_SMC";
         out.entry_price   = NormalizeDouble(entry, spec.digits);
         out.stop_loss     = sl;
         out.take_profit   = tp;
         out.expected_r    = (entry - tp) / risk;
         out.score         = 65.0 + (bear_events >= 3 ? 8.0 : 4.0) + (mtf.sell_aligned ? 6.0 : 0.0);
         out.rationale     = StringFormat("Bearish structure (%s%s%s)",
                                          bear_bos ? "BOS/CHoCH " : "",
                                          bear_sweep ? "LiqSweep " : "",
                                          has_bear_fvg ? "FVG" : "");
         out.invalidation  = StringFormat("Close above %.5f (swing/sweep high)", sl);
         out.bar_time      = m_rates[1].time;
         out.is_valid      = (out.expected_r >= min_r);
         if(!out.is_valid) m_last_reject_reason = "EXP_R_LOW";
         return out.is_valid;
      }

      return Reject("NO_STRUCTURE_SETUP");
   }
};
//=== END BUNDLED: Include/Strategy/Structure.mqh ===

//=== BEGIN BUNDLED: Include/Strategy/Signal.mqh ===
//+------------------------------------------------------------------+
//|                                                       Signal.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Signal Coordinator (Regime + MTF + Strategies + AI)      |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| CSignalCoordinator                                               |
//+------------------------------------------------------------------+
class CSignalCoordinator
{
private:
   CRegimeEngine          m_regime_engine;
   CMTFAnalyzer           m_mtf_analyzer;
   CTrendStrategy         m_trend;
   CMeanReversionStrategy m_mean_rev;
   CBreakoutStrategy      m_breakout;
   CStructureStrategy     m_structure;

   RegimeSnapshot         m_last_regime;
   MTFContext             m_last_mtf;
   bool                   m_initialized;

   void ConsiderCandidate(StrategyCandidate &cand,
                          const double weight,
                          const SymbolSpecInfo &spec,
                          const AssetProfileConfig &profile,
                          const double spread_points,
                          StrategyCandidate &best_buy,
                          double &best_buy_rank,
                          StrategyCandidate &best_sell,
                          double &best_sell_rank,
                          int &buy_count,
                          int &sell_count)
   {
      if(!cand.is_valid || cand.direction == DIR_NONE || weight <= 0.0)
         return;

      const double min_r = (cand.strategy_name == "MEAN_REVERSION")
                           ? 1.25
                           : MathMax(1.8, profile.min_expected_r);
      if(cand.expected_r < min_r)
         return;

      if(spread_points > 0.0 && spec.point > 0.0)
      {
         const double tp_dist_points = MathAbs(cand.take_profit - cand.entry_price) / spec.point;
         if(tp_dist_points < 3.0 * spread_points)
            return;
      }

      // Use profile weight for ranking/tie-breaking and gentle score bias without locking out valid setups
      const double weight_bias = MathMax(-4.0, MathMin(6.0, (weight - 1.0) * 12.0));
      cand.score = MathMax(0.0, MathMin(100.0, cand.score + weight_bias));
      const double rank_score = cand.score * weight;

      if(cand.direction == DIR_BUY)
      {
         buy_count++;
         if(!best_buy.is_valid || rank_score > best_buy_rank)
         {
            best_buy      = cand;
            best_buy_rank = rank_score;
         }
      }
      else if(cand.direction == DIR_SELL)
      {
         sell_count++;
         if(!best_sell.is_valid || rank_score > best_sell_rank)
         {
            best_sell      = cand;
            best_sell_rank = rank_score;
         }
      }
   }

public:
   CSignalCoordinator()
   {
      m_initialized = false;
      m_last_regime.Reset();
      m_last_mtf.Reset();
   }

   ~CSignalCoordinator()
   {
      Deinit();
   }

   bool Init(const ENUM_TIMEFRAMES regime_tf = PERIOD_H1,
             const ENUM_TIMEFRAMES entry_tf = PERIOD_M15,
             const int persistence_bars = 2)
   {
      Deinit();

      if(!m_regime_engine.Init(regime_tf, persistence_bars) ||
         !m_mtf_analyzer.Init() ||
         !m_trend.Init(entry_tf) ||
         !m_mean_rev.Init(entry_tf) ||
         !m_breakout.Init(entry_tf) ||
         !m_structure.Init(entry_tf))
      {
         Deinit();
         return false;
      }

      m_initialized = true;
      return true;
   }

   void Deinit()
   {
      m_regime_engine.Deinit();
      m_mtf_analyzer.Deinit();
      m_trend.Deinit();
      m_mean_rev.Deinit();
      m_breakout.Deinit();
      m_structure.Deinit();
      m_initialized = false;
   }

   bool Evaluate(const SymbolSpecInfo &spec,
                 const AssetProfileConfig &profile,
                 const AIStatusInfo &ai,
                 const double bid,
                 const double ask,
                 const double spread_points,
                 SignalStruct &out_signal)
   {
      out_signal.Reset();
      out_signal.generated_at = TimeCurrent();

      if(!m_initialized)
      {
         out_signal.rationale = "BLOCKED: SignalCoordinator not initialized";
         return false;
      }

      const bool regime_ok = m_regime_engine.Evaluate(spec, profile, ai, spread_points, m_last_regime);
      const bool mtf_ok    = m_mtf_analyzer.Evaluate(m_last_mtf);

      out_signal.regime = m_last_regime.regime;

      if(!spec.is_valid || bid <= 0.0 || ask <= 0.0)
      {
         out_signal.rationale = "BLOCKED: Invalid symbol spec or quote";
         return false;
      }

      if(!regime_ok || !m_last_regime.data_ready)
      {
         out_signal.rationale = "BLOCKED: Insufficient history for RegimeEngine";
         return false;
      }

      if(m_last_regime.regime == REGIME_ABNORMAL || m_last_regime.is_abnormal)
      {
         out_signal.rationale = "BLOCKED: ABNORMAL regime (" + m_last_regime.abnormal_reason + ")";
         return false;
      }

      if(!mtf_ok || m_last_mtf.blocks_signals)
      {
         out_signal.rationale = "BLOCKED: Missing MTF history (" + m_last_mtf.missing_tfs + ")";
         return false;
      }

      StrategyCandidate c_trend, c_mr, c_brk, c_str;
      c_trend.Reset();
      c_mr.Reset();
      c_brk.Reset();
      c_str.Reset();

      if(profile.weight_trend > 0.0)
         m_trend.Evaluate(spec, profile, m_last_regime, m_last_mtf, bid, ask, c_trend);
      if(profile.weight_mr > 0.0)
         m_mean_rev.Evaluate(spec, profile, m_last_regime, m_last_mtf, bid, ask, c_mr);
      if(profile.weight_breakout > 0.0)
         m_breakout.Evaluate(spec, profile, m_last_regime, m_last_mtf, bid, ask, c_brk);
      if(profile.weight_structure > 0.0)
         m_structure.Evaluate(spec, profile, m_last_regime, m_last_mtf, bid, ask, c_str);

      StrategyCandidate best_buy, best_sell;
      best_buy.Reset();
      best_sell.Reset();
      double best_buy_rank = 0.0, best_sell_rank = 0.0;
      int buy_count = 0, sell_count = 0;

      ConsiderCandidate(c_trend, profile.weight_trend,     spec, profile, spread_points, best_buy, best_buy_rank, best_sell, best_sell_rank, buy_count, sell_count);
      ConsiderCandidate(c_mr,    profile.weight_mr,        spec, profile, spread_points, best_buy, best_buy_rank, best_sell, best_sell_rank, buy_count, sell_count);
      ConsiderCandidate(c_brk,   profile.weight_breakout,  spec, profile, spread_points, best_buy, best_buy_rank, best_sell, best_sell_rank, buy_count, sell_count);
      ConsiderCandidate(c_str,   profile.weight_structure, spec, profile, spread_points, best_buy, best_buy_rank, best_sell, best_sell_rank, buy_count, sell_count);

      if(buy_count == 0 && sell_count == 0)
      {
         out_signal.rationale = StringFormat("NO_SETUP in %s (MTF=%s | T:%s MR:%s B:%s S:%s)",
                                             RegimeToString(m_last_regime.regime),
                                             m_last_mtf.bias_label,
                                             m_trend.GetLastRejectReason(),
                                             m_mean_rev.GetLastRejectReason(),
                                             m_breakout.GetLastRejectReason(),
                                             m_structure.GetLastRejectReason());
         return false;
      }

      StrategyCandidate chosen;
      chosen.Reset();

      // Exempt MeanReversion range-fade from triggering a directional conflict penalty against Breakout/Structure
      const bool dir_buy  = (c_trend.is_valid && c_trend.direction == DIR_BUY)  ||
                            (c_brk.is_valid   && c_brk.direction   == DIR_BUY)  ||
                            (c_str.is_valid   && c_str.direction   == DIR_BUY);
      const bool dir_sell = (c_trend.is_valid && c_trend.direction == DIR_SELL) ||
                            (c_brk.is_valid   && c_brk.direction   == DIR_SELL) ||
                            (c_str.is_valid   && c_str.direction   == DIR_SELL);
      const bool has_conflict = (dir_buy && dir_sell);

      if(buy_count > 0 && sell_count == 0)
         chosen = best_buy;
      else if(sell_count > 0 && buy_count == 0)
         chosen = best_sell;
      else
         chosen = (best_buy_rank >= best_sell_rank) ? best_buy : best_sell;

      double conf = chosen.score;

      // Confluence bonus only from distinct strategy families
      const int same_dir_count = (chosen.direction == DIR_BUY) ? buy_count : sell_count;
      if(same_dir_count >= 2)
         conf += 5.0;

      // Conflict penalty if opposing strategy families disagree
      if(has_conflict)
         conf -= 12.0;

      // Advisory AI adjustment (never overrides hard blocks or RiskGate).
      // Uses calibrated probabilities and only acts when the AI call is decisive
      // (top-1 vs top-2 gap >= OB_AI_MIN_EDGE_MARGIN); ambiguous AI output is ignored.
      const bool has_direction = (chosen.direction == DIR_BUY || chosen.direction == DIR_SELL);
      if(ai.status == STATUS_ACTIVE && has_direction && ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN)
      {
         const bool buy_setup   = (chosen.direction == DIR_BUY);
         const double ai_agree  = buy_setup ? ai.prob_buy  : ai.prob_sell;
         const double ai_oppose = buy_setup ? ai.prob_sell : ai.prob_buy;

         if(ai_agree >= OB_AI_AGREE_PROB_MIN && ai_agree > ai_oppose)
            conf += MathMin(8.0, (ai_agree - OB_AI_AGREE_PROB_MIN) * 20.0);
         else if(ai_oppose >= OB_AI_OPPOSE_PROB_MIN && ai_oppose > ai_agree)
            conf -= 10.0;
      }

      conf = MathMax(0.0, MathMin(100.0, conf));
      const ENUM_CONFIDENCE_BAND band = ConfidenceToBand(conf);

      out_signal.strategy_name   = chosen.strategy_name;
      out_signal.rationale       = chosen.rationale;
      out_signal.invalidation    = chosen.invalidation;
      out_signal.entry_price     = chosen.entry_price;
      out_signal.stop_loss       = chosen.stop_loss;
      out_signal.take_profit     = chosen.take_profit;
      out_signal.expected_r      = chosen.expected_r;
      out_signal.confidence      = conf;
      out_signal.confidence_band = band;
      out_signal.regime          = m_last_regime.regime;
      out_signal.mtf_aligned     = (chosen.direction == DIR_BUY) ? m_last_mtf.buy_aligned : m_last_mtf.sell_aligned;
      out_signal.bar_time        = chosen.bar_time;

      // Confidence bands (<55 HOLD, 55-65 observe, 65-75 RiskGate candidate, >75 higher-confidence candidate)
      if(band == CONF_HOLD)
      {
         out_signal.direction = DIR_NONE;
         out_signal.is_valid  = false;
         out_signal.rationale = StringFormat("HOLD (conf=%.1f < 55): %s", conf, chosen.rationale);
         return false;
      }

      if(band == CONF_OBSERVE)
      {
         out_signal.direction = chosen.direction;
         out_signal.is_valid  = false; // Observe only, not a RiskGate entry candidate
         out_signal.rationale = StringFormat("OBSERVE (conf=%.1f): %s", conf, chosen.rationale);
         return false;
      }

      out_signal.direction = chosen.direction;
      out_signal.is_valid  = true; // CONF_CANDIDATE (65-75) or CONF_HIGH (>75)
      return true;
   }

   int              GetHandleCount()  const
   {
      return m_regime_engine.GetHandleCount() + m_mtf_analyzer.GetHandleCount() +
             m_trend.GetHandleCount() + m_mean_rev.GetHandleCount() +
             m_breakout.GetHandleCount() + m_structure.GetHandleCount();
   }
   RegimeSnapshot   GetLastRegime()   const { return m_last_regime; }
   MTFContext       GetLastMTF()      const { return m_last_mtf; }
   ENUM_REGIME_TYPE GetRegimeType()   const { return m_last_regime.regime; }
   double           GetATRPoints()    const { return m_last_regime.atr_points; }
   string           GetMTFBiasLabel() const { return m_last_mtf.bias_label; }
};
//=== END BUNDLED: Include/Strategy/Signal.mqh ===

//=== BEGIN BUNDLED: Include/Risk/Margin.mqh ===
//+------------------------------------------------------------------+
//|                                                       Margin.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Pre-Order Margin Check & Post-Fill Margin Verification    |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Margin Evaluation Result                                         |
//+------------------------------------------------------------------+
struct MarginCheckResult
{
   bool   passed;
   double required_margin;
   double free_margin_before;
   double free_margin_after;
   double margin_level_before;
   double margin_level_after;
   bool   margin_breach;
   string reason;

   void Reset()
   {
      passed              = false;
      required_margin     = 0.0;
      free_margin_before  = 0.0;
      free_margin_after   = 0.0;
      margin_level_before = 0.0;
      margin_level_after  = 0.0;
      margin_breach       = false;
      reason              = "NOT_CHECKED";
   }
};

//+------------------------------------------------------------------+
//| CMarginManager: Deterministic Account Margin Guard               |
//+------------------------------------------------------------------+
class CMarginManager
{
private:
   double m_min_margin_level_pct;   // Minimum post-trade margin level (e.g. 200%)
   double m_breach_margin_level_pct;// Safe Mode breach threshold (e.g. 120%)
   double m_free_margin_buffer_pct; // Required free margin safety buffer (e.g. 10%)

public:
   CMarginManager()
   {
      m_min_margin_level_pct    = 200.0;
      m_breach_margin_level_pct = 120.0;
      m_free_margin_buffer_pct  = 0.10;
   }

   void Configure(const double min_margin_level_pct,
                  const double breach_margin_level_pct,
                  const double free_margin_buffer_pct)
   {
      m_min_margin_level_pct    = MathMax(100.0, min_margin_level_pct);
      m_breach_margin_level_pct = MathMax(50.0, MathMin(m_min_margin_level_pct, breach_margin_level_pct));
      m_free_margin_buffer_pct  = MathMax(0.0, MathMin(0.50, free_margin_buffer_pct));
   }

   double GetMinMarginLevelPct() const    { return m_min_margin_level_pct; }
   double GetBreachMarginLevelPct() const { return m_breach_margin_level_pct; }

   //--- Pre-trade margin check using OrderCalcMargin()
   bool CheckPreOrder(const ENUM_SIGNAL_DIRECTION direction,
                      const double volume,
                      const double price,
                      MarginCheckResult &out) const
   {
      out.Reset();

      if(direction == DIR_NONE || volume <= 0.0 || price <= 0.0 || !MathIsValidNumber(price))
      {
         out.reason = "INVALID_MARGIN_INPUT";
         return false;
      }

      const ENUM_ORDER_TYPE order_type = (direction == DIR_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double req_margin = 0.0;
      ResetLastError();
      if(!OrderCalcMargin(order_type, _Symbol, volume, price, req_margin))
      {
         out.reason = StringFormat("ORDER_CALC_MARGIN_FAIL(%d)", GetLastError());
         return false;
      }

      if(!MathIsValidNumber(req_margin) || req_margin < 0.0)
      {
         out.reason = "INVALID_CALC_MARGIN";
         return false;
      }

      const double equity       = AccountInfoDouble(ACCOUNT_EQUITY);
      const double used_margin  = AccountInfoDouble(ACCOUNT_MARGIN);
      const double free_margin  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      const double margin_level = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);

      out.required_margin     = req_margin;
      out.free_margin_before  = free_margin;
      out.margin_level_before = margin_level;

      // Check if existing account is already in breach
      if(used_margin > 0.0 && margin_level > 0.0 && margin_level < m_breach_margin_level_pct)
      {
         out.margin_breach = true;
         out.reason = StringFormat("EXISTING_MARGIN_BREACH(%.1f%%<%.1f%%)", margin_level, m_breach_margin_level_pct);
         return false;
      }

      const double new_used_margin = used_margin + req_margin;
      const double new_free_margin = free_margin - req_margin;
      out.free_margin_after = new_free_margin;

      if(new_used_margin > 0.0)
         out.margin_level_after = (equity / new_used_margin) * 100.0;
      else
         out.margin_level_after = 0.0;

      // Enforce free margin + safety buffer
      const double min_required_free = equity * m_free_margin_buffer_pct;
      if(new_free_margin < min_required_free || new_free_margin <= 0.0)
      {
         out.reason = StringFormat("INSUFFICIENT_FREE_MARGIN(after=%.2f,buf=%.2f)",
                                   new_free_margin, min_required_free);
         return false;
      }

      if(new_used_margin > 0.0 && out.margin_level_after < m_min_margin_level_pct)
      {
         out.reason = StringFormat("MARGIN_LEVEL_TOO_LOW(after=%.1f%%<%.1f%%)",
                                   out.margin_level_after, m_min_margin_level_pct);
         return false;
      }

      out.passed = true;
      out.reason = "MARGIN_OK";
      return true;
   }

   //--- Post-fill margin verification
   bool VerifyPostFill(MarginCheckResult &out) const
   {
      out.Reset();
      const double equity       = AccountInfoDouble(ACCOUNT_EQUITY);
      const double used_margin  = AccountInfoDouble(ACCOUNT_MARGIN);
      const double free_margin  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      const double margin_level = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);

      out.free_margin_after  = free_margin;
      out.margin_level_after = margin_level;

      if(free_margin < 0.0 || equity <= 0.0)
      {
         out.margin_breach = true;
         out.reason = StringFormat("POST_FILL_FREE_MARGIN_NEGATIVE(%.2f)", free_margin);
         return false;
      }

      if(used_margin > 0.0 && margin_level > 0.0 && margin_level < m_breach_margin_level_pct)
      {
         out.margin_breach = true;
         out.reason = StringFormat("POST_FILL_MARGIN_BREACH(%.1f%%<%.1f%%)",
                                   margin_level, m_breach_margin_level_pct);
         return false;
      }

      out.passed = true;
      out.reason = "POST_FILL_MARGIN_OK";
      return true;
   }

   //--- Standalone account margin health check for Safe Mode
   bool IsAccountMarginBreached(string &out_reason) const
   {
      const double equity       = AccountInfoDouble(ACCOUNT_EQUITY);
      const double used_margin  = AccountInfoDouble(ACCOUNT_MARGIN);
      const double free_margin  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      const double margin_level = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);

      if(equity <= 0.0)
      {
         out_reason = "EQUITY_NON_POSITIVE";
         return true;
      }
      if(free_margin < 0.0)
      {
         out_reason = StringFormat("NEGATIVE_FREE_MARGIN(%.2f)", free_margin);
         return true;
      }
      if(used_margin > 0.0 && margin_level > 0.0 && margin_level < m_breach_margin_level_pct)
      {
         out_reason = StringFormat("MARGIN_LEVEL_BREACH(%.1f%%<%.1f%%)",
                                   margin_level, m_breach_margin_level_pct);
         return true;
      }
      out_reason = "OK";
      return false;
   }
};
//=== END BUNDLED: Include/Risk/Margin.mqh ===

//=== BEGIN BUNDLED: Include/Risk/Exposure.mqh ===
//+------------------------------------------------------------------+
//|                                                     Exposure.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Account-Currency Exposure & Position Cap Enforcement     |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Exposure Snapshot for _Symbol + Magic                            |
//+------------------------------------------------------------------+
struct ExposureSnapshot
{
   int    open_positions;
   double buy_volume;
   double sell_volume;
   double gross_volume;
   double net_volume;
   double open_risk_money;
   double open_risk_pct;
   double max_allowed_gross_vol;
   double max_allowed_net_vol;
   int    max_allowed_positions;

   void Reset()
   {
      open_positions        = 0;
      buy_volume            = 0.0;
      sell_volume           = 0.0;
      gross_volume          = 0.0;
      net_volume            = 0.0;
      open_risk_money       = 0.0;
      open_risk_pct         = 0.0;
      max_allowed_gross_vol = 0.0;
      max_allowed_net_vol   = 0.0;
      max_allowed_positions = 0;
   }
};

//+------------------------------------------------------------------+
//| Account-Wide Exposure Snapshot (All Symbols & Magics)            |
//+------------------------------------------------------------------+
struct AccountExposureSnapshot
{
   int    total_positions;
   int    correlated_positions;
   double total_gross_volume;
   double total_open_risk_money;
   double total_open_risk_pct;

   void Reset()
   {
      total_positions       = 0;
      correlated_positions  = 0;
      total_gross_volume    = 0.0;
      total_open_risk_money = 0.0;
      total_open_risk_pct   = 0.0;
   }
};

//+------------------------------------------------------------------+
//| CExposureManager: Tracks & Bounds Symbol+Magic & Account Exposure|
//+------------------------------------------------------------------+
class CExposureManager
{
private:
   int    m_max_positions;
   double m_max_gross_volume;
   double m_max_net_volume;
   double m_max_open_risk_pct;

   int    m_acct_max_positions;
   double m_acct_max_open_risk_pct;
   int    m_acct_max_corr_positions;

   static string ExtractBaseCurrency(const string sym)
   {
      if(StringLen(sym) >= 6)
         return StringSubstr(sym, 0, 3);
      return sym;
   }

   static string ExtractQuoteCurrency(const string sym)
   {
      if(StringLen(sym) >= 6)
         return StringSubstr(sym, 3, 3);
      return "";
   }

   static bool SymbolsShareCurrency(const string sym_a, const string sym_b)
   {
      if(sym_a == sym_b)
         return true;
      const string ba = ExtractBaseCurrency(sym_a);
      const string qa = ExtractQuoteCurrency(sym_a);
      const string bb = ExtractBaseCurrency(sym_b);
      const string qb = ExtractQuoteCurrency(sym_b);
      if(ba != "" && (ba == bb || ba == qb))
         return true;
      if(qa != "" && (qa == bb || qa == qb))
         return true;
      return false;
   }

public:
   CExposureManager()
   {
      m_max_positions           = 6;
      m_max_gross_volume        = 5.0;
      m_max_net_volume          = 3.0;
      m_max_open_risk_pct       = 5.0;
      m_acct_max_positions      = 12;
      m_acct_max_open_risk_pct  = 10.0;
      m_acct_max_corr_positions = 4;
   }

   void Configure(const int max_positions,
                  const double max_gross_volume,
                  const double max_net_volume,
                  const double max_open_risk_pct)
   {
      m_max_positions     = MathMax(1, max_positions);
      m_max_gross_volume  = MathMax(0.01, max_gross_volume);
      m_max_net_volume    = MathMax(0.01, max_net_volume);
      m_max_open_risk_pct = MathMax(0.10, max_open_risk_pct);
   }

   void ConfigureAccount(const int acct_max_positions,
                         const double acct_max_open_risk_pct,
                         const int acct_max_corr_positions)
   {
      m_acct_max_positions      = MathMax(1, acct_max_positions);
      m_acct_max_open_risk_pct  = MathMax(0.10, acct_max_open_risk_pct);
      m_acct_max_corr_positions = MathMax(1, acct_max_corr_positions);
   }

   void ScanAccountExposure(const double equity, AccountExposureSnapshot &out) const
   {
      out.Reset();
      const int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;

         const string sym   = PositionGetString(POSITION_SYMBOL);
         const double vol   = PositionGetDouble(POSITION_VOLUME);
         const double openp = PositionGetDouble(POSITION_PRICE_OPEN);
         const double sl    = PositionGetDouble(POSITION_SL);
         const ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);

         out.total_positions++;
         out.total_gross_volume += vol;
         if(SymbolsShareCurrency(_Symbol, sym))
            out.correlated_positions++;

         double pos_risk = 0.0;
         if(sl > 0.0 && vol > 0.0 && openp > 0.0)
         {
            const ENUM_ORDER_TYPE ot = (ptype == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
            double pnl = 0.0;
            if(OrderCalcProfit(ot, sym, vol, openp, sl, pnl) && MathIsValidNumber(pnl) && pnl < 0.0)
               pos_risk = MathAbs(pnl);
         }
         else if(vol > 0.0 && openp > 0.0)
         {
            // Conservative fallback for un-SL'd positions: 2% of notional/margin
            double margin_req = 0.0;
            const ENUM_ORDER_TYPE ot = (ptype == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
            if(OrderCalcMargin(ot, sym, vol, openp, margin_req) && MathIsValidNumber(margin_req) && margin_req > 0.0)
               pos_risk = margin_req * 0.25;
         }
         out.total_open_risk_money += pos_risk;
      }
      if(equity > 0.0)
         out.total_open_risk_pct = (out.total_open_risk_money / equity) * 100.0;
   }

   void BuildSnapshot(const PositionSummary &pos,
                      const double equity,
                      ExposureSnapshot &out) const
   {
      out.Reset();
      out.open_positions        = pos.total_count;
      out.buy_volume            = pos.buy_volume;
      out.sell_volume           = pos.sell_volume;
      out.gross_volume          = pos.buy_volume + pos.sell_volume;
      out.net_volume            = pos.net_volume;
      out.open_risk_money       = pos.open_risk_money;
      out.open_risk_pct         = (equity > 0.0) ? (pos.open_risk_money / equity) * 100.0 : 0.0;
      out.max_allowed_gross_vol = m_max_gross_volume;
      out.max_allowed_net_vol   = m_max_net_volume;
      out.max_allowed_positions = m_max_positions;
   }

   //--- Check if adding volume in direction stays within deterministic caps
   bool CheckNewExposure(const PositionSummary &pos,
                         const ENUM_SIGNAL_DIRECTION direction,
                         const double add_volume,
                         const double add_risk_money,
                         const double equity,
                         const SymbolSpecInfo &spec,
                         string &out_reason) const
   {
      if(direction == DIR_NONE || add_volume <= 0.0)
      {
         out_reason = "INVALID_EXPOSURE_REQUEST";
         return false;
      }

      if(pos.total_count + 1 > m_max_positions)
      {
         out_reason = StringFormat("MAX_POSITIONS_REACHED(%d/%d)", pos.total_count, m_max_positions);
         return false;
      }

      const double new_gross = pos.buy_volume + pos.sell_volume + add_volume;
      const double eff_max_gross = (spec.volume_max > 0.0) ? MathMin(m_max_gross_volume, spec.volume_max * m_max_positions) : m_max_gross_volume;
      if(new_gross > eff_max_gross + 1e-8)
      {
         out_reason = StringFormat("MAX_GROSS_VOLUME_EXCEEDED(%.2f>%.2f)", new_gross, eff_max_gross);
         return false;
      }

      const double signed_add = (direction == DIR_BUY) ? add_volume : -add_volume;
      const double new_net_abs = MathAbs(pos.net_volume + signed_add);
      if(new_net_abs > m_max_net_volume + 1e-8)
      {
         out_reason = StringFormat("MAX_NET_VOLUME_EXCEEDED(%.2f>%.2f)", new_net_abs, m_max_net_volume);
         return false;
      }

      if(equity > 0.0 && add_risk_money > 0.0)
      {
         const double total_risk_pct = ((pos.open_risk_money + add_risk_money) / equity) * 100.0;
         if(total_risk_pct > m_max_open_risk_pct + 1e-6)
         {
            out_reason = StringFormat("MAX_OPEN_RISK_EXCEEDED(%.2f%%>%.2f%%)",
                                      total_risk_pct, m_max_open_risk_pct);
            return false;
         }
      }

      // Account-wide exposure & correlation checks across all symbols/magics
      AccountExposureSnapshot acct;
      ScanAccountExposure(equity, acct);
      if(acct.total_positions + 1 > m_acct_max_positions)
      {
         out_reason = StringFormat("ACCT_MAX_POSITIONS(%d/%d)", acct.total_positions, m_acct_max_positions);
         return false;
      }
      if(acct.correlated_positions + 1 > m_acct_max_corr_positions)
      {
         out_reason = StringFormat("CORRELATED_EXPOSURE_CAP(%d/%d)", acct.correlated_positions, m_acct_max_corr_positions);
         return false;
      }
      if(equity > 0.0 && add_risk_money > 0.0)
      {
         const double acct_risk_pct = ((acct.total_open_risk_money + add_risk_money) / equity) * 100.0;
         if(acct_risk_pct > m_acct_max_open_risk_pct + 1e-6)
         {
            out_reason = StringFormat("ACCT_MAX_OPEN_RISK(%.2f%%>%.2f%%)",
                                      acct_risk_pct, m_acct_max_open_risk_pct);
            return false;
         }
      }

      out_reason = "EXPOSURE_OK";
      return true;
   }

   //--- Calculate monetary risk in account currency via OrderCalcProfit()
   static bool CalcMonetaryRisk(const ENUM_SIGNAL_DIRECTION direction,
                                const double volume,
                                const double entry_price,
                                const double stop_loss,
                                double &out_risk_money)
   {
      out_risk_money = 0.0;
      if(direction == DIR_NONE || volume <= 0.0 || entry_price <= 0.0 || stop_loss <= 0.0)
         return false;

      if(direction == DIR_BUY && stop_loss >= entry_price)
         return false;
      if(direction == DIR_SELL && stop_loss <= entry_price)
         return false;

      const ENUM_ORDER_TYPE order_type = (direction == DIR_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double profit = 0.0;
      ResetLastError();
      if(!OrderCalcProfit(order_type, _Symbol, volume, entry_price, stop_loss, profit))
         return false;

      if(!MathIsValidNumber(profit))
         return false;

      out_risk_money = MathAbs(profit);
      return (out_risk_money > 0.0);
   }
};
//=== END BUNDLED: Include/Risk/Exposure.mqh ===

//=== BEGIN BUNDLED: Include/Risk/Drawdown.mqh ===
//+------------------------------------------------------------------+
//|                                                     Drawdown.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|     Daily Equity DD, Account Peak-to-Trough DD, & Basket DD      |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Drawdown State Snapshot                                          |
//+------------------------------------------------------------------+
struct DrawdownState
{
   double       daily_start_equity;
   double       daily_peak_equity;
   double       account_peak_equity;
   double       daily_dd_pct;
   double       total_dd_pct;
   double       basket_dd_pct;
   ENUM_DD_BAND band;
   int          last_server_day_key;   // YYYYMMDD
   datetime     last_reset_time;
   bool         emergency_triggered;

   void Reset()
   {
      daily_start_equity  = 0.0;
      daily_peak_equity   = 0.0;
      account_peak_equity = 0.0;
      daily_dd_pct        = 0.0;
      total_dd_pct        = 0.0;
      basket_dd_pct       = 0.0;
      band                = DD_NORMAL;
      last_server_day_key = 0;
      last_reset_time     = 0;
      emergency_triggered = false;
   }
};

//+------------------------------------------------------------------+
//| CDrawdownControl: Deterministic Multi-Tier Drawdown Monitor      |
//+------------------------------------------------------------------+
class CDrawdownControl
{
private:
   DrawdownState m_state;
   double        m_max_daily_dd_pct;
   double        m_max_total_dd_pct;
   double        m_max_basket_dd_pct;

   static int ComputeServerDayKey(const datetime server_time)
   {
      MqlDateTime dt;
      TimeToStruct(server_time, dt);
      return (dt.year * 10000) + (dt.mon * 100) + dt.day;
   }

public:
   CDrawdownControl()
   {
      m_state.Reset();
      m_max_daily_dd_pct  = 3.0;
      m_max_total_dd_pct  = 8.0;
      m_max_basket_dd_pct = 4.0;
   }

   void Init(const double max_daily_dd_pct,
             const double max_total_dd_pct,
             const double max_basket_dd_pct,
             const double initial_equity = 0.0)
   {
      m_max_daily_dd_pct  = MathMax(0.25, max_daily_dd_pct);
      m_max_total_dd_pct  = MathMax(0.50, max_total_dd_pct);
      m_max_basket_dd_pct = MathMax(0.25, max_basket_dd_pct);

      double eq = (initial_equity > 0.0) ? initial_equity : AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq <= 0.0)
         eq = AccountInfoDouble(ACCOUNT_BALANCE);

      m_state.Reset();
      m_state.daily_start_equity  = eq;
      m_state.daily_peak_equity   = eq;
      m_state.account_peak_equity = eq;
      m_state.last_server_day_key = ComputeServerDayKey(TimeTradeServer());
      m_state.last_reset_time     = TimeTradeServer();
   }

   void RestorePersisted(const double daily_start_eq,
                         const double daily_peak_eq,
                         const double acct_peak_eq,
                         const int server_day_key,
                         const bool emergency_triggered)
   {
      const double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      const datetime now = TimeTradeServer();
      const int today = ComputeServerDayKey(now);

      if(acct_peak_eq > 0.0)
         m_state.account_peak_equity = MathMax(m_state.account_peak_equity, acct_peak_eq);

      if(server_day_key == today && daily_start_eq > 0.0)
      {
         m_state.daily_start_equity  = daily_start_eq;
         m_state.daily_peak_equity   = MathMax(daily_peak_eq, MathMax(daily_start_eq, eq));
         m_state.last_server_day_key = today;
      }

      if(emergency_triggered)
      {
         m_state.emergency_triggered = true;
         m_state.band                = DD_EMERGENCY;
      }

      BasketSummary empty_basket;
      empty_basket.Reset();
      Update(empty_basket, now);
   }

   void ConfigureLimits(const double max_daily_dd_pct,
                        const double max_total_dd_pct,
                        const double max_basket_dd_pct)
   {
      m_max_daily_dd_pct  = MathMax(0.25, max_daily_dd_pct);
      m_max_total_dd_pct  = MathMax(0.50, max_total_dd_pct);
      m_max_basket_dd_pct = MathMax(0.25, max_basket_dd_pct);
   }

   void ResetDailyStats()
   {
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq <= 0.0)
         eq = AccountInfoDouble(ACCOUNT_BALANCE);

      m_state.daily_start_equity  = eq;
      m_state.daily_peak_equity   = eq;
      m_state.daily_dd_pct        = 0.0;
      m_state.last_server_day_key = ComputeServerDayKey(TimeTradeServer());
      m_state.last_reset_time     = TimeTradeServer();
   }

   void ClearEmergency()
   {
      m_state.emergency_triggered = false;
   }

   void Update(const BasketSummary &basket, const datetime server_time)
   {
      const double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq <= 0.0)
         return;

      // Initialize peaks if zero
      if(m_state.daily_start_equity <= 0.0)
         m_state.daily_start_equity = eq;
      if(m_state.daily_peak_equity <= 0.0)
         m_state.daily_peak_equity = eq;
      if(m_state.account_peak_equity <= 0.0)
         m_state.account_peak_equity = eq;

      // Server-day rollover check
      const int day_key = ComputeServerDayKey(server_time > 0 ? server_time : TimeTradeServer());
      if(m_state.last_server_day_key != 0 && day_key != m_state.last_server_day_key)
      {
         m_state.daily_start_equity  = eq;
         m_state.daily_peak_equity   = eq;
         m_state.daily_dd_pct        = 0.0;
         m_state.last_server_day_key = day_key;
         m_state.last_reset_time     = server_time;
      }
      else if(m_state.last_server_day_key == 0)
      {
         m_state.last_server_day_key = day_key;
      }

      // Update peaks
      if(eq > m_state.daily_peak_equity)
         m_state.daily_peak_equity = eq;
      if(eq > m_state.account_peak_equity)
         m_state.account_peak_equity = eq;

      // Compute Daily Equity DD (from daily peak/start, whichever is higher)
      const double daily_ref = MathMax(m_state.daily_start_equity, m_state.daily_peak_equity);
      if(daily_ref > 0.0 && eq < daily_ref)
         m_state.daily_dd_pct = ((daily_ref - eq) / daily_ref) * 100.0;
      else
         m_state.daily_dd_pct = 0.0;

      // Compute Account Peak-to-Trough DD
      if(m_state.account_peak_equity > 0.0 && eq < m_state.account_peak_equity)
         m_state.total_dd_pct = ((m_state.account_peak_equity - eq) / m_state.account_peak_equity) * 100.0;
      else
         m_state.total_dd_pct = 0.0;

      // Basket DD (strictly _Symbol + Magic basket floating loss)
      m_state.basket_dd_pct = (basket.is_active && basket.basket_dd_pct > 0.0) ? basket.basket_dd_pct : 0.0;

      // Evaluate worst ratio against hard limits
      const double daily_ratio  = m_state.daily_dd_pct / m_max_daily_dd_pct;
      const double total_ratio  = m_state.total_dd_pct / m_max_total_dd_pct;
      const double basket_ratio = m_state.basket_dd_pct / m_max_basket_dd_pct;
      const double worst_ratio  = MathMax(daily_ratio, MathMax(total_ratio, basket_ratio));

      if(worst_ratio >= 1.0 || m_state.emergency_triggered)
      {
         m_state.band = DD_EMERGENCY;
         m_state.emergency_triggered = true;
      }
      else if(worst_ratio >= 0.75)
      {
         m_state.band = DD_CRITICAL;
      }
      else if(worst_ratio >= 0.50)
      {
         m_state.band = DD_DEFENSE;
      }
      else
      {
         m_state.band = DD_NORMAL;
      }
   }

   double GetRiskScaleFactor() const
   {
      switch(m_state.band)
      {
         case DD_NORMAL:    return 1.00;
         case DD_DEFENSE:   return 0.50;
         case DD_CRITICAL:  return 0.00;
         case DD_EMERGENCY: return 0.00;
         default:           return 0.00;
      }
   }

   DrawdownState GetState() const       { return m_state; }
   ENUM_DD_BAND  GetBand() const        { return m_state.band; }
   double        GetDailyDDPct() const  { return m_state.daily_dd_pct; }
   double        GetTotalDDPct() const  { return m_state.total_dd_pct; }
   double        GetBasketDDPct() const { return m_state.basket_dd_pct; }
   bool          IsEmergency() const    { return (m_state.band == DD_EMERGENCY || m_state.emergency_triggered); }
};
//=== END BUNDLED: Include/Risk/Drawdown.mqh ===

//=== BEGIN BUNDLED: Include/Risk/RiskGate.mqh ===
//+------------------------------------------------------------------+
//|                                                     RiskGate.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Deterministic Pre-Trade RiskGate (Independent of AI/UI)     |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Exposure Operation Type                                          |
//+------------------------------------------------------------------+
enum ENUM_EXPOSURE_OP
{
   EXP_OP_NEW_ENTRY = 0,
   EXP_OP_GRID_ADD,
   EXP_OP_HEDGE_ADD,
   EXP_OP_RISK_REDUCE
};

//+------------------------------------------------------------------+
//| CRiskGate: Hard Deterministic Gate Before Every Order Submission |
//+------------------------------------------------------------------+
class CRiskGate
{
private:
   static double NormalizeVolumeFloor(const double raw_vol, const SymbolSpecInfo &spec)
   {
      if(spec.volume_step <= 0.0 || spec.volume_min <= 0.0 || spec.volume_max <= 0.0)
         return 0.0;
      if(raw_vol < spec.volume_min)
         return 0.0;

      const double steps = MathFloor((raw_vol + 1e-12) / spec.volume_step);
      double vol = steps * spec.volume_step;
      if(vol > spec.volume_max)
         vol = spec.volume_max;

      const int vol_digits = (int)MathMax(0, MathCeil(-MathLog10(spec.volume_step) - 1e-9));
      vol = NormalizeDouble(vol, vol_digits);
      if(vol < spec.volume_min)
         return 0.0;
      return vol;
   }

   static bool Reject(RiskGateResult &out,
                      const ENUM_DD_BAND band,
                      const string code,
                      const string reason)
   {
      out.passed       = false;
      out.dd_band      = band;
      out.block_code   = code;
      out.reason       = reason;
      out.evaluated_at = TimeTradeServer();
      return false;
   }

public:
   //--- Resolve effective max spread without clamping AUTO_HIST by manual limit
   static double ResolveEffectiveMaxSpread(const SystemInputConfig &cfg,
                                           const AssetProfileConfig &profile)
   {
      if(cfg.spread_mode == SPREAD_MODE_AUTO_HIST &&
         profile.validated &&
         profile.max_spread_points > 0.0)
         return profile.max_spread_points;

      return cfg.max_spread_points;
   }

   //--- Deterministic evaluation for any exposure-changing operation
   static bool Evaluate(const ENUM_EXPOSURE_OP op,
                        const ENUM_SIGNAL_DIRECTION direction,
                        const double entry_price,
                        const double stop_loss,
                        const double requested_volume,
                        const SystemInputConfig &cfg,
                        const SymbolSpecInfo &spec,
                        const AssetProfileConfig &profile,
                        const AIStatusInfo &ai_status,
                        const PositionSummary &pos,
                        const CDrawdownControl &dd,
                        const CExposureManager &exposure,
                        const CMarginManager &margin,
                        const bool safe_mode,
                        const ENUM_SAFE_MODE_REASON safe_reason,
                        const bool magic_conflict,
                        const ENUM_REGIME_TYPE regime,
                        const double spread_points,
                        const int quote_age_sec,
                        RiskGateResult &out)
   {
      out.Reset();
      const ENUM_DD_BAND band = dd.GetBand();
      out.dd_band = band;

      // 1. Trading mode check: SCAN_ONLY never submits live/demo orders
      if(cfg.trading_mode == MODE_SCAN_ONLY)
         return Reject(out, band, "SCAN_ONLY", "Trading mode is SCAN_ONLY");

      // 2. Magic conflict check
      if(magic_conflict)
         return Reject(out, band, "MAGIC_CONFLICT", "Duplicate Magic Number conflict detected");

      // 3. Symbol spec validation
      if(!spec.is_valid || spec.symbol != _Symbol)
         return Reject(out, band, "MISSING_SPEC", "SymbolSpecInfo invalid or mismatched");

      if(spec.trade_mode != SYMBOL_TRADE_MODE_FULL)
         return Reject(out, band, "MARKET_CLOSED", "Symbol trade mode is not FULL");

      // 4. Quote freshness & price sanity
      if(quote_age_sec > cfg.max_quote_age_sec)
         return Reject(out, band, "STALE_QUOTE",
                       StringFormat("Quote age %ds > max %ds", quote_age_sec, cfg.max_quote_age_sec));

      if(entry_price <= 0.0 || !MathIsValidNumber(entry_price))
         return Reject(out, band, "INVALID_PRICE", "Entry price invalid");

      // 5. Risk reduction path is permitted even in Safe Mode (if volume & spec valid)
      if(op == EXP_OP_RISK_REDUCE)
      {
         const double norm_vol = NormalizeVolumeFloor(requested_volume, spec);
         if(norm_vol <= 0.0)
            return Reject(out, band, "INVALID_REDUCE_VOL", "Risk reduction volume below minimum");
         out.passed         = true;
         out.block_code     = "PASS_REDUCE";
         out.reason         = "Risk reduction permitted";
         out.allowed_volume = norm_vol;
         out.evaluated_at   = TimeTradeServer();
         return true;
      }

      // 6. Safe Mode blocks ALL new exposure (entry / grid / hedge)
      if(safe_mode)
         return Reject(out, band, "SAFE_MODE",
                       StringFormat("Safe Mode active: %s", SafeModeReasonToString(safe_reason)));

      // 7. Operation-specific enablement flags
      if(op == EXP_OP_NEW_ENTRY && !cfg.allow_new_entries)
         return Reject(out, band, "ENTRIES_DISABLED", "New entries disabled by config/UI");

      if(op == EXP_OP_GRID_ADD && !cfg.use_grid)
         return Reject(out, band, "GRID_DISABLED", "Grid recovery is OFF");

      if(op == EXP_OP_HEDGE_ADD)
      {
         if(!cfg.use_hedge)
            return Reject(out, band, "HEDGE_DISABLED", "Hedge recovery is OFF");
         if(spec.margin_mode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
            return Reject(out, band, "NETTING_ACCOUNT", "Hedge requires RETAIL_HEDGING mode");
      }

      // 8. Mandatory ONNX check (AI cannot override RiskGate, but missing required AI blocks entries)
      if(cfg.onnx_required && ai_status.status != STATUS_ACTIVE)
         return Reject(out, band, "ONNX_UNAVAILABLE",
                       StringFormat("Mandatory ONNX status=%s", StatusToString(ai_status.status)));

      // 9. Regime & Spread checks
      if(regime == REGIME_ABNORMAL)
         return Reject(out, band, "ABNORMAL_REGIME", "Market regime is ABNORMAL");

      const double eff_max_spread = ResolveEffectiveMaxSpread(cfg, profile);
      if(spread_points > eff_max_spread)
         return Reject(out, band, "ABNORMAL_SPREAD",
                       StringFormat("Spread %.1f > max %.1f", spread_points, eff_max_spread));

      // 10. Drawdown band checks
      if(band == DD_EMERGENCY)
         return Reject(out, band, "DD_EMERGENCY", "Drawdown band is EMERGENCY");

      if(band == DD_CRITICAL && (op == EXP_OP_NEW_ENTRY || op == EXP_OP_GRID_ADD))
         return Reject(out, band, "DD_CRITICAL", "Drawdown band is CRITICAL");

      if(band == DD_DEFENSE && op == EXP_OP_GRID_ADD)
         return Reject(out, band, "DD_DEFENSE_NO_GRID", "Grid blocked in DD_DEFENSE");

      // 11. Direction & SL validation
      if(direction == DIR_NONE)
         return Reject(out, band, "NO_DIRECTION", "Signal direction is NONE");

      const double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      if(equity <= 0.0)
         return Reject(out, band, "ZERO_EQUITY", "Account equity <= 0");

      double final_vol = 0.0;
      double risk_money = 0.0;

      if(op == EXP_OP_NEW_ENTRY && requested_volume <= 0.0)
      {
         // Deterministic monetary sizing via OrderCalcProfit(); never widen SL to fit min lot
         if(stop_loss <= 0.0 || !MathIsValidNumber(stop_loss))
            return Reject(out, band, "MISSING_SL", "New entry requires valid hard Stop Loss");

         const double min_stop_dist = spec.stops_level * spec.point;
         if(MathAbs(entry_price - stop_loss) <= min_stop_dist)
            return Reject(out, band, "INVALID_SL_DIST", "Stop Loss within broker stops_level");

         double risk_per_1lot = 0.0;
         if(!CExposureManager::CalcMonetaryRisk(direction, 1.0, entry_price, stop_loss, risk_per_1lot))
            return Reject(out, band, "RISK_CALC_FAIL", "OrderCalcProfit failed for SL distance");

         const double dd_scale   = dd.GetRiskScaleFactor();
         const double risk_budget = equity * (cfg.risk_per_trade_pct / 100.0) * dd_scale;
         if(risk_budget <= 0.0)
            return Reject(out, band, "ZERO_RISK_BUDGET", "Risk budget is zero");

         // Check if even minimum lot exceeds monetary risk budget
         double min_lot_risk = 0.0;
         if(!CExposureManager::CalcMonetaryRisk(direction, spec.volume_min, entry_price, stop_loss, min_lot_risk))
            return Reject(out, band, "MIN_LOT_RISK_FAIL", "OrderCalcProfit failed for volume_min");

         if(min_lot_risk > risk_budget * 1.0001)
            return Reject(out, band, "MIN_LOT_EXCEEDS_BUDGET",
                          StringFormat("Min lot risk %.2f > budget %.2f", min_lot_risk, risk_budget));

         const double raw_vol = risk_budget / risk_per_1lot;
         final_vol = NormalizeVolumeFloor(raw_vol, spec);
         if(final_vol <= 0.0)
            return Reject(out, band, "VOLUME_BELOW_MIN", "Computed volume below SYMBOL_VOLUME_MIN");

         if(!CExposureManager::CalcMonetaryRisk(direction, final_vol, entry_price, stop_loss, risk_money))
            return Reject(out, band, "FINAL_RISK_CALC_FAIL", "Final OrderCalcProfit failed");
      }
      else
      {
         // Explicit volume (Grid / Hedge / pre-sized entry)
         final_vol = NormalizeVolumeFloor(requested_volume, spec);
         if(final_vol <= 0.0)
            return Reject(out, band, "INVALID_VOLUME", "Requested volume invalid or below SYMBOL_VOLUME_MIN");

         if(op == EXP_OP_HEDGE_ADD || op == EXP_OP_GRID_ADD || stop_loss > 0.0)
         {
            if(stop_loss <= 0.0 || !MathIsValidNumber(stop_loss))
               return Reject(out, band, "MISSING_SL", "Hedge/Grid operation requires valid hard Stop Loss");

            const double min_stop_dist = spec.stops_level * spec.point;
            if(MathAbs(entry_price - stop_loss) <= min_stop_dist)
               return Reject(out, band, "INVALID_SL_DIST", "Stop Loss within broker stops_level");

            if(!CExposureManager::CalcMonetaryRisk(direction, final_vol, entry_price, stop_loss, risk_money))
               return Reject(out, band, "RISK_CALC_FAIL", "OrderCalcProfit failed for Hedge/Grid SL distance");
         }
      }

      // 12. Exposure caps check
      string exp_reason = "";
      if(!exposure.CheckNewExposure(pos, direction, final_vol, risk_money, equity, spec, exp_reason))
         return Reject(out, band, "EXPOSURE_CAP", exp_reason);

      // 13. Pre-order margin check via OrderCalcMargin()
      MarginCheckResult mres;
      if(!margin.CheckPreOrder(direction, final_vol, entry_price, mres))
         return Reject(out, band, "MARGIN_BLOCK", mres.reason);

      // Passed all deterministic RiskGate checks
      out.passed               = true;
      out.block_code           = "PASS";
      out.reason               = "All RiskGate checks passed";
      out.allowed_volume       = final_vol;
      out.estimated_margin     = mres.required_margin;
      out.estimated_risk_money = risk_money;
      out.estimated_risk_pct   = (equity > 0.0) ? (risk_money / equity) * 100.0 : 0.0;
      out.evaluated_at         = TimeTradeServer();
      return true;
   }
};
//=== END BUNDLED: Include/Risk/RiskGate.mqh ===

//=== BEGIN BUNDLED: Include/Risk/RiskManager.mqh ===
//+------------------------------------------------------------------+
//|                                                  RiskManager.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Top-Level Risk Coordinator, Safe Mode & Gate Facade         |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| CRiskManager: Coordinates Margin, Exposure, DD, SafeMode & Gate  |
//+------------------------------------------------------------------+
class CRiskManager
{
private:
   CMarginManager    m_margin;
   CExposureManager  m_exposure;
   CDrawdownControl  m_drawdown;
   CStateManager     m_state_mgr;
   RiskGateResult    m_last_gate;

   bool                  m_safe_mode;
   ENUM_SAFE_MODE_REASON m_safe_reason;
   bool                  m_manual_safe_mode;
   bool                  m_magic_conflict;
   bool                  m_state_uncertain;
   int                   m_consecutive_errors;
   int                   m_max_consecutive_errors;
   datetime              m_transient_safe_until;
   int                   m_transient_cooldown_sec;

   void PersistLatchedState()
   {
      const bool latch_sm = (m_manual_safe_mode ||
                             m_drawdown.IsEmergency() ||
                             m_consecutive_errors >= m_max_consecutive_errors);
      const int latch_reason = (m_manual_safe_mode ? (int)SAFE_MANUAL :
                               (m_drawdown.IsEmergency() ? (int)SAFE_DD_EMERGENCY :
                               (m_consecutive_errors >= m_max_consecutive_errors ? (int)SAFE_REPEATED_ERRORS : 0)));
      m_state_mgr.SetLatchedSafeAndErrors(latch_sm, latch_reason, m_consecutive_errors);
   }

public:
   CRiskManager()
   {
      m_safe_mode              = false;
      m_safe_reason            = SAFE_NONE;
      m_manual_safe_mode       = false;
      m_magic_conflict         = false;
      m_state_uncertain        = false;
      m_consecutive_errors     = 0;
      m_max_consecutive_errors = 5;
      m_transient_safe_until   = 0;
      m_transient_cooldown_sec = 30;
      m_last_gate.Reset();
   }

   void Init(const SystemInputConfig &cfg)
   {
      m_max_consecutive_errors = MathMax(1, cfg.max_consecutive_errors);
      m_state_mgr.Init(_Symbol, cfg.magic_number);
      m_drawdown.Init(cfg.max_daily_dd_pct, cfg.max_total_dd_pct, cfg.max_basket_dd_pct);
      m_drawdown.RestorePersisted(m_state_mgr.GetDailyStartEquity(),
                                  m_state_mgr.GetDailyPeakEquity(),
                                  m_state_mgr.GetEquityHWM(),
                                  m_state_mgr.GetServerDay(),
                                  m_state_mgr.IsDDEmergencyLatched());
      m_margin.Configure(200.0, 120.0, 0.10);
      m_exposure.Configure(6, 5.0, 3.0, 5.0);
      m_exposure.ConfigureAccount(12, 10.0, 4);
      m_safe_mode              = false;
      m_safe_reason            = SAFE_NONE;
      m_manual_safe_mode       = false;
      m_magic_conflict         = false;
      m_state_uncertain        = false;
      m_consecutive_errors     = m_state_mgr.GetConsecutiveErrors();
      m_transient_safe_until   = 0;
      m_last_gate.Reset();

      if(m_state_mgr.IsSafeModeLatched())
      {
         const int sr = m_state_mgr.GetSafeReasonLatched();
         if(sr == (int)SAFE_MANUAL)
         {
            m_manual_safe_mode = true;
            m_safe_mode        = true;
            m_safe_reason      = SAFE_MANUAL;
         }
         else if(sr == (int)SAFE_DD_EMERGENCY || m_drawdown.IsEmergency())
         {
            m_safe_mode   = true;
            m_safe_reason = SAFE_DD_EMERGENCY;
         }
         else if(m_consecutive_errors >= m_max_consecutive_errors)
         {
            m_safe_mode   = true;
            m_safe_reason = SAFE_REPEATED_ERRORS;
         }
      }
      else if(m_drawdown.IsEmergency())
      {
         m_safe_mode   = true;
         m_safe_reason = SAFE_DD_EMERGENCY;
      }
   }

   void ConfigureExposure(const int max_positions,
                          const double max_gross_vol,
                          const double max_net_vol,
                          const double max_open_risk_pct)
   {
      m_exposure.Configure(max_positions, max_gross_vol, max_net_vol, max_open_risk_pct);
   }

   void ConfigureAccountExposure(const int acct_max_positions,
                                 const double acct_max_open_risk_pct,
                                 const int acct_max_corr_positions)
   {
      m_exposure.ConfigureAccount(acct_max_positions, acct_max_open_risk_pct, acct_max_corr_positions);
   }

   void ConfigureMargin(const double min_margin_level_pct,
                        const double breach_margin_level_pct,
                        const double free_margin_buffer_pct)
   {
      m_margin.Configure(min_margin_level_pct, breach_margin_level_pct, free_margin_buffer_pct);
   }

   //--- Manual / external state flags
   void SetManualSafeMode(const bool active)
   {
      m_manual_safe_mode = active;
      if(!active && m_safe_reason == SAFE_MANUAL)
      {
         m_safe_mode   = false;
         m_safe_reason = SAFE_NONE;
      }
      else if(active)
      {
         m_safe_mode   = true;
         m_safe_reason = SAFE_MANUAL;
      }
      PersistLatchedState();
   }

   void SetMagicConflict(const bool conflict)  { m_magic_conflict = conflict; }
   void SetStateUncertain(const bool uncertain){ m_state_uncertain = uncertain; }
   void ResetDailyStats()
   {
      m_drawdown.ResetDailyStats();
      m_state_mgr.ResetDailyStats();
   }

   void RecordExecutionSuccess()
   {
      if(m_consecutive_errors != 0)
      {
         m_consecutive_errors = 0;
         PersistLatchedState();
      }
   }

   void RecordExecutionError()
   {
      m_consecutive_errors++;
      PersistLatchedState();
   }

   void ClearLatchedErrors()
   {
      m_consecutive_errors   = 0;
      m_state_uncertain      = false;
      m_transient_safe_until = 0;
      m_drawdown.ClearEmergency();
      if(!m_manual_safe_mode && !m_magic_conflict)
      {
         m_safe_mode   = false;
         m_safe_reason = SAFE_NONE;
      }
      const DrawdownState dds = m_drawdown.GetState();
      m_state_mgr.SetDrawdownSnapshot(dds.daily_start_equity, dds.daily_peak_equity,
                                      dds.account_peak_equity, dds.last_server_day_key,
                                      dds.emergency_triggered);
      PersistLatchedState();
   }

   //--- Periodic health evaluation (updates Drawdown and Safe Mode)
   void UpdateHealth(const SystemInputConfig &cfg,
                     const SymbolSpecInfo &spec,
                     const AssetProfileConfig &profile,
                     const AIStatusInfo &ai_status,
                     const BasketSummary &basket,
                     const ENUM_REGIME_TYPE regime,
                     const double spread_points,
                     const int quote_age_sec,
                     const datetime server_time)
   {
      m_drawdown.ConfigureLimits(cfg.max_daily_dd_pct, cfg.max_total_dd_pct, cfg.max_basket_dd_pct);
      m_drawdown.Update(basket, server_time);
      const DrawdownState dds = m_drawdown.GetState();
      m_state_mgr.SetDrawdownSnapshot(dds.daily_start_equity, dds.daily_peak_equity,
                                      dds.account_peak_equity, dds.last_server_day_key,
                                      dds.emergency_triggered);

      const datetime now = (server_time > 0) ? server_time : TimeTradeServer();

      // Evaluate Safe Mode triggers in priority order
      if(m_manual_safe_mode)
      {
         m_safe_mode = true; m_safe_reason = SAFE_MANUAL; return;
      }
      if(m_magic_conflict)
      {
         m_safe_mode = true; m_safe_reason = SAFE_MAGIC_CONFLICT; return;
      }
      if(m_state_uncertain)
      {
         m_safe_mode = true; m_safe_reason = SAFE_STATE_UNCERTAIN; return;
      }
      if(m_drawdown.IsEmergency())
      {
         m_safe_mode = true; m_safe_reason = SAFE_DD_EMERGENCY; PersistLatchedState(); return;
      }
      string margin_reason = "";
      if(m_margin.IsAccountMarginBreached(margin_reason))
      {
         m_safe_mode = true; m_safe_reason = SAFE_MARGIN_BREACH;
         m_transient_safe_until = now + m_transient_cooldown_sec;
         return;
      }
      if(m_consecutive_errors >= m_max_consecutive_errors)
      {
         m_safe_mode = true; m_safe_reason = SAFE_REPEATED_ERRORS; PersistLatchedState(); return;
      }
      if(!spec.is_valid || spec.symbol != _Symbol)
      {
         m_safe_mode = true; m_safe_reason = SAFE_MISSING_SPEC; return;
      }
      if(spec.trade_mode != SYMBOL_TRADE_MODE_FULL)
      {
         m_safe_mode = true; m_safe_reason = SAFE_MARKET_CLOSED; return;
      }
      if(quote_age_sec > cfg.max_quote_age_sec)
      {
         m_safe_mode = true; m_safe_reason = SAFE_STALE_QUOTE;
         m_transient_safe_until = now + m_transient_cooldown_sec;
         return;
      }
      if(cfg.onnx_required && ai_status.status != STATUS_ACTIVE)
      {
         m_safe_mode = true; m_safe_reason = SAFE_ONNX_MANDATORY_FAIL; return;
      }

      const double eff_max_spread = CRiskGate::ResolveEffectiveMaxSpread(cfg, profile);
      if(spread_points > eff_max_spread)
      {
         m_safe_mode = true; m_safe_reason = SAFE_ABNORMAL_SPREAD;
         m_transient_safe_until = now + m_transient_cooldown_sec;
         return;
      }
      if(regime == REGIME_ABNORMAL)
      {
         m_safe_mode = true; m_safe_reason = SAFE_ABNORMAL_VOL;
         m_transient_safe_until = now + m_transient_cooldown_sec;
         return;
      }

      // Hysteresis: keep transient Safe Mode active until cooldown expires
      if(m_safe_mode && m_transient_safe_until > 0 && now < m_transient_safe_until)
         return;

      // All transient & latched checks passed
      m_transient_safe_until = 0;
      m_safe_mode            = false;
      m_safe_reason          = SAFE_NONE;
   }

   //--- Gate entry points
   bool ValidateNewEntry(const SignalStruct &sig,
                         const SystemInputConfig &cfg,
                         const SymbolSpecInfo &spec,
                         const AssetProfileConfig &profile,
                         const AIStatusInfo &ai_status,
                         const PositionSummary &pos,
                         const double spread_points,
                         const int quote_age_sec,
                         RiskGateResult &out)
   {
      const bool ok = CRiskGate::Evaluate(EXP_OP_NEW_ENTRY,
                                          sig.direction,
                                          sig.entry_price,
                                          sig.stop_loss,
                                          0.0,
                                          cfg, spec, profile, ai_status, pos,
                                          m_drawdown, m_exposure, m_margin,
                                          m_safe_mode, m_safe_reason, m_magic_conflict,
                                          sig.regime, spread_points, quote_age_sec, out);
      m_last_gate = out;
      return ok;
   }

   bool ValidateGridAdd(const ENUM_SIGNAL_DIRECTION direction,
                        const double entry_price,
                        const double stop_loss,
                        const double volume,
                        const SystemInputConfig &cfg,
                        const SymbolSpecInfo &spec,
                        const AssetProfileConfig &profile,
                        const AIStatusInfo &ai_status,
                        const PositionSummary &pos,
                        const ENUM_REGIME_TYPE regime,
                        const double spread_points,
                        const int quote_age_sec,
                        RiskGateResult &out)
   {
      const bool ok = CRiskGate::Evaluate(EXP_OP_GRID_ADD,
                                          direction,
                                          entry_price,
                                          stop_loss,
                                          volume,
                                          cfg, spec, profile, ai_status, pos,
                                          m_drawdown, m_exposure, m_margin,
                                          m_safe_mode, m_safe_reason, m_magic_conflict,
                                          regime, spread_points, quote_age_sec, out);
      m_last_gate = out;
      return ok;
   }

   bool ValidateHedgeAdd(const ENUM_SIGNAL_DIRECTION direction,
                         const double entry_price,
                         const double stop_loss,
                         const double volume,
                         const SystemInputConfig &cfg,
                         const SymbolSpecInfo &spec,
                         const AssetProfileConfig &profile,
                         const AIStatusInfo &ai_status,
                         const PositionSummary &pos,
                         const ENUM_REGIME_TYPE regime,
                         const double spread_points,
                         const int quote_age_sec,
                         RiskGateResult &out)
   {
      const bool ok = CRiskGate::Evaluate(EXP_OP_HEDGE_ADD,
                                          direction,
                                          entry_price,
                                          stop_loss,
                                          volume,
                                          cfg, spec, profile, ai_status, pos,
                                          m_drawdown, m_exposure, m_margin,
                                          m_safe_mode, m_safe_reason, m_magic_conflict,
                                          regime, spread_points, quote_age_sec, out);
      m_last_gate = out;
      return ok;
   }

   bool ValidateRiskReduction(const ENUM_SIGNAL_DIRECTION direction,
                              const double price,
                              const double volume,
                              const SystemInputConfig &cfg,
                              const SymbolSpecInfo &spec,
                              const AssetProfileConfig &profile,
                              const AIStatusInfo &ai_status,
                              const PositionSummary &pos,
                              const ENUM_REGIME_TYPE regime,
                              const double spread_points,
                              const int quote_age_sec,
                              RiskGateResult &out)
   {
      const bool ok = CRiskGate::Evaluate(EXP_OP_RISK_REDUCE,
                                          direction,
                                          price,
                                          0.0,
                                          volume,
                                          cfg, spec, profile, ai_status, pos,
                                          m_drawdown, m_exposure, m_margin,
                                          m_safe_mode, m_safe_reason, m_magic_conflict,
                                          regime, spread_points, quote_age_sec, out);
      m_last_gate = out;
      return ok;
   }

   bool VerifyPostFillMargin(MarginCheckResult &out)
   {
      const bool ok = m_margin.VerifyPostFill(out);
      if(!ok && out.margin_breach)
      {
         m_safe_mode   = true;
         m_safe_reason = SAFE_MARGIN_BREACH;
      }
      return ok;
   }

   //--- Accessors
   bool                  IsSafeMode() const          { return m_safe_mode; }
   ENUM_SAFE_MODE_REASON GetSafeModeReason() const   { return m_safe_reason; }
   ENUM_DD_BAND          GetDDBand() const           { return m_drawdown.GetBand(); }
   double                GetDailyDDPct() const       { return m_drawdown.GetDailyDDPct(); }
   double                GetTotalDDPct() const       { return m_drawdown.GetTotalDDPct(); }
   double                GetBasketDDPct() const      { return m_drawdown.GetBasketDDPct(); }
   RiskGateResult        GetLastGateResult() const   { return m_last_gate; }
   int                   GetConsecutiveErrors() const{ return m_consecutive_errors; }
   bool                  HasMagicConflict() const    { return m_magic_conflict; }
};
//=== END BUNDLED: Include/Risk/RiskManager.mqh ===

//=== BEGIN BUNDLED: Include/Execution/Position.mqh ===
//+------------------------------------------------------------------+
//|                                                     Position.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Strict _Symbol + InpMagicNumber Position Synchronization    |
//+------------------------------------------------------------------+


#define OB_MAX_TRACKED_POSITIONS 64

//+------------------------------------------------------------------+
//| Individual Tracked Position Record                               |
//+------------------------------------------------------------------+
struct TrackedPosition
{
   ulong              ticket;
   string             symbol;
   long               magic;
   ENUM_POSITION_TYPE type;
   double             volume;
   double             open_price;
   double             current_price;
   double             sl;
   double             tp;
   double             profit;
   double             swap;
   double             commission;
   double             risk_money;
   datetime           open_time;
   string             comment;

   void Reset()
   {
      ticket        = 0;
      symbol        = "";
      magic         = 0;
      type          = POSITION_TYPE_BUY;
      volume        = 0.0;
      open_price    = 0.0;
      current_price = 0.0;
      sl            = 0.0;
      tp            = 0.0;
      profit        = 0.0;
      swap          = 0.0;
      commission    = 0.0;
      risk_money    = 0.0;
      open_time     = 0;
      comment       = "";
   }
};

//+------------------------------------------------------------------+
//| CPositionTracker: Strict _Symbol + Magic Position Inventory      |
//+------------------------------------------------------------------+
class CPositionTracker
{
private:
   TrackedPosition m_items[OB_MAX_TRACKED_POSITIONS];
   int             m_count;
   long            m_magic;

   static double CalcPositionRiskMoney(const ENUM_POSITION_TYPE type,
                                       const double volume,
                                       const double open_price,
                                       const double sl,
                                       const double fallback_sl_dist_price = 0.0)
   {
      if(volume <= 0.0 || open_price <= 0.0)
         return 0.0;

      double eff_sl = sl;
      if(eff_sl <= 0.0)
      {
         const double dist = (fallback_sl_dist_price > 0.0) ? fallback_sl_dist_price : (open_price * 0.02);
         eff_sl = (type == POSITION_TYPE_BUY) ? MathMax(1e-9, open_price - dist) : (open_price + dist);
      }
      else
      {
         if(type == POSITION_TYPE_BUY && eff_sl >= open_price)
            return 0.0;
         if(type == POSITION_TYPE_SELL && eff_sl <= open_price)
            return 0.0;
      }

      const ENUM_ORDER_TYPE ot = (type == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double pnl = 0.0;
      if(!OrderCalcProfit(ot, _Symbol, volume, open_price, eff_sl, pnl))
         return 0.0;
      if(!MathIsValidNumber(pnl))
         return 0.0;
      return (pnl < 0.0) ? MathAbs(pnl) : 0.0;
   }

   static double CalcPositionCommission(const ulong pos_id)
   {
      if(pos_id == 0 || !HistorySelectByPosition((long)pos_id))
         return 0.0;
      double comm = 0.0;
      const int deals = HistoryDealsTotal();
      for(int d = 0; d < deals; d++)
      {
         const ulong dt = HistoryDealGetTicket(d);
         if(dt == 0)
            continue;
         comm += HistoryDealGetDouble(dt, DEAL_COMMISSION);
      }
      return comm;
   }

public:
   CPositionTracker()
   {
      m_count = 0;
      m_magic = OB_DEFAULT_MAGIC_NUMBER;
      for(int i = 0; i < OB_MAX_TRACKED_POSITIONS; i++)
         m_items[i].Reset();
   }

   void SetMagic(const long magic) { m_magic = magic; }
   long GetMagic() const           { return m_magic; }
   int  GetCount() const           { return m_count; }

   bool GetAt(const int index, TrackedPosition &out) const
   {
      if(index < 0 || index >= m_count)
         return false;
      out = m_items[index];
      return true;
   }

   bool GetByTicket(const ulong ticket, TrackedPosition &out) const
   {
      for(int i = 0; i < m_count; i++)
      {
         if(m_items[i].ticket == ticket)
         {
            out = m_items[i];
            return true;
         }
      }
      return false;
   }

   //--- Synchronize strictly against _Symbol and m_magic
   void Sync(const long magic, PositionSummary &summary, const double fallback_sl_dist_price = 0.0)
   {
      m_magic = magic;
      m_count = 0;
      summary.Reset();

      double buy_price_vol_sum  = 0.0;
      double sell_price_vol_sum = 0.0;
      datetime oldest_time      = 0;

      const int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;
         if(!PositionSelectByTicket(ticket))
            continue;

         // Strict _Symbol + Magic isolation: never touch Magic 0 or other EAs/symbols
         const string pos_sym   = PositionGetString(POSITION_SYMBOL);
         const long   pos_magic = PositionGetInteger(POSITION_MAGIC);
         if(pos_sym != _Symbol || pos_magic != m_magic)
            continue;

         TrackedPosition rec;
         rec.Reset();
         rec.ticket        = ticket;
         rec.symbol        = pos_sym;
         rec.magic         = pos_magic;
         rec.type          = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         rec.volume        = PositionGetDouble(POSITION_VOLUME);
         rec.open_price    = PositionGetDouble(POSITION_PRICE_OPEN);
         rec.current_price = PositionGetDouble(POSITION_PRICE_CURRENT);
         rec.sl            = PositionGetDouble(POSITION_SL);
         rec.tp            = PositionGetDouble(POSITION_TP);
         const ulong pos_id   = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
         rec.profit        = PositionGetDouble(POSITION_PROFIT);
         rec.swap          = PositionGetDouble(POSITION_SWAP);
         rec.commission    = CalcPositionCommission(pos_id);
         rec.open_time     = (datetime)PositionGetInteger(POSITION_TIME);
         rec.comment       = PositionGetString(POSITION_COMMENT);
         rec.risk_money    = CalcPositionRiskMoney(rec.type, rec.volume, rec.open_price, rec.sl, fallback_sl_dist_price);

         if(m_count < OB_MAX_TRACKED_POSITIONS)
         {
            m_items[m_count] = rec;
            m_count++;
         }

         summary.total_count++;
         if(rec.type == POSITION_TYPE_BUY)
         {
            summary.buy_count++;
            summary.buy_volume += rec.volume;
            buy_price_vol_sum  += rec.open_price * rec.volume;
         }
         else if(rec.type == POSITION_TYPE_SELL)
         {
            summary.sell_count++;
            summary.sell_volume += rec.volume;
            sell_price_vol_sum  += rec.open_price * rec.volume;
         }

         summary.floating_profit     += rec.profit;
         summary.floating_swap       += rec.swap;
         summary.floating_commission += rec.commission;
         summary.open_risk_money     += rec.risk_money;

         if(oldest_time == 0 || rec.open_time < oldest_time)
         {
            oldest_time = rec.open_time;
            summary.oldest_ticket = rec.ticket;
         }
         if(rec.open_time >= summary.last_open_time)
         {
            summary.last_open_time = rec.open_time;
            summary.newest_ticket  = rec.ticket;
         }
      }

      summary.net_volume = summary.buy_volume - summary.sell_volume;
      if(summary.buy_volume > 0.0)
         summary.avg_buy_price = buy_price_vol_sum / summary.buy_volume;
      if(summary.sell_volume > 0.0)
         summary.avg_sell_price = sell_price_vol_sum / summary.sell_volume;

      summary.net_floating_pnl = summary.floating_profit + summary.floating_swap + summary.floating_commission;
      summary.last_sync_time   = TimeTradeServer();
   }

   //--- Check pending orders strictly for _Symbol + m_magic
   int CountPendingOrders(const long magic) const
   {
      int cnt = 0;
      const int total = OrdersTotal();
      for(int i = 0; i < total; i++)
      {
         const ulong ticket = OrderGetTicket(i);
         if(ticket == 0)
            continue;
         if(OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == magic)
            cnt++;
      }
      return cnt;
   }
};
//=== END BUNDLED: Include/Execution/Position.mqh ===

//=== BEGIN BUNDLED: Include/Execution/Basket.mqh ===
//+------------------------------------------------------------------+
//|                                                       Basket.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      _Symbol + Magic Basket Aggregation, Breakeven & DD Metrics  |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| CBasketTracker: Aggregates _Symbol + Magic Basket State          |
//+------------------------------------------------------------------+
class CBasketTracker
{
private:
   double   m_max_basket_dd_pct;
   datetime m_basket_opened_at;

public:
   CBasketTracker()
   {
      m_max_basket_dd_pct = 0.0;
      m_basket_opened_at  = 0;
   }

   void Reset()
   {
      m_max_basket_dd_pct = 0.0;
      m_basket_opened_at  = 0;
   }

   void Update(const CPositionTracker &tracker,
               const PositionSummary &pos,
               const SymbolSpecInfo &spec,
               const double equity,
               const double target_tp_points,
               BasketSummary &out)
   {
      out.Reset();

      if(pos.total_count <= 0)
      {
         m_max_basket_dd_pct = 0.0;
         m_basket_opened_at  = 0;
         return;
      }

      out.is_active           = true;
      out.total_volume        = pos.buy_volume + pos.sell_volume;
      out.net_exposure_volume = pos.net_volume;
      out.basket_pnl          = pos.net_floating_pnl;

      if(m_basket_opened_at == 0)
      {
         TrackedPosition oldest;
         if(pos.oldest_ticket != 0 && tracker.GetByTicket(pos.oldest_ticket, oldest))
            m_basket_opened_at = oldest.open_time;
         else
            m_basket_opened_at = pos.last_open_time;
      }
      out.opened_at = m_basket_opened_at;

      // Primary direction & hedge detection (by oldest non-hedge position, fallback to volume)
      ENUM_SIGNAL_DIRECTION primary_dir = DIR_NONE;
      datetime oldest_primary_time = 0;
      const int tcount = tracker.GetCount();
      for(int i = 0; i < tcount; i++)
      {
         TrackedPosition tp;
         if(!tracker.GetAt(i, tp))
            continue;
         if(StringFind(tp.comment, "OB_HEDGE") >= 0)
            continue;
         if(oldest_primary_time == 0 || tp.open_time < oldest_primary_time)
         {
            oldest_primary_time = tp.open_time;
            primary_dir = (tp.type == POSITION_TYPE_BUY) ? DIR_BUY : DIR_SELL;
         }
      }
      if(primary_dir == DIR_NONE)
      {
         if(pos.buy_volume >= pos.sell_volume && pos.buy_count > 0)
            primary_dir = DIR_BUY;
         else if(pos.sell_count > 0)
            primary_dir = DIR_SELL;
      }

      if(primary_dir == DIR_BUY && pos.buy_count > 0)
      {
         out.primary_direction = DIR_BUY;
         out.grid_levels       = MathMax(0, pos.buy_count - 1);
         out.hedge_active      = (pos.sell_count > 0);
         out.hedge_volume      = pos.sell_volume;
      }
      else if(primary_dir == DIR_SELL && pos.sell_count > 0)
      {
         out.primary_direction = DIR_SELL;
         out.grid_levels       = MathMax(0, pos.sell_count - 1);
         out.hedge_active      = (pos.buy_count > 0);
         out.hedge_volume      = pos.buy_volume;
      }

      // Basket drawdown % relative to account equity
      if(equity > 0.0 && out.basket_pnl < 0.0)
         out.basket_dd_pct = (MathAbs(out.basket_pnl) / equity) * 100.0;
      else
         out.basket_dd_pct = 0.0;

      if(out.basket_dd_pct > m_max_basket_dd_pct)
         m_max_basket_dd_pct = out.basket_dd_pct;
      out.max_basket_dd_pct = m_max_basket_dd_pct;

      // Weighted breakeven price for primary direction (or net position)
      if(out.primary_direction == DIR_BUY && pos.avg_buy_price > 0.0)
      {
         out.breakeven_price = NormalizeDouble(pos.avg_buy_price, spec.digits);
         if(target_tp_points > 0.0 && spec.point > 0.0)
            out.target_tp_price = NormalizeDouble(out.breakeven_price + target_tp_points * spec.point, spec.digits);
      }
      else if(out.primary_direction == DIR_SELL && pos.avg_sell_price > 0.0)
      {
         out.breakeven_price = NormalizeDouble(pos.avg_sell_price, spec.digits);
         if(target_tp_points > 0.0 && spec.point > 0.0)
            out.target_tp_price = NormalizeDouble(out.breakeven_price - target_tp_points * spec.point, spec.digits);
      }
   }
};
//=== END BUNDLED: Include/Execution/Basket.mqh ===

//=== BEGIN BUNDLED: Include/Execution/Execution.mqh ===
//+------------------------------------------------------------------+
//|                                                    Execution.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|    Deterministic Order Execution, Bounded Retries & Retcodes     |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| CExecutionEngine: Strict _Symbol + Magic Order Execution         |
//+------------------------------------------------------------------+
class CExecutionEngine
{
private:
   long   m_magic;
   int    m_max_retries;
   int    m_deviation_points;
   int    m_retry_sleep_ms;
   ulong  m_req_seq;

   // Rolling execution quality telemetry
   int    m_total_orders;
   int    m_total_fills;
   int    m_total_partial_fills;
   int    m_total_rejects;
   double m_avg_exec_ms;
   double m_max_exec_ms;
   double m_avg_slippage_pts;
   double m_max_slippage_pts;

   string BuildTaggedComment(const string base_comment)
   {
      m_req_seq++;
      const string tag = StringFormat("#%I64u", m_req_seq);
      const int max_base = MathMax(0, 31 - StringLen(tag));
      string prefix = base_comment;
      if(StringLen(prefix) > max_base)
         prefix = StringSubstr(prefix, 0, max_base);
      return prefix + tag;
   }

   static ENUM_ORDER_TYPE_FILLING ResolveFillingMode()
   {
      const long filling = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
      if((filling & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
         return ORDER_FILLING_FOK;
      if((filling & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
         return ORDER_FILLING_IOC;
      return ORDER_FILLING_RETURN;
   }

   static double NormalizePrice(const double price, const SymbolSpecInfo &spec)
   {
      if(price <= 0.0)
         return 0.0;
      if(spec.tick_size > 0.0)
         return NormalizeDouble(MathRound(price / spec.tick_size) * spec.tick_size, spec.digits);
      return NormalizeDouble(price, spec.digits);
   }

   static double NormalizeVolume(const double volume, const SymbolSpecInfo &spec)
   {
      if(spec.volume_step <= 0.0 || volume < spec.volume_min)
         return 0.0;
      double vol = MathFloor((volume + 1e-12) / spec.volume_step) * spec.volume_step;
      if(vol > spec.volume_max)
         vol = spec.volume_max;
      if(vol < spec.volume_min)
         return 0.0;
      return NormalizeDouble(vol, 8);
   }

   static bool ValidateStopsForRequest(const MqlTradeRequest &req, const SymbolSpecInfo &spec)
   {
      if(!spec.is_valid || spec.point <= 0.0 || req.price <= 0.0)
         return false;
      const double min_dist = (double)MathMax(spec.stops_level, spec.freeze_level) * spec.point;
      if(req.type == ORDER_TYPE_BUY)
      {
         if(req.sl > 0.0 && (req.sl >= req.price || (req.price - req.sl) < min_dist))
            return false;
         if(req.tp > 0.0 && (req.tp <= req.price || (req.tp - req.price) < min_dist))
            return false;
      }
      else if(req.type == ORDER_TYPE_SELL)
      {
         if(req.sl > 0.0 && (req.sl <= req.price || (req.sl - req.price) < min_dist))
            return false;
         if(req.tp > 0.0 && (req.tp >= req.price || (req.price - req.tp) < min_dist))
            return false;
      }
      return true;
   }

   static bool IsRetryableRetcode(const uint retcode)
   {
      // Never blindly retry TIMEOUT or CONNECTION: order may already be filled on server.
      switch(retcode)
      {
         case TRADE_RETCODE_REQUOTE:
         case TRADE_RETCODE_PRICE_CHANGED:
         case TRADE_RETCODE_PRICE_OFF:
         case TRADE_RETCODE_TOO_MANY_REQUESTS:
            return true;
         default:
            return false;
      }
   }

   static bool IsUncertainRetcode(const uint retcode)
   {
      return (retcode == 0 ||
              retcode == TRADE_RETCODE_TIMEOUT ||
              retcode == TRADE_RETCODE_CONNECTION);
   }

   void RecordTelemetry(const OrderResultInfo &out, const bool is_buy_order, const SymbolSpecInfo &spec,
                        double &out_slippage_pts)
   {
      out_slippage_pts = 0.0;
      m_total_orders++;
      if(out.exec_ms > 0.0)
      {
         if(out.exec_ms > m_max_exec_ms)
            m_max_exec_ms = out.exec_ms;
         m_avg_exec_ms = ((m_avg_exec_ms * (m_total_orders - 1)) + out.exec_ms) / (double)m_total_orders;
      }

      if(out.success)
      {
         m_total_fills++;
         if(out.is_partial)
            m_total_partial_fills++;

         if(out.filled_price > 0.0 && out.requested_price > 0.0 && spec.point > 0.0)
         {
            out_slippage_pts = is_buy_order
                               ? ((out.filled_price - out.requested_price) / spec.point)
                               : ((out.requested_price - out.filled_price) / spec.point);
            if(MathAbs(out_slippage_pts) > MathAbs(m_max_slippage_pts))
               m_max_slippage_pts = out_slippage_pts;
            m_avg_slippage_pts = ((m_avg_slippage_pts * (m_total_fills - 1)) + out_slippage_pts) / (double)m_total_fills;
         }
      }
      else
      {
         m_total_rejects++;
      }
   }

   //--- Reconcile server state after TIMEOUT/CONNECTION to prevent duplicate orders
   bool ReconcileAfterUncertainOutcome(const MqlTradeRequest &req,
                                       const SymbolSpecInfo &spec,
                                       const datetime send_time,
                                       const double pre_pos_vol,
                                       OrderResultInfo &out,
                                       bool &out_uncertain)
   {
      out_uncertain = false;

      // 1. SLTP modification is idempotent: check if server already has target SL/TP
      if(req.action == TRADE_ACTION_SLTP && req.position > 0)
      {
         if(!PositionSelectByTicket(req.position))
            return false;
         const double cur_sl = PositionGetDouble(POSITION_SL);
         const double cur_tp = PositionGetDouble(POSITION_TP);
         if(MathAbs(cur_sl - req.sl) < spec.point * 0.5 && MathAbs(cur_tp - req.tp) < spec.point * 0.5)
         {
            out.success      = true;
            out.retcode      = TRADE_RETCODE_DONE;
            out.retcode_desc = "RECONCILED_SLTP";
            return true;
         }
         out_uncertain = true;
         return false;
      }

      // 2. Close / PartialClose: check whether position disappeared or volume decreased
      if(req.action == TRADE_ACTION_DEAL && req.position > 0)
      {
         if(!PositionSelectByTicket(req.position))
         {
            out.success       = true;
            out.filled_volume = pre_pos_vol;
            out.is_partial    = (pre_pos_vol < req.volume - 1e-9);
            out.retcode       = TRADE_RETCODE_DONE;
            out.retcode_desc  = "RECONCILED_CLOSE";
            return true;
         }
         const double cur_vol = PositionGetDouble(POSITION_VOLUME);
         if(cur_vol < pre_pos_vol - 1e-9)
         {
            out.success       = true;
            out.filled_volume = pre_pos_vol - cur_vol;
            out.is_partial    = (out.filled_volume < req.volume - 1e-9);
            out.retcode       = TRADE_RETCODE_DONE_PARTIAL;
            out.retcode_desc  = "RECONCILED_PARTIAL_CLOSE";
            return true;
         }
         out_uncertain = true;
         return false;
      }

      // 3. OpenPosition: search open positions, pending orders, and recent deal history by unique tagged comment
      if(req.action == TRADE_ACTION_DEAL && req.position == 0 && req.comment != "")
      {
         for(int i = PositionsTotal() - 1; i >= 0; i--)
         {
            const ulong pticket = PositionGetTicket(i);
            if(pticket == 0 || !PositionSelectByTicket(pticket))
               continue;
            if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
               PositionGetInteger(POSITION_MAGIC) == m_magic &&
               PositionGetString(POSITION_COMMENT) == req.comment)
            {
               out.success         = true;
               out.position_ticket = pticket;
               out.filled_volume   = PositionGetDouble(POSITION_VOLUME);
               out.filled_price    = PositionGetDouble(POSITION_PRICE_OPEN);
               out.is_partial      = (out.filled_volume > 0.0 && out.filled_volume < req.volume - 1e-9);
               out.retcode         = out.is_partial ? TRADE_RETCODE_DONE_PARTIAL : TRADE_RETCODE_DONE;
               out.retcode_desc    = "RECONCILED_OPEN_POS";
               return true;
            }
         }

         for(int i = OrdersTotal() - 1; i >= 0; i--)
         {
            const ulong oticket = OrderGetTicket(i);
            if(oticket == 0)
               continue;
            if(OrderGetString(ORDER_SYMBOL) == _Symbol &&
               OrderGetInteger(ORDER_MAGIC) == m_magic &&
               OrderGetString(ORDER_COMMENT) == req.comment)
            {
               // Order is still pending/in-flight on server; do NOT send a duplicate
               out.order_ticket = oticket;
               out.retcode_desc = "INFLIGHT_ORDER";
               out_uncertain    = true;
               return false;
            }
         }

         if(HistorySelect(send_time - 10, TimeTradeServer() + 10))
         {
            for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
            {
               const ulong dticket = HistoryDealGetTicket(i);
               if(dticket == 0)
                  continue;
               if(HistoryDealGetString(dticket, DEAL_SYMBOL) == _Symbol &&
                  HistoryDealGetInteger(dticket, DEAL_MAGIC) == m_magic &&
                  HistoryDealGetString(dticket, DEAL_COMMENT) == req.comment)
               {
                  out.success         = true;
                  out.deal_ticket     = dticket;
                  out.order_ticket    = (ulong)HistoryDealGetInteger(dticket, DEAL_ORDER);
                  out.position_ticket = (ulong)HistoryDealGetInteger(dticket, DEAL_POSITION_ID);
                  out.filled_volume   = HistoryDealGetDouble(dticket, DEAL_VOLUME);
                  out.filled_price    = HistoryDealGetDouble(dticket, DEAL_PRICE);
                  out.is_partial      = (out.filled_volume > 0.0 && out.filled_volume < req.volume - 1e-9);
                  out.retcode         = out.is_partial ? TRADE_RETCODE_DONE_PARTIAL : TRADE_RETCODE_DONE;
                  out.retcode_desc    = "RECONCILED_OPEN_DEAL";
                  return true;
               }
            }
         }

         out_uncertain = true;
         return false;
      }

      out_uncertain = true;
      return false;
   }

   bool SendWithRetries(MqlTradeRequest &req,
                        const SymbolSpecInfo &spec,
                        const bool refresh_price_on_retry,
                        const bool is_buy_market_price,
                        const string action_label,
                        CRiskManager &risk_mgr,
                        OrderResultInfo &out)
   {
      out.Reset();
      out.action_label     = action_label;
      out.requested_volume = req.volume;
      out.requested_price  = req.price;

      const ulong start_us = GetMicrosecondCount();
      double pre_pos_vol = 0.0;
      if(req.position > 0 && PositionSelectByTicket(req.position))
         pre_pos_vol = PositionGetDouble(POSITION_VOLUME);

      MqlTradeCheckResult check_res;
      MqlTradeResult      res;

      for(int attempt = 0; attempt <= m_max_retries; attempt++)
      {
         ZeroMemory(check_res);
         ZeroMemory(res);

         // If closing/modifying, verify position still exists before each attempt
         if(req.position > 0 && !PositionSelectByTicket(req.position))
         {
            out.retcode_desc = "POSITION_ALREADY_CLOSED";
            out.retries_used = attempt;
            out.exec_ms      = (double)(GetMicrosecondCount() - start_us) / 1000.0;
            out.executed_at  = TimeTradeServer();
            double slip = 0.0;
            RecordTelemetry(out, is_buy_market_price, spec, slip);
            return false;
         }

         if(attempt > 0 && refresh_price_on_retry)
         {
            MqlTick tick;
            if(SymbolInfoTick(_Symbol, tick))
            {
               req.price = NormalizePrice(is_buy_market_price ? tick.ask : tick.bid, spec);
               out.requested_price = req.price;
            }
            if(req.action == TRADE_ACTION_DEAL && req.position == 0 && !ValidateStopsForRequest(req, spec))
            {
               out.retcode      = TRADE_RETCODE_INVALID_STOPS;
               out.retcode_desc = "INVALID_STOPS_ON_RETRY";
               out.retries_used = attempt;
               out.exec_ms      = (double)(GetMicrosecondCount() - start_us) / 1000.0;
               out.executed_at  = TimeTradeServer();
               double slip = 0.0;
               RecordTelemetry(out, is_buy_market_price, spec, slip);
               return false;
            }
         }

         ResetLastError();
         if(!OrderCheck(req, check_res))
         {
            out.retcode      = check_res.retcode;
            out.retcode_desc = RetcodeToString(check_res.retcode);
            out.last_error   = GetLastError();
            out.retries_used = attempt;
            out.exec_ms      = (double)(GetMicrosecondCount() - start_us) / 1000.0;
            out.executed_at  = TimeTradeServer();
            double slip = 0.0;
            RecordTelemetry(out, is_buy_market_price, spec, slip);
            return false;
         }

         const datetime send_time = TimeTradeServer();
         ResetLastError();
         const bool sent = OrderSend(req, res);
         out.order_ticket = res.order;
         out.deal_ticket  = res.deal;
         out.retcode      = res.retcode;
         out.retcode_desc = RetcodeToString(res.retcode);
         out.last_error   = GetLastError();
         out.filled_volume= res.volume;
         out.filled_price = res.price;
         out.retries_used = attempt;
         out.executed_at  = TimeTradeServer();

         if(sent && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
         {
            out.success    = true;
            out.is_partial = (res.retcode == TRADE_RETCODE_DONE_PARTIAL ||
                              (out.filled_volume > 0.0 && out.filled_volume < req.volume - 1e-9));
            out.exec_ms    = (double)(GetMicrosecondCount() - start_us) / 1000.0;
            double slip = 0.0;
            RecordTelemetry(out, is_buy_market_price, spec, slip);
            out.slippage_points = slip;
            return true;
         }

         // On TIMEOUT / CONNECTION / unknown outcome: reconcile server state, NEVER blind-retry
         if(IsUncertainRetcode(res.retcode) || !sent)
         {
            bool uncertain = false;
            if(ReconcileAfterUncertainOutcome(req, spec, send_time, pre_pos_vol, out, uncertain))
            {
               out.exec_ms = (double)(GetMicrosecondCount() - start_us) / 1000.0;
               double slip = 0.0;
               RecordTelemetry(out, is_buy_market_price, spec, slip);
               out.slippage_points = slip;
               return true;
            }
            if(uncertain)
               risk_mgr.SetStateUncertain(true);
            out.exec_ms = (double)(GetMicrosecondCount() - start_us) / 1000.0;
            double slip = 0.0;
            RecordTelemetry(out, is_buy_market_price, spec, slip);
            return false;
         }

         if(!IsRetryableRetcode(res.retcode) || attempt >= m_max_retries)
         {
            out.exec_ms = (double)(GetMicrosecondCount() - start_us) / 1000.0;
            double slip = 0.0;
            RecordTelemetry(out, is_buy_market_price, spec, slip);
            return false;
         }

         Sleep(m_retry_sleep_ms);
      }

      out.exec_ms = (double)(GetMicrosecondCount() - start_us) / 1000.0;
      double slip = 0.0;
      RecordTelemetry(out, is_buy_market_price, spec, slip);
      return false;
   }

public:
   CExecutionEngine()
   {
      m_magic               = OB_DEFAULT_MAGIC_NUMBER;
      m_max_retries         = 3;
      m_deviation_points    = 20;
      m_retry_sleep_ms      = 150;
      m_req_seq             = 0;
      m_total_orders        = 0;
      m_total_fills         = 0;
      m_total_partial_fills = 0;
      m_total_rejects       = 0;
      m_avg_exec_ms         = 0.0;
      m_max_exec_ms         = 0.0;
      m_avg_slippage_pts    = 0.0;
      m_max_slippage_pts    = 0.0;
   }

   void Init(const long magic, const int max_retries = 3, const int deviation_points = 20)
   {
      m_magic            = magic;
      m_max_retries      = MathMax(0, MathMin(5, max_retries));
      m_deviation_points = MathMax(1, MathMin(200, deviation_points));
   }

   static string RetcodeToString(const uint retcode)
   {
      switch(retcode)
      {
         case TRADE_RETCODE_DONE:              return "DONE";
         case TRADE_RETCODE_DONE_PARTIAL:      return "DONE_PARTIAL";
         case TRADE_RETCODE_REQUOTE:           return "REQUOTE";
         case TRADE_RETCODE_REJECT:            return "REJECT";
         case TRADE_RETCODE_CANCEL:            return "CANCEL";
         case TRADE_RETCODE_PLACED:            return "PLACED";
         case TRADE_RETCODE_INVALID:           return "INVALID";
         case TRADE_RETCODE_INVALID_VOLUME:    return "INVALID_VOLUME";
         case TRADE_RETCODE_INVALID_PRICE:     return "INVALID_PRICE";
         case TRADE_RETCODE_INVALID_STOPS:     return "INVALID_STOPS";
         case TRADE_RETCODE_TRADE_DISABLED:    return "TRADE_DISABLED";
         case TRADE_RETCODE_MARKET_CLOSED:     return "MARKET_CLOSED";
         case TRADE_RETCODE_NO_MONEY:          return "NO_MONEY";
         case TRADE_RETCODE_PRICE_CHANGED:     return "PRICE_CHANGED";
         case TRADE_RETCODE_PRICE_OFF:         return "PRICE_OFF";
         case TRADE_RETCODE_TOO_MANY_REQUESTS: return "TOO_MANY_REQUESTS";
         case TRADE_RETCODE_TIMEOUT:           return "TIMEOUT";
         case TRADE_RETCODE_CONNECTION:        return "CONNECTION";
         default:                              return StringFormat("RETCODE_%u", retcode);
      }
   }

   //--- Open new market position (must be pre-validated by RiskGate)
   bool OpenPosition(const ENUM_SIGNAL_DIRECTION direction,
                     const double volume,
                     const double sl,
                     const double tp,
                     const SymbolSpecInfo &spec,
                     const string comment,
                     CRiskManager &risk_mgr,
                     OrderResultInfo &out)
   {
      out.Reset();
      if(direction == DIR_NONE || !spec.is_valid)
      {
         out.retcode_desc = "INVALID_OPEN_ARGS";
         return false;
      }

      const double norm_vol = NormalizeVolume(volume, spec);
      if(norm_vol <= 0.0)
      {
         out.retcode      = TRADE_RETCODE_INVALID_VOLUME;
         out.retcode_desc = "INVALID_VOLUME";
         return false;
      }

      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick))
      {
         out.retcode_desc = "NO_TICK";
         return false;
      }

      const bool is_buy = (direction == DIR_BUY);
      MqlTradeRequest req;
      ZeroMemory(req);
      req.action       = TRADE_ACTION_DEAL;
      req.magic        = m_magic;
      req.symbol       = _Symbol;
      req.volume       = norm_vol;
      req.type         = is_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      req.price        = NormalizePrice(is_buy ? tick.ask : tick.bid, spec);
      req.sl           = NormalizePrice(sl, spec);
      req.tp           = NormalizePrice(tp, spec);
      req.deviation    = (ulong)m_deviation_points;
      req.type_filling = ResolveFillingMode();
      req.comment      = BuildTaggedComment(comment);

      if(!ValidateStopsForRequest(req, spec))
      {
         out.retcode      = TRADE_RETCODE_INVALID_STOPS;
         out.retcode_desc = "INVALID_STOPS";
         risk_mgr.RecordExecutionError();
         return false;
      }

      const bool ok = SendWithRetries(req, spec, true, is_buy,
                                      is_buy ? "OPEN_BUY" : "OPEN_SELL", risk_mgr, out);
      if(ok)
      {
         risk_mgr.RecordExecutionSuccess();
         MarginCheckResult post_m;
         risk_mgr.VerifyPostFillMargin(post_m);
      }
      else
      {
         risk_mgr.RecordExecutionError();
      }
      return ok;
   }

   //--- Close full position strictly matching _Symbol + m_magic
   bool ClosePosition(const ulong ticket,
                      const SymbolSpecInfo &spec,
                      const string comment,
                      CRiskManager &risk_mgr,
                      OrderResultInfo &out)
   {
      out.Reset();
      if(ticket == 0 || !PositionSelectByTicket(ticket))
      {
         out.retcode_desc = "POSITION_NOT_FOUND";
         return false;
      }

      // Strict _Symbol + Magic isolation guard
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != m_magic)
      {
         out.retcode_desc = "MAGIC_OR_SYMBOL_MISMATCH";
         return false;
      }

      const ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      const double vol = NormalizeVolume(PositionGetDouble(POSITION_VOLUME), spec);
      if(vol <= 0.0)
      {
         out.retcode_desc = "INVALID_CLOSE_VOLUME";
         return false;
      }

      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick))
      {
         out.retcode_desc = "NO_TICK";
         return false;
      }

      const bool close_with_buy = (ptype == POSITION_TYPE_SELL);
      MqlTradeRequest req;
      ZeroMemory(req);
      req.action       = TRADE_ACTION_DEAL;
      req.position     = ticket;
      req.magic        = m_magic;
      req.symbol       = _Symbol;
      req.volume       = vol;
      req.type         = close_with_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      req.price        = NormalizePrice(close_with_buy ? tick.ask : tick.bid, spec);
      req.deviation    = (ulong)m_deviation_points;
      req.type_filling = ResolveFillingMode();
      req.comment      = BuildTaggedComment(comment);

      const bool ok = SendWithRetries(req, spec, true, close_with_buy, "CLOSE_POS", risk_mgr, out);
      out.position_ticket = ticket;
      if(ok) risk_mgr.RecordExecutionSuccess();
      else   risk_mgr.RecordExecutionError();
      return ok;
   }

   //--- Partial close with residual volume check (>= SYMBOL_VOLUME_MIN)
   bool PartialClosePosition(const ulong ticket,
                             const double requested_close_vol,
                             const SymbolSpecInfo &spec,
                             const string comment,
                             CRiskManager &risk_mgr,
                             OrderResultInfo &out)
   {
      out.Reset();
      if(ticket == 0 || !PositionSelectByTicket(ticket))
      {
         out.retcode_desc = "POSITION_NOT_FOUND";
         return false;
      }

      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != m_magic)
      {
         out.retcode_desc = "MAGIC_OR_SYMBOL_MISMATCH";
         return false;
      }

      const double pos_vol = PositionGetDouble(POSITION_VOLUME);
      double close_vol = NormalizeVolume(requested_close_vol, spec);
      if(close_vol <= 0.0)
      {
         out.retcode_desc = "INVALID_PARTIAL_VOL";
         return false;
      }

      // If residual would fall below volume_min, close entire position instead
      const double residual = pos_vol - close_vol;
      if(residual > 0.0 && residual < spec.volume_min - 1e-9)
         close_vol = NormalizeVolume(pos_vol, spec);

      if(close_vol >= pos_vol - 1e-9)
         return ClosePosition(ticket, spec, comment, risk_mgr, out);

      const ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick))
      {
         out.retcode_desc = "NO_TICK";
         return false;
      }

      const bool close_with_buy = (ptype == POSITION_TYPE_SELL);
      MqlTradeRequest req;
      ZeroMemory(req);
      req.action       = TRADE_ACTION_DEAL;
      req.position     = ticket;
      req.magic        = m_magic;
      req.symbol       = _Symbol;
      req.volume       = close_vol;
      req.type         = close_with_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      req.price        = NormalizePrice(close_with_buy ? tick.ask : tick.bid, spec);
      req.deviation    = (ulong)m_deviation_points;
      req.type_filling = ResolveFillingMode();
      req.comment      = BuildTaggedComment(comment);

      const bool ok = SendWithRetries(req, spec, true, close_with_buy, "PARTIAL_CLOSE", risk_mgr, out);
      out.position_ticket = ticket;
      if(ok)
      {
         risk_mgr.RecordExecutionSuccess();
         MarginCheckResult post_m;
         risk_mgr.VerifyPostFillMargin(post_m);
      }
      else
      {
         risk_mgr.RecordExecutionError();
      }
      return ok;
   }

   //--- Modify SL/TP strictly for _Symbol + m_magic
   bool ModifyPositionSLTP(const ulong ticket,
                           const double new_sl,
                           const double new_tp,
                           const SymbolSpecInfo &spec,
                           CRiskManager &risk_mgr,
                           OrderResultInfo &out)
   {
      out.Reset();
      if(ticket == 0 || !PositionSelectByTicket(ticket))
      {
         out.retcode_desc = "POSITION_NOT_FOUND";
         return false;
      }

      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != m_magic)
      {
         out.retcode_desc = "MAGIC_OR_SYMBOL_MISMATCH";
         return false;
      }

      const double norm_sl = NormalizePrice(new_sl, spec);
      const double norm_tp = NormalizePrice(new_tp, spec);
      const double cur_sl  = PositionGetDouble(POSITION_SL);
      const double cur_tp  = PositionGetDouble(POSITION_TP);

      if(MathAbs(norm_sl - cur_sl) < spec.point * 0.5 && MathAbs(norm_tp - cur_tp) < spec.point * 0.5)
      {
         out.success      = true;
         out.retcode_desc = "NO_CHANGE";
         return true;
      }

      MqlTradeRequest req;
      ZeroMemory(req);
      req.action   = TRADE_ACTION_SLTP;
      req.position = ticket;
      req.symbol   = _Symbol;
      req.magic    = m_magic;
      req.sl       = norm_sl;
      req.tp       = norm_tp;

      const bool ok = SendWithRetries(req, spec, false, false, "MODIFY_SLTP", risk_mgr, out);
      out.position_ticket = ticket;
      if(ok) risk_mgr.RecordExecutionSuccess();
      else   risk_mgr.RecordExecutionError();
      return ok;
   }

   //--- Close all positions strictly matching _Symbol + m_magic
   int CloseAllPositions(const SymbolSpecInfo &spec,
                         const string comment,
                         CRiskManager &risk_mgr,
                         OrderResultInfo &last_result)
   {
      int closed_count = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != m_magic)
            continue;

         OrderResultInfo res;
         if(ClosePosition(ticket, spec, comment, risk_mgr, res))
            closed_count++;
         last_result = res;
      }
      return closed_count;
   }

   //--- Execution quality telemetry accessors
   int    GetTotalOrders()        const { return m_total_orders; }
   int    GetTotalFills()         const { return m_total_fills; }
   int    GetTotalPartialFills()  const { return m_total_partial_fills; }
   int    GetTotalRejects()       const { return m_total_rejects; }
   double GetAvgExecMs()          const { return m_avg_exec_ms; }
   double GetMaxExecMs()          const { return m_max_exec_ms; }
   double GetAvgSlippagePoints()  const { return m_avg_slippage_pts; }
   double GetMaxSlippagePoints()  const { return m_max_slippage_pts; }
   double GetRejectRatePct()      const { return (m_total_orders > 0) ? ((double)m_total_rejects / (double)m_total_orders) * 100.0 : 0.0; }
};
//=== END BUNDLED: Include/Execution/Execution.mqh ===

//=== BEGIN BUNDLED: Include/Execution/Exit.mqh ===
//+------------------------------------------------------------------+
//|                                                         Exit.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Unified ExitManager: Hard SL, DD Limits, Basket/BE/Trailing    |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| ExitManager Configuration                                        |
//+------------------------------------------------------------------+
struct ExitConfig
{
   bool   enforce_hard_sl;
   double emergency_sl_atr_mult;
   bool   use_breakeven;
   double be_trigger_points;
   double be_offset_points;
   bool   use_trailing;
   bool   use_adaptive_trailing;
   double trail_start_points;
   double trail_dist_points;
   double trail_step_points;
   double basket_tp_money;
   double recovery_exit_money;
   bool   close_on_abnormal_regime;
   double critical_trim_fraction;
   int    trim_cooldown_sec;

   void Reset()
   {
      enforce_hard_sl          = true;
      emergency_sl_atr_mult    = 2.5;
      use_breakeven            = true;
      be_trigger_points        = 150.0;
      be_offset_points         = 10.0;
      use_trailing             = true;
      use_adaptive_trailing    = true;
      trail_start_points       = 250.0;
      trail_dist_points        = 150.0;
      trail_step_points        = 25.0;
      basket_tp_money          = 0.0;
      recovery_exit_money      = 5.0;
      close_on_abnormal_regime = false;
      critical_trim_fraction   = 0.50;
      trim_cooldown_sec        = 60;
   }
};

//+------------------------------------------------------------------+
//| CExitManager: Single Coordinated Exit Authority                  |
//+------------------------------------------------------------------+
class CExitManager
{
private:
   ExitConfig m_cfg;
   datetime   m_last_trim_time;

   static double NormalizeToTick(const double price, const SymbolSpecInfo &spec)
   {
      if(price <= 0.0)
         return 0.0;
      if(spec.tick_size > 0.0)
         return NormalizeDouble(MathRound(price / spec.tick_size) * spec.tick_size, spec.digits);
      return NormalizeDouble(price, spec.digits);
   }

   static double ComputeEffectiveATRPoints(const double atr_points, const AssetProfileConfig &profile)
   {
      double eff = (atr_points > 0.0) ? atr_points : (profile.validated ? MathMax(profile.min_atr_points, 100.0) : 100.0);
      if(profile.validated && profile.min_atr_points > 0.0 && profile.max_atr_points > profile.min_atr_points)
      {
         if(eff < profile.min_atr_points) eff = profile.min_atr_points;
         if(eff > profile.max_atr_points) eff = profile.max_atr_points;
      }
      return MathMax(eff, 1.0);
   }

   static double ComputeReferenceRiskPoints(const TrackedPosition &p,
                                            const SymbolSpecInfo &spec,
                                            const AssetProfileConfig &profile,
                                            const double eff_atr_pts)
   {
      double risk_pts = 0.0;
      if(p.sl > 0.0 && spec.point > 0.0)
      {
         if(p.type == POSITION_TYPE_BUY && p.sl < p.open_price)
            risk_pts = (p.open_price - p.sl) / spec.point;
         else if(p.type == POSITION_TYPE_SELL && p.sl > p.open_price)
            risk_pts = (p.sl - p.open_price) / spec.point;
      }

      if(risk_pts <= 0.0)
      {
         const double sl_mult = (profile.validated && profile.default_sl_atr_mult > 0.5) ? profile.default_sl_atr_mult : 1.5;
         risk_pts = eff_atr_pts * sl_mult;
      }
      return MathMax(risk_pts, 1.0);
   }

   static bool IsBeyondStopsAndFreeze(const ENUM_POSITION_TYPE ptype,
                                      const double candidate_sl,
                                      const double current_price,
                                      const SymbolSpecInfo &spec)
   {
      if(candidate_sl <= 0.0 || current_price <= 0.0 || spec.point <= 0.0)
         return false;

      const double tick_pad = (spec.tick_size > 0.0) ? spec.tick_size : spec.point;
      const double min_dist = MathMax(spec.stops_level, spec.freeze_level) * spec.point;
      if(ptype == POSITION_TYPE_BUY)
         return (candidate_sl < current_price - min_dist - tick_pad);
      return (candidate_sl > current_price + min_dist + tick_pad);
   }

public:
   CExitManager()
   {
      m_cfg.Reset();
      m_last_trim_time = 0;
   }

   void Configure(const ExitConfig &cfg)
   {
      m_cfg = cfg;
   }

   ExitConfig GetConfig() const { return m_cfg; }

   //--- Main exit coordination loop (called on tick after Position/Basket sync)
   //--- Returns true if any position was closed or modified (caller should re-sync)
   bool ManageExits(const CPositionTracker &tracker,
                    const PositionSummary &pos,
                    const BasketSummary &basket,
                    const SymbolSpecInfo &spec,
                    const AssetProfileConfig &profile,
                    const AIStatusInfo &ai_status,
                    const SystemInputConfig &sys_cfg,
                    CRiskManager &risk_mgr,
                    CExecutionEngine &exec,
                    const ENUM_REGIME_TYPE regime,
                    const double spread_points,
                    const int quote_age_sec,
                    const double atr_points,
                    OrderResultInfo &last_order)
   {
      if(pos.total_count <= 0 || !spec.is_valid)
         return false;

      if(sys_cfg.trading_mode == MODE_SCAN_ONLY)
         return false;

      // 1. Account/Basket DD Emergency -> Close all _Symbol + Magic positions
      if(risk_mgr.GetDDBand() == DD_EMERGENCY ||
         (basket.is_active && basket.basket_dd_pct >= sys_cfg.max_basket_dd_pct))
      {
         exec.CloseAllPositions(spec, "OB_DD_EMERGENCY", risk_mgr, last_order);
         return true;
      }

      // 2. Abnormal-market protection (if configured)
      if(m_cfg.close_on_abnormal_regime && regime == REGIME_ABNORMAL)
      {
         exec.CloseAllPositions(spec, "OB_ABNORMAL_EXIT", risk_mgr, last_order);
         return true;
      }

      // 3. Recovery exit (when hedged or gridded basket reaches target recovery PnL)
      if(basket.is_active && (basket.hedge_active || basket.grid_levels > 0) &&
         m_cfg.recovery_exit_money > 0.0 && basket.basket_pnl >= m_cfg.recovery_exit_money)
      {
         exec.CloseAllPositions(spec, "OB_RECOVERY_EXIT", risk_mgr, last_order);
         return true;
      }

      // 4. Basket Take Profit
      if(basket.is_active && m_cfg.basket_tp_money > 0.0 && basket.basket_pnl >= m_cfg.basket_tp_money)
      {
         exec.CloseAllPositions(spec, "OB_BASKET_TP", risk_mgr, last_order);
         return true;
      }

      // 5. Risk Reduction in DD_CRITICAL or Safe Mode Margin Breach (throttled)
      const datetime now = TimeTradeServer();
      if((risk_mgr.GetDDBand() == DD_CRITICAL || risk_mgr.GetSafeModeReason() == SAFE_MARGIN_BREACH) &&
         (now - m_last_trim_time >= m_cfg.trim_cooldown_sec))
      {
         TrackedPosition target;
         if(pos.oldest_ticket != 0 && tracker.GetByTicket(pos.oldest_ticket, target))
         {
            const ENUM_SIGNAL_DIRECTION reduce_dir = (target.type == POSITION_TYPE_BUY) ? DIR_SELL : DIR_BUY;
            const double trim_vol = target.volume * m_cfg.critical_trim_fraction;
            RiskGateResult rg;
            if(risk_mgr.ValidateRiskReduction(reduce_dir, target.current_price, trim_vol,
                                              sys_cfg, spec, profile, ai_status, pos,
                                              regime, spread_points, quote_age_sec, rg))
            {
               if(exec.PartialClosePosition(target.ticket, rg.allowed_volume, spec,
                                            "OB_RISK_REDUCE", risk_mgr, last_order))
               {
                  m_last_trim_time = now;
                  return true;
               }
            }
         }
      }

      // 6. Per-position Hard SL enforcement, Breakeven, and Auto-Adaptive Trailing Stop
      MqlTick tick;
      if(!SymbolInfoTick(_Symbol, tick))
         return false;

      const AdaptiveTrailingConfig tr_cfg = CAssetProfile::ResolveTrailingConfig(profile, spec, _Symbol);
      const bool   adaptive_active      = (m_cfg.use_adaptive_trailing && profile.validated && tr_cfg.validated);
      const double eff_atr_pts          = ComputeEffectiveATRPoints(atr_points, profile);
      const double min_broker_dist_pts  = (double)(MathMax(spec.stops_level, spec.freeze_level) + 2);
      const double tick_pts             = (spec.tick_size > 0.0 && spec.point > 0.0)
                                          ? MathMax(1.0, spec.tick_size / spec.point)
                                          : 1.0;

      bool any_modified = false;
      const int count = tracker.GetCount();
      for(int i = 0; i < count; i++)
      {
         TrackedPosition p;
         if(!tracker.GetAt(i, p))
            continue;

         const double ref_price = (p.type == POSITION_TYPE_BUY) ? tick.bid : tick.ask;
         if(ref_price <= 0.0 || spec.point <= 0.0)
            continue;

         double desired_sl = p.sl;

         // 6a. Hard SL enforcement if missing
         if(m_cfg.enforce_hard_sl && p.sl <= 0.0)
         {
            const double sl_dist = MathMax(eff_atr_pts * m_cfg.emergency_sl_atr_mult,
                                           (double)(spec.stops_level + 10)) * spec.point;
            desired_sl = NormalizeToTick((p.type == POSITION_TYPE_BUY) ? (p.open_price - sl_dist) : (p.open_price + sl_dist), spec);
         }

         const double profit_points = (p.type == POSITION_TYPE_BUY)
                                      ? (ref_price - p.open_price) / spec.point
                                      : (p.open_price - ref_price) / spec.point;
         const double ref_risk_pts  = ComputeReferenceRiskPoints(p, spec, profile, eff_atr_pts);

         // 6b. Breakeven (adaptive R/ATR when enabled & profile validated, else fixed ExitConfig)
         const double eff_be_trigger_pts = adaptive_active
                                           ? MathMax(tr_cfg.be_trigger_r * ref_risk_pts, tr_cfg.min_trail_dist_points * 0.5)
                                           : m_cfg.be_trigger_points;
         const double eff_be_offset_pts  = adaptive_active
                                           ? MathMax(tr_cfg.be_offset_atr_mult * eff_atr_pts, tick_pts)
                                           : m_cfg.be_offset_points;

         if(m_cfg.use_breakeven && profit_points >= eff_be_trigger_pts)
         {
            const double be_sl = NormalizeToTick((p.type == POSITION_TYPE_BUY)
                                                 ? (p.open_price + eff_be_offset_pts * spec.point)
                                                 : (p.open_price - eff_be_offset_pts * spec.point), spec);

            if(p.type == POSITION_TYPE_BUY && (desired_sl <= 0.0 || be_sl > desired_sl))
               desired_sl = be_sl;
            else if(p.type == POSITION_TYPE_SELL && (desired_sl <= 0.0 || be_sl < desired_sl))
               desired_sl = be_sl;
         }

         // 6c. Auto-Adaptive Trailing Start / Trailing Stop (R-multiple + ATR + AssetProfile)
         const double eff_trail_start_pts = adaptive_active
                                              ? MathMax(tr_cfg.trail_start_r * ref_risk_pts, tr_cfg.trail_start_atr_mult * eff_atr_pts)
                                              : m_cfg.trail_start_points;
         const double eff_trail_dist_pts  = adaptive_active
                                              ? MathMax(tr_cfg.trail_dist_atr_mult * eff_atr_pts, MathMax(tr_cfg.min_trail_dist_points, min_broker_dist_pts))
                                              : MathMax(m_cfg.trail_dist_points, min_broker_dist_pts);
         const double eff_trail_step_pts  = adaptive_active
                                              ? MathMax(tr_cfg.trail_step_atr_mult * eff_atr_pts, MathMax(tr_cfg.min_trail_step_points, tick_pts))
                                              : MathMax(m_cfg.trail_step_points, tick_pts);

         if(m_cfg.use_trailing && profit_points >= eff_trail_start_pts)
         {
            const double tr_sl = NormalizeToTick((p.type == POSITION_TYPE_BUY)
                                                 ? (ref_price - eff_trail_dist_pts * spec.point)
                                                 : (ref_price + eff_trail_dist_pts * spec.point), spec);

            if(p.type == POSITION_TYPE_BUY)
            {
               if(tr_sl > p.open_price &&
                  (desired_sl <= 0.0 || (tr_sl - desired_sl) >= eff_trail_step_pts * spec.point))
                  desired_sl = tr_sl;
            }
            else
            {
               if(tr_sl < p.open_price &&
                  (desired_sl <= 0.0 || (desired_sl - tr_sl) >= eff_trail_step_pts * spec.point))
                  desired_sl = tr_sl;
            }
         }

         // Apply SL update if strictly improved & valid against stops/freeze levels & tick_size
         desired_sl = NormalizeToTick(desired_sl, spec);
         const double min_sl_delta = MathMax(spec.point, spec.tick_size) * 0.5;
         if(desired_sl > 0.0 && MathAbs(desired_sl - p.sl) >= min_sl_delta)
         {
            const bool improved = (p.sl <= 0.0) ||
                                  (p.type == POSITION_TYPE_BUY  && desired_sl > p.sl + min_sl_delta) ||
                                  (p.type == POSITION_TYPE_SELL && desired_sl < p.sl - min_sl_delta);
            if(improved && IsBeyondStopsAndFreeze(p.type, desired_sl, ref_price, spec))
            {
               OrderResultInfo mod_res;
               if(exec.ModifyPositionSLTP(p.ticket, desired_sl, p.tp, spec, risk_mgr, mod_res))
                  any_modified = true;
               last_order = mod_res;
            }
         }
      }
      return any_modified;
   }
};
//=== END BUNDLED: Include/Execution/Exit.mqh ===

//=== BEGIN BUNDLED: Include/Recovery/Grid.mqh ===
//+------------------------------------------------------------------+
//|                                                         Grid.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Optional Non-Martingale ATR Grid Recovery Module         |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Grid Configuration (Multiplier strictly locked to 1.0)           |
//+------------------------------------------------------------------+
struct GridConfig
{
   bool   enabled;
   double multiplier;            // Strictly locked to OB_GRID_MULTIPLIER_STRICT (1.0)
   int    max_levels;            // Finite max positions in grid (including primary)
   double spacing_atr_mult;      // Minimum ATR multiplier between grid levels
   double max_basket_dd_pct;     // Basket DD cap (%)
   double max_spread_points;     // Max allowed spread in points
   double max_spread_atr_ratio;  // Max allowed spread / ATR ratio
   double max_gap_atr_mult;      // Abnormal gap threshold in ATR multiples
   int    min_cooldown_sec;      // Minimum seconds between grid additions
   double min_margin_level_pct;  // Minimum account margin level (%) to allow addition

   void Reset()
   {
      enabled              = OB_DEFAULT_GRID_ENABLED; // false by default
      multiplier           = OB_GRID_MULTIPLIER_STRICT; // 1.0 strictly
      max_levels           = 3;
      spacing_atr_mult     = 1.2;
      max_basket_dd_pct    = 4.0;
      max_spread_points    = 50.0;
      max_spread_atr_ratio = 0.25;
      max_gap_atr_mult     = 2.5;
      min_cooldown_sec     = 60;
      min_margin_level_pct = 200.0;
   }

   void Sanitize()
   {
      // Hard invariant: never allow Martingale or >1.0 multiplier
      multiplier = OB_GRID_MULTIPLIER_STRICT;

      if(max_levels < 1)  max_levels = 1;
      if(max_levels > 10) max_levels = 10;

      if(spacing_atr_mult < 0.5) spacing_atr_mult = 0.5;
      if(spacing_atr_mult > 5.0) spacing_atr_mult = 5.0;

      if(max_basket_dd_pct < 0.5)  max_basket_dd_pct = 0.5;
      if(max_basket_dd_pct > 25.0) max_basket_dd_pct = 25.0;

      if(max_spread_points < 1.0) max_spread_points = 1.0;

      if(max_spread_atr_ratio < 0.05) max_spread_atr_ratio = 0.05;
      if(max_spread_atr_ratio > 0.80) max_spread_atr_ratio = 0.80;

      if(max_gap_atr_mult < 1.0) max_gap_atr_mult = 1.0;
      if(max_gap_atr_mult > 10.0) max_gap_atr_mult = 10.0;

      if(min_cooldown_sec < 0)    min_cooldown_sec = 0;
      if(min_cooldown_sec > 3600) min_cooldown_sec = 3600;

      if(min_margin_level_pct < 100.0) min_margin_level_pct = 100.0;
   }
};

//+------------------------------------------------------------------+
//| Grid Evaluation Result                                           |
//+------------------------------------------------------------------+
struct GridEvalResult
{
   bool                  should_add;
   ENUM_SYSTEM_STATUS    status;
   ENUM_SIGNAL_DIRECTION direction;
   double                target_volume;
   double                reference_price;
   double                required_distance;
   double                actual_distance;
   double                estimated_margin;
   int                   current_levels;
   int                   max_levels;
   string                block_code;
   string                reason;
   bool                  requires_risk_gate;
   bool                  risk_gate_passed;
   datetime              evaluated_at;

   void Reset()
   {
      should_add         = false;
      status             = STATUS_INACTIVE;
      direction          = DIR_NONE;
      target_volume      = 0.0;
      reference_price    = 0.0;
      required_distance  = 0.0;
      actual_distance    = 0.0;
      estimated_margin   = 0.0;
      current_levels     = 0;
      max_levels         = 0;
      block_code         = "NONE";
      reason             = "";
      requires_risk_gate = true;
      risk_gate_passed   = false;
      evaluated_at       = 0;
   }
};

//+------------------------------------------------------------------+
//| Internal Snapshot of _Symbol + Magic Grid Positions              |
//+------------------------------------------------------------------+
struct GridPositionState
{
   bool                  valid;
   bool                  conflicting_directions;
   ENUM_SIGNAL_DIRECTION primary_direction;
   int                   primary_count;
   int                   opposite_count;
   double                anchor_volume;
   double                lowest_buy_price;
   double                highest_sell_price;
   double                total_primary_volume;
   datetime              last_open_time;

   void Reset()
   {
      valid                  = false;
      conflicting_directions = false;
      primary_direction      = DIR_NONE;
      primary_count          = 0;
      opposite_count         = 0;
      anchor_volume          = 0.0;
      lowest_buy_price       = 0.0;
      highest_sell_price     = 0.0;
      total_primary_volume   = 0.0;
      last_open_time         = 0;
   }
};

//+------------------------------------------------------------------+
//| CGridManager: Strict 1.0x Non-Martingale ATR Grid                |
//+------------------------------------------------------------------+
class CGridManager
{
private:
   long           m_magic_number;
   GridConfig     m_config;
   GridEvalResult m_last_eval;

   double NormalizeVolume(const double vol, const SymbolSpecInfo &spec) const
   {
      if(!spec.is_valid || spec.volume_step <= 0.0 || spec.volume_min <= 0.0)
         return 0.0;

      double steps = MathFloor((vol + 1e-12) / spec.volume_step);
      double norm  = steps * spec.volume_step;

      if(norm < spec.volume_min)
         return 0.0;
      if(spec.volume_max > 0.0 && norm > spec.volume_max)
         norm = spec.volume_max;

      return NormalizeDouble(norm, 8);
   }

   void ScanSymbolMagicPositions(const ENUM_SIGNAL_DIRECTION expected_primary,
                                 const bool hedge_active,
                                 GridPositionState &state) const
   {
      state.Reset();

      int total = PositionsTotal();
      int buy_cnt  = 0;
      int sell_cnt = 0;
      double first_buy_vol  = 0.0;
      double first_sell_vol = 0.0;
      datetime oldest_buy_time  = 0;
      datetime oldest_sell_time = 0;
      double sum_buy_vol  = 0.0;
      double sum_sell_vol = 0.0;

      for(int i = total - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;

         // Strict _Symbol + Magic filtering
         if(PositionGetString(POSITION_SYMBOL) != _Symbol)
            continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic_number)
            continue;

         long pos_type = PositionGetInteger(POSITION_TYPE);
         double vol    = PositionGetDouble(POSITION_VOLUME);
         double price  = PositionGetDouble(POSITION_PRICE_OPEN);
         datetime t    = (datetime)PositionGetInteger(POSITION_TIME);

         if(vol <= 0.0 || price <= 0.0)
            continue;

         if(t > state.last_open_time)
            state.last_open_time = t;

         if(pos_type == POSITION_TYPE_BUY)
         {
            buy_cnt++;
            sum_buy_vol += vol;
            if(state.lowest_buy_price == 0.0 || price < state.lowest_buy_price)
               state.lowest_buy_price = price;
            if(oldest_buy_time == 0 || t < oldest_buy_time)
            {
               oldest_buy_time = t;
               first_buy_vol   = vol;
            }
         }
         else if(pos_type == POSITION_TYPE_SELL)
         {
            sell_cnt++;
            sum_sell_vol += vol;
            if(state.highest_sell_price == 0.0 || price > state.highest_sell_price)
               state.highest_sell_price = price;
            if(oldest_sell_time == 0 || t < oldest_sell_time)
            {
               oldest_sell_time = t;
               first_sell_vol   = vol;
            }
         }
      }

      if(buy_cnt == 0 && sell_cnt == 0)
      {
         state.valid = true;
         state.primary_direction = DIR_NONE;
         return;
      }

      if(buy_cnt > 0 && sell_cnt > 0)
      {
         // Two-sided positions are only valid if hedge is explicitly active and expected_primary is known
         if(!hedge_active || expected_primary == DIR_NONE)
         {
            state.conflicting_directions = true;
            state.valid = false;
            return;
         }
      }

      ENUM_SIGNAL_DIRECTION resolved_dir = expected_primary;
      if(resolved_dir == DIR_NONE)
      {
         if(buy_cnt > 0 && sell_cnt == 0)
            resolved_dir = DIR_BUY;
         else if(sell_cnt > 0 && buy_cnt == 0)
            resolved_dir = DIR_SELL;
      }

      if(resolved_dir == DIR_BUY && buy_cnt > 0)
      {
         state.primary_direction    = DIR_BUY;
         state.primary_count        = buy_cnt;
         state.opposite_count       = sell_cnt;
         state.anchor_volume        = first_buy_vol;
         state.total_primary_volume = sum_buy_vol;
         state.valid                = (state.anchor_volume > 0.0 && state.lowest_buy_price > 0.0);
      }
      else if(resolved_dir == DIR_SELL && sell_cnt > 0)
      {
         state.primary_direction    = DIR_SELL;
         state.primary_count        = sell_cnt;
         state.opposite_count       = buy_cnt;
         state.anchor_volume        = first_sell_vol;
         state.total_primary_volume = sum_sell_vol;
         state.valid                = (state.anchor_volume > 0.0 && state.highest_sell_price > 0.0);
      }
      else
      {
         state.valid = false;
      }
   }

public:
   CGridManager()
   {
      m_magic_number = OB_DEFAULT_MAGIC_NUMBER;
      m_config.Reset();
      m_last_eval.Reset();
   }

   void Init(const long magic_number, const GridConfig &cfg)
   {
      m_magic_number = magic_number;
      m_config       = cfg;
      m_config.Sanitize();
      m_last_eval.Reset();
      m_last_eval.max_levels = m_config.max_levels;
      m_last_eval.status     = (m_config.enabled ? STATUS_ACTIVE : STATUS_INACTIVE);
   }

   void UpdateConfig(const GridConfig &cfg)
   {
      m_config = cfg;
      m_config.Sanitize();
      m_last_eval.max_levels = m_config.max_levels;
   }

   void SetEnabled(const bool enabled)
   {
      m_config.enabled = enabled;
      if(!enabled)
      {
         m_last_eval.should_add = false;
         m_last_eval.status     = STATUS_INACTIVE;
         m_last_eval.block_code = "GRID_DISABLED";
         m_last_eval.reason     = "Grid recovery is OFF";
      }
   }

   bool IsEnabled() const { return m_config.enabled; }
   GridConfig GetConfig() const { return m_config; }
   GridEvalResult GetLastEval() const { return m_last_eval; }

   //+------------------------------------------------------------------+
   //| Evaluate whether a single 1.0x ATR-spaced grid addition is valid |
   //| Caller MUST still pass RiskGate before submitting any order.     |
   //+------------------------------------------------------------------+
   GridEvalResult Evaluate(const SymbolSpecInfo &spec,
                           const AssetProfileConfig &profile,
                           const BasketSummary &basket,
                           const ENUM_TRADING_MODE trading_mode,
                           const bool new_entries_allowed,
                           const bool safe_mode,
                           const ENUM_DD_BAND dd_band,
                           const ENUM_REGIME_TYPE regime,
                           const bool strong_opposing_trend,
                           const double bid,
                           const double ask,
                           const double atr_points,
                           const double gap_points,
                           const int quote_age_sec,
                           const int max_quote_age_sec,
                           const double free_margin,
                           const double margin_level)
   {
      GridEvalResult res;
      res.Reset();
      res.max_levels   = m_config.max_levels;
      res.evaluated_at = TimeTradeServer();

      // 1. Optional & OFF by default
      if(!m_config.enabled)
      {
         res.status     = STATUS_INACTIVE;
         res.block_code = "GRID_DISABLED";
         res.reason     = "Grid recovery is disabled";
         m_last_eval    = res;
         return res;
      }

      // 2. Trading mode / Safe mode / New entries gate
      if(safe_mode || trading_mode == MODE_SCAN_ONLY || !new_entries_allowed)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = (safe_mode ? "SAFE_MODE" : "ENTRIES_DISABLED");
         res.reason     = "Grid blocked by Safe Mode, SCAN_ONLY, or New Entries OFF";
         m_last_eval    = res;
         return res;
      }

      // 3. Symbol spec validation
      if(!spec.is_valid || spec.point <= 0.0 || spec.volume_step <= 0.0 ||
         spec.trade_mode == SYMBOL_TRADE_MODE_DISABLED ||
         spec.trade_mode == SYMBOL_TRADE_MODE_CLOSEONLY)
      {
         res.status     = STATUS_ERROR;
         res.block_code = "INVALID_SPEC";
         res.reason     = "Invalid symbol specification or trade mode";
         m_last_eval    = res;
         return res;
      }

      // 4. Quote validity & freshness
      if(bid <= 0.0 || ask <= 0.0 || ask < bid || quote_age_sec > max_quote_age_sec)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "STALE_QUOTE";
         res.reason     = "Stale or invalid market quote";
         m_last_eval    = res;
         return res;
      }

      // 5. Drawdown Defense / Critical / Emergency block
      if(dd_band >= DD_DEFENSE)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "DD_DEFENSE_BLOCK";
         res.reason     = "Grid blocked in DD " + DDBandToString(dd_band);
         m_last_eval    = res;
         return res;
      }

      // 6. Basket loss / risk cap
      if(basket.basket_dd_pct >= m_config.max_basket_dd_pct)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "BASKET_DD_CAP";
         res.reason     = "Basket DD cap reached";
         m_last_eval    = res;
         return res;
      }

      // 7. Abnormal volatility / spread / gap protection
      if(regime == REGIME_ABNORMAL || regime == REGIME_UNKNOWN || regime == REGIME_HIGH_VOLATILITY)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "ABNORMAL_REGIME";
         res.reason     = "Grid blocked in regime " + RegimeToString(regime);
         m_last_eval    = res;
         return res;
      }

      if(atr_points <= 0.0)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "INVALID_ATR";
         res.reason     = "ATR unavailable or non-positive";
         m_last_eval    = res;
         return res;
      }

      double spread_points = (ask - bid) / spec.point;
      double max_spread    = (profile.validated && profile.max_spread_points > 0.0)
                             ? profile.max_spread_points
                             : m_config.max_spread_points;
      double max_spr_ratio = (profile.validated && profile.max_spread_atr_ratio > 0.0)
                             ? MathMin(m_config.max_spread_atr_ratio, profile.max_spread_atr_ratio)
                             : m_config.max_spread_atr_ratio;

      if(spread_points > max_spread || (spread_points / atr_points) > max_spr_ratio)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "ABNORMAL_SPREAD";
         res.reason     = "Spread exceeds grid safety threshold";
         m_last_eval    = res;
         return res;
      }

      if(gap_points > (atr_points * m_config.max_gap_atr_mult))
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "ABNORMAL_GAP";
         res.reason     = "Abnormal price gap detected";
         m_last_eval    = res;
         return res;
      }

      // 8. Scan actual _Symbol + Magic positions
      GridPositionState pos_state;
      ScanSymbolMagicPositions(basket.primary_direction, basket.hedge_active, pos_state);

      if(pos_state.conflicting_directions || !pos_state.valid)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "INVALID_STATE";
         res.reason     = "Invalid or conflicting position state";
         m_last_eval    = res;
         return res;
      }

      if(pos_state.primary_count == 0 || pos_state.primary_direction == DIR_NONE)
      {
         res.status     = STATUS_ACTIVE;
         res.block_code = "NO_PRIMARY";
         res.reason     = "No active primary position for grid";
         m_last_eval    = res;
         return res;
      }

      res.direction      = pos_state.primary_direction;
      res.current_levels = pos_state.primary_count;

      // 9. Finite max additions check
      if(pos_state.primary_count >= m_config.max_levels)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "MAX_GRID_LEVELS";
         res.reason     = "Max grid levels reached";
         m_last_eval    = res;
         return res;
      }

      // 10. Strong opposing trend block
      if(strong_opposing_trend ||
         (pos_state.primary_direction == DIR_BUY  && regime == REGIME_BEAR_TREND) ||
         (pos_state.primary_direction == DIR_SELL && regime == REGIME_BULL_TREND))
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "OPPOSING_TREND";
         res.reason     = "Grid blocked against strong opposing trend";
         m_last_eval    = res;
         return res;
      }

      // 11. Cooldown check
      if(m_config.min_cooldown_sec > 0 && pos_state.last_open_time > 0)
      {
         if((TimeTradeServer() - pos_state.last_open_time) < m_config.min_cooldown_sec)
         {
            res.status     = STATUS_ACTIVE;
            res.block_code = "COOLDOWN";
            res.reason     = "Grid addition cooldown active";
            m_last_eval    = res;
            return res;
         }
      }

      // 12. ATR-based spacing check
      double atr_mult = m_config.spacing_atr_mult;
      if(profile.validated && profile.grid_spacing_atr_mult > atr_mult)
         atr_mult = profile.grid_spacing_atr_mult;

      double required_dist = (atr_points * spec.point) * atr_mult;
      double actual_dist   = 0.0;
      double ref_price     = 0.0;
      double entry_price   = 0.0;
      ENUM_ORDER_TYPE order_type = ORDER_TYPE_BUY;

      if(pos_state.primary_direction == DIR_BUY)
      {
         ref_price   = pos_state.lowest_buy_price;
         entry_price = ask;
         actual_dist = ref_price - entry_price;
         order_type  = ORDER_TYPE_BUY;
      }
      else
      {
         ref_price   = pos_state.highest_sell_price;
         entry_price = bid;
         actual_dist = entry_price - ref_price;
         order_type  = ORDER_TYPE_SELL;
      }

      res.reference_price   = ref_price;
      res.required_distance = required_dist;
      res.actual_distance   = actual_dist;

      if(actual_dist < required_dist)
      {
         res.status     = STATUS_ACTIVE;
         res.block_code = "SPACING_WAIT";
         res.reason     = "Adverse move below ATR grid spacing";
         m_last_eval    = res;
         return res;
      }

      // 13. Strict 1.0x volume (no Martingale) & margin pre-check
      double raw_vol  = pos_state.anchor_volume * OB_GRID_MULTIPLIER_STRICT;
      double norm_vol = NormalizeVolume(raw_vol, spec);
      if(norm_vol <= 0.0)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "INVALID_VOLUME";
         res.reason     = "Normalized 1.0x grid volume invalid";
         m_last_eval    = res;
         return res;
      }

      double est_margin = 0.0;
      if(!OrderCalcMargin(order_type, _Symbol, norm_vol, entry_price, est_margin) || est_margin <= 0.0)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "MARGIN_CALC_FAIL";
         res.reason     = "OrderCalcMargin failed for grid addition";
         m_last_eval    = res;
         return res;
      }

      if(free_margin < est_margin || (margin_level > 0.0 && margin_level < m_config.min_margin_level_pct))
      {
         res.status           = STATUS_BLOCKED;
         res.estimated_margin = est_margin;
         res.block_code       = "INSUFFICIENT_MARGIN";
         res.reason           = "Insufficient free margin or margin level for grid";
         m_last_eval          = res;
         return res;
      }

      // Candidate ready — still requires independent RiskGate approval
      res.should_add         = true;
      res.status             = STATUS_ACTIVE;
      res.target_volume      = norm_vol;
      res.estimated_margin   = est_margin;
      res.block_code         = "NONE";
      res.reason             = "Grid 1.0x candidate ready (pending RiskGate)";
      res.requires_risk_gate = true;
      res.risk_gate_passed   = false;

      m_last_eval = res;
      return res;
   }

   //+------------------------------------------------------------------+
   //| Enforce RiskGate approval before any grid order execution        |
   //+------------------------------------------------------------------+
   void ApplyRiskGate(GridEvalResult &eval, const RiskGateResult &rg)
   {
      if(!eval.should_add)
         return;

      if(!rg.passed || rg.allowed_volume <= 0.0)
      {
         eval.should_add       = false;
         eval.risk_gate_passed = false;
         eval.status           = STATUS_BLOCKED;
         eval.block_code       = rg.block_code;
         eval.reason           = "RiskGate blocked grid: " + rg.reason;
         m_last_eval           = eval;
         return;
      }

      // Never exceed 1.0x target volume even if RiskGate allows more
      if(rg.allowed_volume < eval.target_volume)
         eval.target_volume = rg.allowed_volume;

      eval.risk_gate_passed = true;
      eval.reason           = "Grid 1.0x approved by RiskGate";
      m_last_eval           = eval;
   }
};
//=== END BUNDLED: Include/Recovery/Grid.mqh ===

//=== BEGIN BUNDLED: Include/Recovery/Hedge.mqh ===
//+------------------------------------------------------------------+
//|                                                        Hedge.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Optional Cost-Aware Exposure-Reducing Hedge Recovery        |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Hedge Action Enum                                                |
//+------------------------------------------------------------------+
enum ENUM_HEDGE_ACTION
{
   HEDGE_ACTION_NONE = 0,
   HEDGE_ACTION_OPEN,
   HEDGE_ACTION_REDUCE,
   HEDGE_ACTION_CLOSE
};

//+------------------------------------------------------------------+
//| Hedge Configuration                                              |
//+------------------------------------------------------------------+
struct HedgeConfig
{
   bool   enabled;
   double max_hedge_ratio;               // Max hedge_vol / primary_vol (0.10 .. 1.00)
   double trigger_basket_dd_pct;         // Min basket DD % before considering hedge
   double exit_basket_dd_pct;            // Basket DD % below which hedge can exit in normal regime
   double risk_horizon_atr_mult;         // Adverse move horizon in ATRs for risk-reduction proof
   double assumed_commission_per_lot;    // Fallback round-trip commission per lot (account currency)
   double expected_hold_days;            // Expected hedge hold days for swap cost buffer
   double min_net_risk_reduction_money;  // Minimum net risk reduction after costs (> 0)
   double min_margin_level_pct;          // Minimum post-hedge margin level (%)

   void Reset()
   {
      enabled                      = OB_DEFAULT_HEDGE_ENABLED; // false by default
      max_hedge_ratio              = 0.50;
      trigger_basket_dd_pct        = 1.50;
      exit_basket_dd_pct           = 0.50;
      risk_horizon_atr_mult        = 2.00;
      assumed_commission_per_lot   = 7.00;
      expected_hold_days           = 1.00;
      min_net_risk_reduction_money = 0.01;
      min_margin_level_pct         = 200.0;
   }

   void Sanitize()
   {
      if(max_hedge_ratio < 0.10) max_hedge_ratio = 0.10;
      if(max_hedge_ratio > 1.00) max_hedge_ratio = 1.00;

      if(trigger_basket_dd_pct < 0.25)  trigger_basket_dd_pct = 0.25;
      if(trigger_basket_dd_pct > 20.0)  trigger_basket_dd_pct = 20.0;

      if(exit_basket_dd_pct < 0.0)   exit_basket_dd_pct = 0.0;
      if(exit_basket_dd_pct >= trigger_basket_dd_pct)
         exit_basket_dd_pct = trigger_basket_dd_pct * 0.5;

      if(risk_horizon_atr_mult < 0.5) risk_horizon_atr_mult = 0.5;
      if(risk_horizon_atr_mult > 5.0) risk_horizon_atr_mult = 5.0;

      if(assumed_commission_per_lot < 0.0) assumed_commission_per_lot = 0.0;
      if(expected_hold_days < 0.0)         expected_hold_days = 0.0;
      if(min_net_risk_reduction_money < 0.0) min_net_risk_reduction_money = 0.0;
      if(min_margin_level_pct < 100.0)       min_margin_level_pct = 100.0;
   }
};

//+------------------------------------------------------------------+
//| Hedge Evaluation Result                                          |
//+------------------------------------------------------------------+
struct HedgeEvalResult
{
   ENUM_HEDGE_ACTION     action;
   ENUM_SYSTEM_STATUS    status;
   ENUM_SIGNAL_DIRECTION hedge_direction;
   double                target_volume;          // Volume to open, reduce by, or close
   double                suggested_sl;           // Deterministic hard SL for new hedge
   double                current_hedge_volume;
   double                current_hedge_ratio;
   double                net_exposure_volume;    // Signed net volume (buy - sell)
   double                exposure_money_1atr;    // Normalized account-currency exposure per 1 ATR
   double                gross_risk_reduction;   // Account currency risk reduced
   double                estimated_spread_cost;
   double                estimated_comm_cost;
   double                estimated_swap_cost;
   double                net_risk_reduction;     // gross_risk_reduction - total_costs
   double                estimated_margin;
   string                block_code;
   string                reason;
   bool                  requires_risk_gate;
   bool                  risk_gate_passed;
   datetime              evaluated_at;

   void Reset()
   {
      action                = HEDGE_ACTION_NONE;
      status                = STATUS_INACTIVE;
      hedge_direction       = DIR_NONE;
      target_volume         = 0.0;
      suggested_sl          = 0.0;
      current_hedge_volume  = 0.0;
      current_hedge_ratio   = 0.0;
      net_exposure_volume   = 0.0;
      exposure_money_1atr   = 0.0;
      gross_risk_reduction  = 0.0;
      estimated_spread_cost = 0.0;
      estimated_comm_cost   = 0.0;
      estimated_swap_cost   = 0.0;
      net_risk_reduction    = 0.0;
      estimated_margin      = 0.0;
      block_code            = "NONE";
      reason                = "";
      requires_risk_gate    = false;
      risk_gate_passed      = false;
      evaluated_at          = 0;
   }
};

//+------------------------------------------------------------------+
//| Internal _Symbol + Magic Exposure Snapshot                       |
//+------------------------------------------------------------------+
struct HedgeExposureSnapshot
{
   int                   buy_count;
   int                   sell_count;
   double                buy_volume;
   double                sell_volume;
   double                net_volume;
   double                net_floating_pnl;
   double                observed_comm_per_lot;
   ENUM_SIGNAL_DIRECTION oldest_primary_dir;

   void Reset()
   {
      buy_count             = 0;
      sell_count            = 0;
      buy_volume            = 0.0;
      sell_volume           = 0.0;
      net_volume            = 0.0;
      net_floating_pnl      = 0.0;
      observed_comm_per_lot = 0.0;
      oldest_primary_dir    = DIR_NONE;
   }
};

//+------------------------------------------------------------------+
//| CHedgeManager: Hedging-Mode Only, Cost-Aware Exposure Reducer    |
//+------------------------------------------------------------------+
class CHedgeManager
{
private:
   long            m_magic_number;
   HedgeConfig     m_config;
   HedgeEvalResult m_last_eval;
   long            m_comm_pos_ids[];
   double          m_comm_pos_vols[];
   double          m_comm_pos_vals[];
   int             m_comm_cache_count;

   double NormalizeVolume(const double vol, const SymbolSpecInfo &spec) const
   {
      if(!spec.is_valid || spec.volume_step <= 0.0 || spec.volume_min <= 0.0)
         return 0.0;

      double steps = MathFloor((vol + 1e-12) / spec.volume_step);
      double norm  = steps * spec.volume_step;

      if(norm < spec.volume_min)
         return 0.0;
      if(spec.volume_max > 0.0 && norm > spec.volume_max)
         norm = spec.volume_max;

      return NormalizeDouble(norm, 8);
   }

   double CalcMoneyForMove(const ENUM_ORDER_TYPE order_type,
                           const double volume,
                           const double price_from,
                           const double price_to,
                           const SymbolSpecInfo &spec) const
   {
      if(volume <= 0.0 || price_from <= 0.0 || price_to <= 0.0)
         return 0.0;

      double profit = 0.0;
      if(OrderCalcProfit(order_type, _Symbol, volume, price_from, price_to, profit))
         return MathAbs(profit);

      // Fallback using tick_value / tick_size
      if(spec.tick_size > 0.0 && spec.tick_value > 0.0)
         return MathAbs(price_to - price_from) / spec.tick_size * spec.tick_value * volume;

      return 0.0;
   }

   double EstimateSwapCostMoney(const ENUM_SIGNAL_DIRECTION hedge_dir,
                                const double volume,
                                const double price,
                                const SymbolSpecInfo &spec) const
   {
      if(volume <= 0.0 || m_config.expected_hold_days <= 0.0)
         return 0.0;

      double swap_val = (hedge_dir == DIR_BUY)
                        ? SymbolInfoDouble(_Symbol, SYMBOL_SWAP_LONG)
                        : SymbolInfoDouble(_Symbol, SYMBOL_SWAP_SHORT);

      // Only treat negative swap as a cost; never justify a hedge on positive swap
      if(swap_val >= 0.0)
         return 0.0;

      long swap_mode = SymbolInfoInteger(_Symbol, SYMBOL_SWAP_MODE);
      double daily_cost = 0.0;

      if(swap_mode == SYMBOL_SWAP_MODE_POINTS)
      {
         double point_val = (spec.tick_size > 0.0 && spec.tick_value > 0.0)
                            ? (spec.point / spec.tick_size) * spec.tick_value
                            : 0.0;
         daily_cost = MathAbs(swap_val) * point_val * volume;
      }
      else if(swap_mode == SYMBOL_SWAP_MODE_CURRENCY_SYMBOL ||
              swap_mode == SYMBOL_SWAP_MODE_CURRENCY_DEPOSIT ||
              swap_mode == SYMBOL_SWAP_MODE_CURRENCY_MARGIN)
      {
         daily_cost = MathAbs(swap_val) * volume;
      }
      else if(swap_mode == SYMBOL_SWAP_MODE_INTEREST_CURRENT ||
              swap_mode == SYMBOL_SWAP_MODE_INTEREST_OPEN)
      {
         double notional = volume * spec.contract_size * price;
         daily_cost = (notional * (MathAbs(swap_val) / 100.0)) / 360.0;
      }

      return daily_cost * m_config.expected_hold_days;
   }

   double CalcPositionDealCommission(const long pos_id) const
   {
      if(pos_id <= 0 || !HistorySelectByPosition(pos_id))
         return 0.0;

      double comm = 0.0;
      int deals = HistoryDealsTotal();
      for(int d = 0; d < deals; d++)
      {
         ulong deal_ticket = HistoryDealGetTicket(d);
         if(deal_ticket > 0)
            comm += HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION);
      }
      return comm;
   }

   double GetCachedPositionCommission(const long pos_id, const double vol)
   {
      if(pos_id <= 0)
         return 0.0;

      for(int i = 0; i < m_comm_cache_count; i++)
      {
         if(m_comm_pos_ids[i] == pos_id && MathAbs(m_comm_pos_vols[i] - vol) < 1e-9)
            return m_comm_pos_vals[i];
      }

      const double comm = CalcPositionDealCommission(pos_id);

      for(int i = 0; i < m_comm_cache_count; i++)
      {
         if(m_comm_pos_ids[i] == pos_id)
         {
            m_comm_pos_vols[i] = vol;
            m_comm_pos_vals[i] = comm;
            return comm;
         }
      }

      const int cap = ArraySize(m_comm_pos_ids);
      if(m_comm_cache_count >= cap)
      {
         const int new_cap = (cap <= 0) ? 16 : (cap * 2);
         ArrayResize(m_comm_pos_ids, new_cap);
         ArrayResize(m_comm_pos_vols, new_cap);
         ArrayResize(m_comm_pos_vals, new_cap);
      }
      m_comm_pos_ids[m_comm_cache_count]  = pos_id;
      m_comm_pos_vols[m_comm_cache_count] = vol;
      m_comm_pos_vals[m_comm_cache_count] = comm;
      m_comm_cache_count++;
      return comm;
   }

   void ScanSymbolMagicExposure(HedgeExposureSnapshot &snap)
   {
      snap.Reset();
      int total = PositionsTotal();
      if(total <= 0)
      {
         m_comm_cache_count = 0;
         return;
      }

      double total_comm = 0.0;
      double total_vol  = 0.0;

      long   pos_ids[];
      double pos_vols[];
      ArrayResize(pos_ids, total);
      ArrayResize(pos_vols, total);
      int  pos_id_count = 0;
      datetime oldest_primary_time = 0;

      for(int i = total - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;

         // Strict _Symbol + Magic filtering
         if(PositionGetString(POSITION_SYMBOL) != _Symbol)
            continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic_number)
            continue;

         long pos_type = PositionGetInteger(POSITION_TYPE);
         long pos_id   = PositionGetInteger(POSITION_IDENTIFIER);
         double vol    = PositionGetDouble(POSITION_VOLUME);
         double prof   = PositionGetDouble(POSITION_PROFIT);
         double swap   = PositionGetDouble(POSITION_SWAP);
         datetime ot   = (datetime)PositionGetInteger(POSITION_TIME);
         string cmt    = PositionGetString(POSITION_COMMENT);

         if(vol <= 0.0)
            continue;

         if(StringFind(cmt, "OB_HEDGE") < 0)
         {
            if(oldest_primary_time == 0 || ot < oldest_primary_time)
            {
               oldest_primary_time     = ot;
               snap.oldest_primary_dir = (pos_type == POSITION_TYPE_BUY) ? DIR_BUY : DIR_SELL;
            }
         }

         if(pos_type == POSITION_TYPE_BUY)
         {
            snap.buy_count++;
            snap.buy_volume += vol;
         }
         else if(pos_type == POSITION_TYPE_SELL)
         {
            snap.sell_count++;
            snap.sell_volume += vol;
         }

         snap.net_floating_pnl += (prof + swap);
         total_vol += vol;

         if(pos_id > 0)
         {
            pos_ids[pos_id_count]  = pos_id;
            pos_vols[pos_id_count] = vol;
            pos_id_count++;
         }
      }

      if(pos_id_count == 0)
         m_comm_cache_count = 0;

      for(int j = 0; j < pos_id_count; j++)
      {
         double comm = GetCachedPositionCommission(pos_ids[j], pos_vols[j]);
         snap.net_floating_pnl += comm;
         total_comm += MathAbs(comm);
      }

      snap.net_volume = snap.buy_volume - snap.sell_volume;
      if(total_vol > 0.0 && total_comm > 0.0)
         snap.observed_comm_per_lot = (total_comm / total_vol) * 2.0; // Round-trip estimate
   }

public:
   CHedgeManager()
   {
      m_magic_number     = OB_DEFAULT_MAGIC_NUMBER;
      m_comm_cache_count = 0;
      m_config.Reset();
      m_last_eval.Reset();
   }

   void Init(const long magic_number, const HedgeConfig &cfg)
   {
      m_magic_number     = magic_number;
      m_comm_cache_count = 0;
      m_config           = cfg;
      m_config.Sanitize();
      m_last_eval.Reset();
      m_last_eval.status = (m_config.enabled ? STATUS_ACTIVE : STATUS_INACTIVE);
   }

   void UpdateConfig(const HedgeConfig &cfg)
   {
      m_config = cfg;
      m_config.Sanitize();
   }

   void SetEnabled(const bool enabled)
   {
      m_config.enabled = enabled;
      if(!enabled)
      {
         m_last_eval.action     = HEDGE_ACTION_NONE;
         m_last_eval.status     = STATUS_INACTIVE;
         m_last_eval.block_code = "HEDGE_DISABLED";
         m_last_eval.reason     = "Hedge recovery is OFF";
      }
   }

   bool IsEnabled() const { return m_config.enabled; }
   HedgeConfig GetConfig() const { return m_config; }
   HedgeEvalResult GetLastEval() const { return m_last_eval; }

   //+------------------------------------------------------------------+
   //| Evaluate Hedge Open / Reduce / Close                             |
   //+------------------------------------------------------------------+
   HedgeEvalResult Evaluate(const SymbolSpecInfo &spec,
                            const BasketSummary &basket,
                            const ENUM_TRADING_MODE trading_mode,
                            const bool safe_mode,
                            const ENUM_DD_BAND dd_band,
                            const ENUM_REGIME_TYPE regime,
                            const double bid,
                            const double ask,
                            const double atr_points,
                            const int quote_age_sec,
                            const int max_quote_age_sec,
                            const double free_margin,
                            const double margin_level)
   {
      HedgeEvalResult res;
      res.Reset();
      res.evaluated_at = TimeCurrent();

      // 1. Require RETAIL_HEDGING margin mode (netting is distinct & blocked)
      if(spec.margin_mode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      {
         res.status     = STATUS_NOT_AVAILABLE;
         res.block_code = "NETTING_MODE_UNSUPPORTED";
         res.reason     = "Hedge requires ACCOUNT_MARGIN_MODE_RETAIL_HEDGING";
         m_last_eval    = res;
         return res;
      }

      // 2. Scan actual _Symbol + Magic positions
      HedgeExposureSnapshot snap;
      ScanSymbolMagicExposure(snap);

      res.net_exposure_volume = snap.net_volume;

      ENUM_SIGNAL_DIRECTION primary_dir = basket.primary_direction;
      if(primary_dir == DIR_NONE)
         primary_dir = snap.oldest_primary_dir;
      if(primary_dir == DIR_NONE)
      {
         if(snap.buy_volume > snap.sell_volume)      primary_dir = DIR_BUY;
         else if(snap.sell_volume > snap.buy_volume) primary_dir = DIR_SELL;
      }

      double primary_vol = 0.0;
      double hedge_vol   = 0.0;
      ENUM_SIGNAL_DIRECTION hedge_dir = DIR_NONE;

      if(primary_dir == DIR_BUY)
      {
         primary_vol = snap.buy_volume;
         hedge_vol   = snap.sell_volume;
         hedge_dir   = DIR_SELL;
      }
      else if(primary_dir == DIR_SELL)
      {
         primary_vol = snap.sell_volume;
         hedge_vol   = snap.buy_volume;
         hedge_dir   = DIR_BUY;
      }

      res.current_hedge_volume = hedge_vol;
      res.current_hedge_ratio  = (primary_vol > 0.0) ? (hedge_vol / primary_vol) : 0.0;
      res.hedge_direction      = hedge_dir;

      // Normalized 1-ATR exposure in account currency
      if(spec.is_valid && spec.point > 0.0 && atr_points > 0.0 && bid > 0.0 && MathAbs(snap.net_volume) > 0.0)
      {
         double atr_price = atr_points * spec.point;
         ENUM_ORDER_TYPE exp_type = (snap.net_volume > 0.0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
         res.exposure_money_1atr = CalcMoneyForMove(exp_type, MathAbs(snap.net_volume), bid, bid + atr_price, spec);
      }

      // 3. Exit / Reduction checks (allowed even if hedge toggle was turned off while hedge is open)
      if(hedge_vol > 0.0)
      {
         // 3a. Orphan hedge (primary closed, hedge remains) -> close immediately
         if(primary_vol <= 0.0)
         {
            res.action             = HEDGE_ACTION_CLOSE;
            res.status             = STATUS_ACTIVE;
            res.target_volume      = hedge_vol;
            res.requires_risk_gate = false;
            res.block_code         = "NONE";
            res.reason             = "Orphan hedge detected without primary exposure";
            m_last_eval            = res;
            return res;
         }

         // 3b. Basket recovered to net profit/breakeven -> close hedge
         if(snap.net_floating_pnl >= 0.0 || basket.basket_pnl >= 0.0)
         {
            res.action             = HEDGE_ACTION_CLOSE;
            res.status             = STATUS_ACTIVE;
            res.target_volume      = hedge_vol;
            res.requires_risk_gate = false;
            res.block_code         = "NONE";
            res.reason             = "Basket recovered to breakeven/profit; closing hedge";
            m_last_eval            = res;
            return res;
         }

         // 3c. DD normalized and regime aligned with primary -> close hedge
         bool regime_aligned = ((primary_dir == DIR_BUY  && regime == REGIME_BULL_TREND) ||
                                (primary_dir == DIR_SELL && regime == REGIME_BEAR_TREND));
         if(dd_band == DD_NORMAL && basket.basket_dd_pct <= m_config.exit_basket_dd_pct && regime_aligned)
         {
            res.action             = HEDGE_ACTION_CLOSE;
            res.status             = STATUS_ACTIVE;
            res.target_volume      = hedge_vol;
            res.requires_risk_gate = false;
            res.block_code         = "NONE";
            res.reason             = "DD normalized and trend aligned; closing hedge";
            m_last_eval            = res;
            return res;
         }

         // 3d. Hedge exceeds max_hedge_ratio (e.g. after partial primary close) -> reduce excess
         double max_allowed_hedge = NormalizeVolume(primary_vol * m_config.max_hedge_ratio, spec);
         if(hedge_vol > max_allowed_hedge + spec.volume_step * 0.5)
         {
            double reduce_by = NormalizeVolume(hedge_vol - max_allowed_hedge, spec);
            if(reduce_by > 0.0)
            {
               res.action             = HEDGE_ACTION_REDUCE;
               res.status             = STATUS_ACTIVE;
               res.target_volume      = reduce_by;
               res.requires_risk_gate = false;
               res.block_code         = "NONE";
               res.reason             = "Reducing hedge to enforce max_hedge_ratio";
               m_last_eval            = res;
               return res;
            }
         }

         // Duplicate prevention: hedge already active and within bounds
         res.status     = STATUS_ACTIVE;
         res.block_code = "HEDGE_ALREADY_ACTIVE";
         res.reason     = "Hedge already active; duplicate blocked";
         m_last_eval    = res;
         return res;
      }

      // 4. Optional & OFF by default for opening new hedges
      if(!m_config.enabled)
      {
         res.status     = STATUS_INACTIVE;
         res.block_code = "HEDGE_DISABLED";
         res.reason     = "Hedge recovery is disabled";
         m_last_eval    = res;
         return res;
      }

      // 5. Mode / SafeMode / Spec / Quote gates
      if(safe_mode || trading_mode == MODE_SCAN_ONLY)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = (safe_mode ? "SAFE_MODE" : "SCAN_ONLY");
         res.reason     = "New hedge blocked by Safe Mode or SCAN_ONLY";
         m_last_eval    = res;
         return res;
      }

      if(!spec.is_valid || spec.point <= 0.0 || spec.volume_step <= 0.0 ||
         spec.trade_mode == SYMBOL_TRADE_MODE_DISABLED ||
         spec.trade_mode == SYMBOL_TRADE_MODE_CLOSEONLY)
      {
         res.status     = STATUS_ERROR;
         res.block_code = "INVALID_SPEC";
         res.reason     = "Invalid symbol specification or trade mode";
         m_last_eval    = res;
         return res;
      }

      if(bid <= 0.0 || ask <= 0.0 || ask < bid || quote_age_sec > max_quote_age_sec || atr_points <= 0.0)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "STALE_QUOTE_OR_ATR";
         res.reason     = "Stale quote or invalid ATR";
         m_last_eval    = res;
         return res;
      }

      if(regime == REGIME_ABNORMAL)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "ABNORMAL_REGIME";
         res.reason     = "Hedge open blocked in ABNORMAL regime";
         m_last_eval    = res;
         return res;
      }

      // 6. Require active directional exposure & drawdown trigger
      if(primary_dir == DIR_NONE || MathAbs(snap.net_volume) <= 0.0)
      {
         res.status     = STATUS_ACTIVE;
         res.block_code = "NO_EXPOSURE";
         res.reason     = "No net exposure to hedge";
         m_last_eval    = res;
         return res;
      }

      if(basket.basket_dd_pct < m_config.trigger_basket_dd_pct && dd_band == DD_NORMAL)
      {
         res.status     = STATUS_ACTIVE;
         res.block_code = "DD_BELOW_TRIGGER";
         res.reason     = "Basket DD below hedge trigger threshold";
         m_last_eval    = res;
         return res;
      }

      // 7. Compute candidate hedge volume capped by max_hedge_ratio and net_volume
      double max_ratio_vol = MathAbs(snap.net_volume) * m_config.max_hedge_ratio;
      double candidate_vol = NormalizeVolume(MathMin(max_ratio_vol, MathAbs(snap.net_volume)), spec);
      if(candidate_vol <= 0.0)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "VOLUME_TOO_SMALL";
         res.reason     = "Candidate hedge volume below SYMBOL_VOLUME_MIN";
         m_last_eval    = res;
         return res;
      }

      // 8. Cost-aware risk reduction proof (spread + commission + swap + margin)
      ENUM_ORDER_TYPE hedge_order_type = (hedge_dir == DIR_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double entry_price = (hedge_dir == DIR_BUY) ? ask : bid;
      double horizon_move = (atr_points * spec.point) * m_config.risk_horizon_atr_mult;

      double gross_red = CalcMoneyForMove(hedge_order_type, candidate_vol, entry_price, entry_price + horizon_move, spec);
      double spr_cost  = CalcMoneyForMove(hedge_order_type, candidate_vol, bid, ask, spec);

      double comm_per_lot = (snap.observed_comm_per_lot > 0.0)
                            ? snap.observed_comm_per_lot
                            : m_config.assumed_commission_per_lot;
      double comm_cost = comm_per_lot * candidate_vol;
      double swap_cost = EstimateSwapCostMoney(hedge_dir, candidate_vol, entry_price, spec);
      double total_cost = spr_cost + comm_cost + swap_cost;
      double net_red    = gross_red - total_cost;

      res.gross_risk_reduction  = gross_red;
      res.estimated_spread_cost = spr_cost;
      res.estimated_comm_cost   = comm_cost;
      res.estimated_swap_cost   = swap_cost;
      res.net_risk_reduction    = net_red;

      if(net_red <= m_config.min_net_risk_reduction_money)
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "COST_EXCEEDS_REDUCTION";
         res.reason     = "Hedge does not demonstrably reduce risk after costs";
         m_last_eval    = res;
         return res;
      }

      // 9. Margin check
      double est_margin = 0.0;
      if(!OrderCalcMargin(hedge_order_type, _Symbol, candidate_vol, entry_price, est_margin))
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "MARGIN_CALC_FAIL";
         res.reason     = "OrderCalcMargin failed for hedge";
         m_last_eval    = res;
         return res;
      }

      res.estimated_margin = est_margin;
      if(free_margin < est_margin || (margin_level > 0.0 && margin_level < m_config.min_margin_level_pct))
      {
         res.status     = STATUS_BLOCKED;
         res.block_code = "INSUFFICIENT_MARGIN";
         res.reason     = "Insufficient margin for hedge";
         m_last_eval    = res;
         return res;
      }

      // Candidate hedge approved by cost/risk check — compute hard SL & require RiskGate
      const double sl_dist_pts = MathMax(atr_points * 2.5, (double)(spec.stops_level + 10));
      double sl_raw = (hedge_dir == DIR_BUY)
                      ? (entry_price - sl_dist_pts * spec.point)
                      : (entry_price + sl_dist_pts * spec.point);
      if(spec.tick_size > 0.0)
         sl_raw = NormalizeDouble(MathRound(sl_raw / spec.tick_size) * spec.tick_size, spec.digits);
      else
         sl_raw = NormalizeDouble(sl_raw, spec.digits);

      res.action             = HEDGE_ACTION_OPEN;
      res.status             = STATUS_ACTIVE;
      res.target_volume      = candidate_vol;
      res.suggested_sl       = sl_raw;
      res.block_code         = "NONE";
      res.reason             = "Hedge candidate reduces net risk (pending RiskGate)";
      res.requires_risk_gate = true;
      res.risk_gate_passed   = false;

      m_last_eval = res;
      return res;
   }

   //+------------------------------------------------------------------+
   //| Enforce RiskGate approval before opening a new hedge             |
   //+------------------------------------------------------------------+
   void ApplyRiskGate(HedgeEvalResult &eval, const RiskGateResult &rg)
   {
      if(eval.action != HEDGE_ACTION_OPEN)
         return;

      if(!rg.passed || rg.allowed_volume <= 0.0)
      {
         eval.action           = HEDGE_ACTION_NONE;
         eval.risk_gate_passed = false;
         eval.status           = STATUS_BLOCKED;
         eval.block_code       = rg.block_code;
         eval.reason           = "RiskGate blocked hedge: " + rg.reason;
         m_last_eval           = eval;
         return;
      }

      if(rg.allowed_volume < eval.target_volume)
         eval.target_volume = rg.allowed_volume;

      eval.risk_gate_passed = true;
      eval.reason           = "Hedge approved by RiskGate";
      m_last_eval           = eval;
   }
};
//=== END BUNDLED: Include/Recovery/Hedge.mqh ===

//=== BEGIN BUNDLED: Include/Recovery/Recovery.mqh ===
//+------------------------------------------------------------------+
//|                                                     Recovery.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Coordinator for Optional Grid & Hedge Recovery           |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Unified Recovery Action                                          |
//+------------------------------------------------------------------+
enum ENUM_RECOVERY_ACTION
{
   REC_ACTION_NONE = 0,
   REC_ACTION_GRID_ADD,
   REC_ACTION_HEDGE_OPEN,
   REC_ACTION_HEDGE_REDUCE,
   REC_ACTION_HEDGE_CLOSE
};

//+------------------------------------------------------------------+
//| Unified Recovery Decision                                        |
//+------------------------------------------------------------------+
struct RecoveryDecision
{
   ENUM_RECOVERY_ACTION  action;
   ENUM_SIGNAL_DIRECTION direction;
   double                volume;
   bool                  requires_risk_gate;
   bool                  risk_gate_passed;
   string                block_code;
   string                reason;
   GridEvalResult        grid_eval;
   HedgeEvalResult       hedge_eval;
   datetime              evaluated_at;

   void Reset()
   {
      action             = REC_ACTION_NONE;
      direction          = DIR_NONE;
      volume             = 0.0;
      requires_risk_gate = false;
      risk_gate_passed   = false;
      block_code         = "NONE";
      reason             = "";
      grid_eval.Reset();
      hedge_eval.Reset();
      evaluated_at       = 0;
   }
};

//+------------------------------------------------------------------+
//| CRecoveryManager: Coordinates Optional Grid & Hedge Modules      |
//+------------------------------------------------------------------+
class CRecoveryManager
{
private:
   long             m_magic_number;
   CGridManager     m_grid;
   CHedgeManager    m_hedge;
   RecoveryDecision m_last_decision;

public:
   CRecoveryManager()
   {
      m_magic_number = OB_DEFAULT_MAGIC_NUMBER;
      m_last_decision.Reset();
   }

   void Init(const SystemInputConfig &sys_cfg, const AssetProfileConfig &profile)
   {
      m_magic_number = sys_cfg.magic_number;

      GridConfig g_cfg;
      g_cfg.Reset();
      g_cfg.enabled              = sys_cfg.use_grid;
      g_cfg.multiplier           = OB_GRID_MULTIPLIER_STRICT; // 1.0 strictly
      g_cfg.max_levels           = sys_cfg.max_grid_levels;
      g_cfg.max_basket_dd_pct    = sys_cfg.max_basket_dd_pct;
      g_cfg.max_spread_points    = sys_cfg.max_spread_points;
      if(profile.validated)
      {
         g_cfg.spacing_atr_mult     = profile.grid_spacing_atr_mult;
         g_cfg.max_spread_atr_ratio = profile.max_spread_atr_ratio;
      }
      m_grid.Init(m_magic_number, g_cfg);

      HedgeConfig h_cfg;
      h_cfg.Reset();
      h_cfg.enabled         = sys_cfg.use_hedge;
      h_cfg.max_hedge_ratio = sys_cfg.max_hedge_ratio;
      m_hedge.Init(m_magic_number, h_cfg);

      m_last_decision.Reset();
   }

   void InitCustom(const long magic_number, const GridConfig &g_cfg, const HedgeConfig &h_cfg)
   {
      m_magic_number = magic_number;
      m_grid.Init(magic_number, g_cfg);
      m_hedge.Init(magic_number, h_cfg);
      m_last_decision.Reset();
   }

   void SetGridEnabled(const bool enabled)  { m_grid.SetEnabled(enabled); }
   void SetHedgeEnabled(const bool enabled) { m_hedge.SetEnabled(enabled); }

   bool IsGridEnabled()  const { return m_grid.IsEnabled(); }
   bool IsHedgeEnabled() const { return m_hedge.IsEnabled(); }

   GridEvalResult   GetLastGridEval()  const { return m_grid.GetLastEval(); }
   HedgeEvalResult  GetLastHedgeEval() const { return m_hedge.GetLastEval(); }
   RecoveryDecision GetLastDecision()  const { return m_last_decision; }

   //+------------------------------------------------------------------+
   //| Evaluate Recovery State (Priority: Hedge Exit -> Grid -> Hedge)  |
   //| Any exposure-increasing action requires RiskGate approval.       |
   //+------------------------------------------------------------------+
   RecoveryDecision Evaluate(const SymbolSpecInfo &spec,
                             const AssetProfileConfig &profile,
                             const BasketSummary &basket,
                             const ENUM_TRADING_MODE trading_mode,
                             const bool new_entries_allowed,
                             const bool safe_mode,
                             const ENUM_DD_BAND dd_band,
                             const ENUM_REGIME_TYPE regime,
                             const bool strong_opposing_trend,
                             const double bid,
                             const double ask,
                             const double atr_points,
                             const double gap_points,
                             const int quote_age_sec,
                             const int max_quote_age_sec,
                             const double free_margin,
                             const double margin_level)
   {
      RecoveryDecision dec;
      dec.Reset();
      dec.evaluated_at = TimeCurrent();

      // 1. Evaluate Hedge first (handles exit/reduction even if hedge toggle is OFF)
      dec.hedge_eval = m_hedge.Evaluate(spec, basket, trading_mode, safe_mode,
                                        dd_band, regime, bid, ask, atr_points,
                                        quote_age_sec, max_quote_age_sec,
                                        free_margin, margin_level);

      // 2. Evaluate Grid
      dec.grid_eval = m_grid.Evaluate(spec, profile, basket, trading_mode,
                                      new_entries_allowed, safe_mode, dd_band,
                                      regime, strong_opposing_trend, bid, ask,
                                      atr_points, gap_points, quote_age_sec,
                                      max_quote_age_sec, free_margin, margin_level);

      // Priority 1: Hedge Close / Reduce (risk reduction)
      if(dec.hedge_eval.action == HEDGE_ACTION_CLOSE)
      {
         dec.action             = REC_ACTION_HEDGE_CLOSE;
         dec.direction          = dec.hedge_eval.hedge_direction;
         dec.volume             = dec.hedge_eval.target_volume;
         dec.requires_risk_gate = false;
         dec.risk_gate_passed   = true;
         dec.block_code         = "NONE";
         dec.reason             = dec.hedge_eval.reason;
         m_last_decision        = dec;
         return dec;
      }

      if(dec.hedge_eval.action == HEDGE_ACTION_REDUCE)
      {
         dec.action             = REC_ACTION_HEDGE_REDUCE;
         dec.direction          = dec.hedge_eval.hedge_direction;
         dec.volume             = dec.hedge_eval.target_volume;
         dec.requires_risk_gate = false;
         dec.risk_gate_passed   = true;
         dec.block_code         = "NONE";
         dec.reason             = dec.hedge_eval.reason;
         m_last_decision        = dec;
         return dec;
      }

      // Priority 2: Grid Addition (1.0x ATR-spaced, requires RiskGate)
      if(dec.grid_eval.should_add && dec.grid_eval.target_volume > 0.0)
      {
         dec.action             = REC_ACTION_GRID_ADD;
         dec.direction          = dec.grid_eval.direction;
         dec.volume             = dec.grid_eval.target_volume;
         dec.requires_risk_gate = true;
         dec.risk_gate_passed   = false;
         dec.block_code         = "NONE";
         dec.reason             = dec.grid_eval.reason;
         m_last_decision        = dec;
         return dec;
      }

      // Priority 3: Hedge Open (only if cost-aware net risk reduction > 0, requires RiskGate)
      if(dec.hedge_eval.action == HEDGE_ACTION_OPEN && dec.hedge_eval.target_volume > 0.0)
      {
         dec.action             = REC_ACTION_HEDGE_OPEN;
         dec.direction          = dec.hedge_eval.hedge_direction;
         dec.volume             = dec.hedge_eval.target_volume;
         dec.requires_risk_gate = true;
         dec.risk_gate_passed   = false;
         dec.block_code         = "NONE";
         dec.reason             = dec.hedge_eval.reason;
         m_last_decision        = dec;
         return dec;
      }

      dec.action     = REC_ACTION_NONE;
      dec.block_code = (dec.grid_eval.should_add ? "NONE" : dec.grid_eval.block_code);
      dec.reason     = "No recovery action required";
      m_last_decision = dec;
      return dec;
   }

   //+------------------------------------------------------------------+
   //| Enforce RiskGate approval on exposure-increasing recovery action |
   //+------------------------------------------------------------------+
   void ApplyRiskGate(RecoveryDecision &dec, const RiskGateResult &rg)
   {
      if(!dec.requires_risk_gate)
         return;

      if(dec.action == REC_ACTION_GRID_ADD)
      {
         m_grid.ApplyRiskGate(dec.grid_eval, rg);
         if(!dec.grid_eval.should_add || !dec.grid_eval.risk_gate_passed)
         {
            dec.action           = REC_ACTION_NONE;
            dec.volume           = 0.0;
            dec.risk_gate_passed = false;
            dec.block_code       = dec.grid_eval.block_code;
            dec.reason           = dec.grid_eval.reason;
         }
         else
         {
            dec.volume           = dec.grid_eval.target_volume;
            dec.risk_gate_passed = true;
            dec.reason           = dec.grid_eval.reason;
         }
         m_last_decision = dec;
         return;
      }

      if(dec.action == REC_ACTION_HEDGE_OPEN)
      {
         m_hedge.ApplyRiskGate(dec.hedge_eval, rg);
         if(dec.hedge_eval.action != HEDGE_ACTION_OPEN || !dec.hedge_eval.risk_gate_passed)
         {
            dec.action           = REC_ACTION_NONE;
            dec.volume           = 0.0;
            dec.risk_gate_passed = false;
            dec.block_code       = dec.hedge_eval.block_code;
            dec.reason           = dec.hedge_eval.reason;
         }
         else
         {
            dec.volume           = dec.hedge_eval.target_volume;
            dec.risk_gate_passed = true;
            dec.reason           = dec.hedge_eval.reason;
         }
         m_last_decision = dec;
         return;
      }
   }

   //+------------------------------------------------------------------+
   //| Populate DashboardSnapshot Section 7 (Recovery)                  |
   //+------------------------------------------------------------------+
   void FillDashboardSnapshot(DashboardSnapshot &snap) const
   {
      GridEvalResult  g = m_grid.GetLastEval();
      HedgeEvalResult h = m_hedge.GetLastEval();
      GridConfig      gc = m_grid.GetConfig();

      snap.grid_enabled    = gc.enabled;
      snap.grid_status     = (gc.enabled ? g.status : STATUS_INACTIVE);
      snap.grid_levels     = g.current_levels;
      snap.grid_max_levels = gc.max_levels;

      snap.hedge_enabled   = m_hedge.IsEnabled();
      snap.hedge_status    = (m_hedge.IsEnabled() ? h.status : (h.status == STATUS_NOT_AVAILABLE ? STATUS_NOT_AVAILABLE : STATUS_INACTIVE));
      snap.hedge_volume    = h.current_hedge_volume;
      snap.hedge_ratio     = h.current_hedge_ratio;
   }
};
//=== END BUNDLED: Include/Recovery/Recovery.mqh ===

//=== BEGIN BUNDLED: Include/Interface/Dashboard.mqh ===
//+------------------------------------------------------------------+
//|                                                    Dashboard.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Institutional Dark Quant Terminal UI (Chart Objects)      |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Institutional Dark Quant Color Palette                           |
//+------------------------------------------------------------------+
#define OB_CLR_BG           C'13,17,23'     // #0D1117
#define OB_CLR_PANEL        C'22,27,34'     // #161B22
#define OB_CLR_SECONDARY    C'33,40,51'     // #212833
#define OB_CLR_BORDER       C'48,56,68'     // #303844
#define OB_CLR_TEXT         C'230,237,243'  // #E6EDF3
#define OB_CLR_TEXT_SEC     C'139,152,167'  // #8B98A7
#define OB_CLR_BUY          C'34,197,94'    // #22C55E
#define OB_CLR_SELL         C'239,68,68'    // #EF4444
#define OB_CLR_WARNING      C'245,158,11'   // #F59E0B
#define OB_CLR_INFO         C'56,189,248'   // #38BDF8
#define OB_CLR_NEUTRAL      C'161,161,170'  // #A1A1AA

#define OB_FONT_UI          "Segoe UI"
#define OB_FONT_MONO        "Consolas"

#define OB_UI_WIDTH         460
#define OB_UI_PAD           10
#define OB_UI_RESET_CONFIRM_MS 5000

#define OB_SEC_MARKET       0
#define OB_SEC_AI           1
#define OB_SEC_SIGNAL       2
#define OB_SEC_POSITION     3
#define OB_SEC_RECOVERY     4
#define OB_SEC_RISK         5
#define OB_SEC_CONTROLS     6
#define OB_SEC_COUNT        7

//+------------------------------------------------------------------+
//| CDashboard: Bounded, 1-Hz Throttled Chart Object Terminal UI     |
//+------------------------------------------------------------------+
class CDashboard
{
private:
   long              m_chart_id;
   long              m_magic;
   string            m_prefix;
   int               m_x;
   int               m_y;
   bool              m_initialized;
   bool              m_collapsed;
   bool              m_headless_skip;
   ulong             m_last_update_ms;
   bool              m_reset_confirm_pending;
   ulong             m_reset_confirm_ts_ms;

   // Tracked body object names for fast collapse/expand visibility toggle
   string            m_body_objects[];
   int               m_body_count;
   bool              m_sec_collapsed[OB_SEC_COUNT];
   string            m_btn_sec[OB_SEC_COUNT];

   // Cached button names
   string            m_btn_collapse;
   string            m_btn_entries;
   string            m_btn_safe;
   string            m_btn_estop;
   string            m_btn_grid;
   string            m_btn_hedge;
   string            m_btn_reset;
   string            m_btn_train;
   string            m_btn_reload;

   //--- Internal helper: full object name
   string            ObjName(const string suffix) const
   {
      return m_prefix + suffix;
   }

   //--- Register object in body list for collapse/expand
   void              RegisterBodyObject(const string name)
   {
      int idx = m_body_count;
      if(ArrayResize(m_body_objects, idx + 1) > idx)
      {
         m_body_objects[idx] = name;
         m_body_count++;
      }
   }

   //--- Create or update rectangle panel
   bool              CreateRect(const string suffix,
                                const int x, const int y,
                                const int w, const int h,
                                const color bg, const color border,
                                const bool is_body = true)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) < 0)
      {
         if(!ObjectCreate(m_chart_id, name, OBJ_RECTANGLE_LABEL, 0, 0, 0))
            return false;
      }
      ObjectSetInteger(m_chart_id, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XSIZE, w);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YSIZE, h);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BORDER_COLOR, border);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BACK, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTED, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(m_chart_id, name, OBJPROP_ZORDER, 0);

      if(is_body)
         RegisterBodyObject(name);
      return true;
   }

   //--- Create or update text label
   bool              CreateLabel(const string suffix,
                                 const int x, const int y,
                                 const string text,
                                 const color clr,
                                 const int font_size = 8,
                                 const string font = OB_FONT_UI,
                                 const bool is_body = true)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) < 0)
      {
         if(!ObjectCreate(m_chart_id, name, OBJ_LABEL, 0, 0, 0))
            return false;
      }
      ObjectSetInteger(m_chart_id, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
      ObjectSetString(m_chart_id, name, OBJPROP_TEXT, text);
      ObjectSetInteger(m_chart_id, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(m_chart_id, name, OBJPROP_FONTSIZE, font_size);
      ObjectSetString(m_chart_id, name, OBJPROP_FONT, font);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BACK, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTED, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(m_chart_id, name, OBJPROP_ZORDER, 2);

      if(is_body)
         RegisterBodyObject(name);
      return true;
   }

   //--- Create or update interactive button
   bool              CreateButton(const string suffix,
                                  const int x, const int y,
                                  const int w, const int h,
                                  const string text,
                                  const color fg, const color bg, const color border,
                                  const int font_size = 8,
                                  const bool is_body = true)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) < 0)
      {
         if(!ObjectCreate(m_chart_id, name, OBJ_BUTTON, 0, 0, 0))
            return false;
      }
      ObjectSetInteger(m_chart_id, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XSIZE, w);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YSIZE, h);
      ObjectSetString(m_chart_id, name, OBJPROP_TEXT, text);
      ObjectSetInteger(m_chart_id, name, OBJPROP_COLOR, fg);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BORDER_COLOR, border);
      ObjectSetInteger(m_chart_id, name, OBJPROP_FONTSIZE, font_size);
      ObjectSetString(m_chart_id, name, OBJPROP_FONT, OB_FONT_UI);
      ObjectSetInteger(m_chart_id, name, OBJPROP_STATE, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BACK, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTED, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(m_chart_id, name, OBJPROP_ZORDER, 3);

      if(is_body)
         RegisterBodyObject(name);
      return true;
   }

   //--- Fast label setter
   void              SetText(const string suffix, const string text, const color clr)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) >= 0)
      {
         ObjectSetString(m_chart_id, name, OBJPROP_TEXT, text);
         ObjectSetInteger(m_chart_id, name, OBJPROP_COLOR, clr);
      }
   }

   //--- Fast button setter
   void              SetButtonStyle(const string full_name, const string text,
                                    const color fg, const color bg, const color border)
   {
      if(ObjectFind(m_chart_id, full_name) >= 0)
      {
         ObjectSetString(m_chart_id, full_name, OBJPROP_TEXT, text);
         ObjectSetInteger(m_chart_id, full_name, OBJPROP_COLOR, fg);
         ObjectSetInteger(m_chart_id, full_name, OBJPROP_BGCOLOR, bg);
         ObjectSetInteger(m_chart_id, full_name, OBJPROP_BORDER_COLOR, border);
      }
   }

   //--- Move object Y and set visibility
   void              SetObjYAndVisible(const string suffix, const int y, const bool visible)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) >= 0)
      {
         ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
         ObjectSetInteger(m_chart_id, name, OBJPROP_TIMEFRAMES, visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
      }
   }

   //--- Move rectangle Y/height and set visibility
   void              SetRectYAndVisible(const string suffix, const int y, const int h, const bool visible)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) >= 0)
      {
         ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
         ObjectSetInteger(m_chart_id, name, OBJPROP_YSIZE, h);
         ObjectSetInteger(m_chart_id, name, OBJPROP_TIMEFRAMES, visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
      }
   }

   //--- Reflow all body sections dynamically based on individual collapse state
   void              ReflowLayout()
   {
      int body_y = m_y + 66;
      int cur_y  = body_y;

      // 2. Status strip (always visible when body is expanded)
      SetRectYAndVisible("SEC2_BG", cur_y + 2, 38, true);
      SetObjYAndVisible("S2_ENTRIES", cur_y + 6,  true);
      SetObjYAndVisible("S2_MARKET",  cur_y + 6,  true);
      SetObjYAndVisible("S2_AI",      cur_y + 6,  true);
      SetObjYAndVisible("S2_GATE",    cur_y + 6,  true);
      SetObjYAndVisible("S2_EXEC",    cur_y + 22, true);
      cur_y += 38 + 4;

      // 3. MARKET
      bool c3 = m_sec_collapsed[OB_SEC_MARKET];
      int  h3 = c3 ? 22 : 66;
      SetRectYAndVisible("SEC3_BG", cur_y, h3, true);
      SetObjYAndVisible("S3_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC3", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_MARKET]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_MARKET], OBJPROP_TEXT, c3 ? "[+]" : "[-]");
      SetObjYAndVisible("S3_L1", cur_y + 20, !c3);
      SetObjYAndVisible("S3_L2", cur_y + 34, !c3);
      SetObjYAndVisible("S3_L3", cur_y + 48, !c3);
      cur_y += h3 + 4;

      // 4. AI / ONNX
      bool c4 = m_sec_collapsed[OB_SEC_AI];
      int  h4 = c4 ? 22 : 80;
      SetRectYAndVisible("SEC4_BG", cur_y, h4, true);
      SetObjYAndVisible("S4_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC4", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_AI]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_AI], OBJPROP_TEXT, c4 ? "[+]" : "[-]");
      SetObjYAndVisible("S4_L1", cur_y + 20, !c4);
      SetObjYAndVisible("S4_L2", cur_y + 34, !c4);
      SetObjYAndVisible("S4_L3", cur_y + 48, !c4);
      SetObjYAndVisible("S4_L4", cur_y + 62, !c4);
      cur_y += h4 + 4;

      // 5. SIGNAL
      bool c5 = m_sec_collapsed[OB_SEC_SIGNAL];
      int  h5 = c5 ? 22 : 66;
      SetRectYAndVisible("SEC5_BG", cur_y, h5, true);
      SetObjYAndVisible("S5_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC5", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_SIGNAL]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_SIGNAL], OBJPROP_TEXT, c5 ? "[+]" : "[-]");
      SetObjYAndVisible("S5_L1", cur_y + 20, !c5);
      SetObjYAndVisible("S5_L2", cur_y + 34, !c5);
      SetObjYAndVisible("S5_L3", cur_y + 48, !c5);
      cur_y += h5 + 4;

      // 6. POSITION / BASKET
      bool c6 = m_sec_collapsed[OB_SEC_POSITION];
      int  h6 = c6 ? 22 : 54;
      SetRectYAndVisible("SEC6_BG", cur_y, h6, true);
      SetObjYAndVisible("S6_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC6", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_POSITION]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_POSITION], OBJPROP_TEXT, c6 ? "[+]" : "[-]");
      SetObjYAndVisible("S6_L1", cur_y + 20, !c6);
      SetObjYAndVisible("S6_L2", cur_y + 34, !c6);
      cur_y += h6 + 4;

      // 7. RECOVERY
      bool c7 = m_sec_collapsed[OB_SEC_RECOVERY];
      int  h7 = c7 ? 22 : 54;
      SetRectYAndVisible("SEC7_BG", cur_y, h7, true);
      SetObjYAndVisible("S7_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC7", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_RECOVERY]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_RECOVERY], OBJPROP_TEXT, c7 ? "[+]" : "[-]");
      SetObjYAndVisible("S7_L1", cur_y + 20, !c7);
      SetObjYAndVisible("S7_L2", cur_y + 34, !c7);
      cur_y += h7 + 4;

      // 8. RISK & DRAWDOWN GATE
      bool c8 = m_sec_collapsed[OB_SEC_RISK];
      int  h8 = c8 ? 22 : 70;
      SetRectYAndVisible("SEC8_BG", cur_y, h8, true);
      SetObjYAndVisible("S8_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC8", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_RISK]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_RISK], OBJPROP_TEXT, c8 ? "[+]" : "[-]");
      SetObjYAndVisible("S8_L1", cur_y + 20, !c8);
      SetObjYAndVisible("S8_L2", cur_y + 34, !c8);
      SetObjYAndVisible("S8_L3", cur_y + 50, !c8);
      cur_y += h8 + 4;

      // 9. CONTROLS & FOOTER
      bool c9 = m_sec_collapsed[OB_SEC_CONTROLS];
      int  h9 = c9 ? 22 : 172;
      SetRectYAndVisible("SEC9_BG", cur_y, h9, true);
      SetObjYAndVisible("S9_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC9", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_CONTROLS]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_CONTROLS], OBJPROP_TEXT, c9 ? "[+]" : "[-]");
      SetObjYAndVisible("BTN_ENTRIES", cur_y + 22, !c9);
      SetObjYAndVisible("BTN_SAFE",    cur_y + 22, !c9);
      SetObjYAndVisible("BTN_ESTOP",   cur_y + 22, !c9);
      SetObjYAndVisible("BTN_GRID",    cur_y + 48, !c9);
      SetObjYAndVisible("BTN_HEDGE",   cur_y + 48, !c9);
      SetObjYAndVisible("BTN_RESET",   cur_y + 48, !c9);
      SetObjYAndVisible("BTN_TRAIN",   cur_y + 74, !c9);
      SetObjYAndVisible("BTN_RELOAD",  cur_y + 74, !c9);
      SetObjYAndVisible("S9_TRN",      cur_y + 102, !c9);
      SetObjYAndVisible("S9_ORD",      cur_y + 118, !c9);
      SetObjYAndVisible("S9_ERR",      cur_y + 134, !c9);
      SetObjYAndVisible("S9_INV",      cur_y + 150, !c9);
      cur_y += h9 + 4;

      SetRectYAndVisible("BG_BODY", body_y, cur_y - body_y, true);
   }

   //--- Apply collapse/expand visibility to all body objects
   void              ApplyVisibility()
   {
      if(m_collapsed)
      {
         for(int i = 0; i < m_body_count; i++)
         {
            if(ObjectFind(m_chart_id, m_body_objects[i]) >= 0)
               ObjectSetInteger(m_chart_id, m_body_objects[i], OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS);
         }
         if(ObjectFind(m_chart_id, m_btn_collapse) >= 0)
            ObjectSetString(m_chart_id, m_btn_collapse, OBJPROP_TEXT, "[+]");
         return;
      }

      if(ObjectFind(m_chart_id, m_btn_collapse) >= 0)
         ObjectSetString(m_chart_id, m_btn_collapse, OBJPROP_TEXT, "[-]");
      ReflowLayout();
   }

   //--- Color helpers
   color             StatusColor(const ENUM_SYSTEM_STATUS st) const
   {
      switch(st)
      {
         case STATUS_ACTIVE:        return OB_CLR_BUY;
         case STATUS_INACTIVE:      return OB_CLR_NEUTRAL;
         case STATUS_BLOCKED:       return OB_CLR_WARNING;
         case STATUS_ERROR:         return OB_CLR_SELL;
         case STATUS_NOT_AVAILABLE: return OB_CLR_SELL;
         case STATUS_NOT_VALIDATED: return OB_CLR_WARNING;
         default:                   return OB_CLR_SELL;
      }
   }

   color             RegimeColor(const ENUM_REGIME_TYPE r) const
   {
      switch(r)
      {
         case REGIME_BULL_TREND:      return OB_CLR_BUY;
         case REGIME_BEAR_TREND:      return OB_CLR_SELL;
         case REGIME_SIDEWAY:         return OB_CLR_INFO;
         case REGIME_HIGH_VOLATILITY: return OB_CLR_WARNING;
         case REGIME_ABNORMAL:        return OB_CLR_SELL;
         default:                     return OB_CLR_NEUTRAL;
      }
   }

   color             DirectionColor(const ENUM_SIGNAL_DIRECTION d) const
   {
      switch(d)
      {
         case DIR_BUY:  return OB_CLR_BUY;
         case DIR_SELL: return OB_CLR_SELL;
         default:       return OB_CLR_NEUTRAL;
      }
   }

   color             DDBandColor(const ENUM_DD_BAND b) const
   {
      switch(b)
      {
         case DD_NORMAL:    return OB_CLR_BUY;
         case DD_DEFENSE:   return OB_CLR_WARNING;
         case DD_CRITICAL:  return OB_CLR_SELL;
         case DD_EMERGENCY: return OB_CLR_SELL;
         default:           return OB_CLR_NEUTRAL;
      }
   }

   string            AIRecoveryToString(const ENUM_AI_RECOVERY_ACTION act) const
   {
      switch(act)
      {
         case AI_REC_HOLD:   return "HOLD";
         case AI_REC_REDUCE: return "REDUCE";
         case AI_REC_GRID:   return "GRID";
         case AI_REC_HEDGE:  return "HEDGE";
         case AI_REC_EXIT:   return "EXIT";
         default:            return "HOLD";
      }
   }

   string            Truncate(const string s, const int max_len) const
   {
      if(StringLen(s) <= max_len)
         return s;
      if(max_len <= 3)
         return StringSubstr(s, 0, max_len);
      return StringSubstr(s, 0, max_len - 3) + "...";
   }

   string            FormatUptime(const long sec) const
   {
      if(sec <= 0)
         return "00:00:00";
      long h = sec / 3600;
      long m = (sec % 3600) / 60;
      long s = sec % 60;
      return StringFormat("%02d:%02d:%02d", (int)h, (int)m, (int)s);
   }

public:
                     CDashboard()
   {
      m_chart_id              = 0;
      m_magic                 = OB_DEFAULT_MAGIC_NUMBER;
      m_prefix                = "";
      m_x                     = 12;
      m_y                     = 20;
      m_initialized           = false;
      m_collapsed             = false;
      m_headless_skip         = false;
      m_last_update_ms        = 0;
      m_reset_confirm_pending = false;
      m_reset_confirm_ts_ms   = 0;
      m_body_count            = 0;
      for(int i = 0; i < OB_SEC_COUNT; i++)
      {
         m_sec_collapsed[i] = false;
         m_btn_sec[i]       = "";
      }
   }

                    ~CDashboard()
   {
      Deinit();
   }

   bool              IsCollapsed() const { return m_collapsed; }

   void              SetCollapsed(const bool collapsed)
   {
      m_collapsed = collapsed;
      if(m_initialized && !m_headless_skip)
      {
         ApplyVisibility();
         ChartRedraw(m_chart_id);
      }
   }

   //--- Initialize bounded chart objects
   bool              Init(const long chart_id, const long magic_number,
                          const int x = 12, const int y = 20)
   {
      m_chart_id              = chart_id;
      m_magic                 = magic_number;
      m_x                     = x;
      m_y                     = y;
      m_prefix                = "OBMAAT_" + IntegerToString(magic_number) + "_";
      m_last_update_ms        = 0;
      m_reset_confirm_pending = false;
      m_reset_confirm_ts_ms   = 0;
      m_body_count            = 0;
      ArrayResize(m_body_objects, 0);
      for(int i = 0; i < OB_SEC_COUNT; i++)
         m_sec_collapsed[i] = false;

      // Skip UI rendering in non-visual Strategy Tester to preserve speed
      m_headless_skip = (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE));
      if(m_headless_skip)
      {
         m_initialized = true;
         return true;
      }

      // Remove any stale objects with our prefix before creating
      ObjectsDeleteAll(m_chart_id, m_prefix);

      int w      = OB_UI_WIDTH;
      int lx     = m_x + OB_UI_PAD;
      int cur_y  = m_y;

      // 1. HEADER (always visible, even when collapsed)
      int h1 = 64;
      CreateRect("BG_HDR", m_x, cur_y, w, h1, OB_CLR_BG, OB_CLR_BORDER, false);
      CreateLabel("HDR_TITLE", lx, cur_y + 6, OB_ASSET_EA_NAME, OB_CLR_INFO, 9, OB_FONT_UI, false);
      m_btn_collapse = ObjName("BTN_COLLAPSE");
      CreateButton("BTN_COLLAPSE", m_x + w - 34, cur_y + 6, 26, 18, "[-]",
                   OB_CLR_TEXT, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, false);
      CreateLabel("HDR_META", lx, cur_y + 24,
                  "v" + OB_MAAT_VERSION + " | " + _Symbol + " | D1/H4/H1/M15/M5 | Magic: " + IntegerToString(m_magic),
                  OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, false);
      CreateLabel("HDR_STATE", lx, cur_y + 42,
                  "SINGLE SYMBOL INSTANCE | STATE: INIT | MODE: SCAN_ONLY",
                  OB_CLR_WARNING, 8, OB_FONT_UI, false);
      cur_y += h1 + 2;

      // Outer body backdrop (sections 2..9)
      int body_y = cur_y;
      CreateRect("BG_BODY", m_x, body_y, w, 620, OB_CLR_BG, OB_CLR_BORDER, true);

      // 2. STATUS STRIP
      int h2 = 38;
      CreateRect("SEC2_BG", m_x + 4, cur_y + 2, w - 8, h2, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S2_ENTRIES", lx, cur_y + 6,  "ENTRIES: PAUSED", OB_CLR_NEUTRAL, 8, OB_FONT_UI, true);
      CreateLabel("S2_MARKET",  lx + 115, cur_y + 6,  "MKT: INIT",  OB_CLR_WARNING, 8, OB_FONT_UI, true);
      CreateLabel("S2_AI",      lx + 215, cur_y + 6,  "AI: N/A",    OB_CLR_SELL,    8, OB_FONT_UI, true);
      CreateLabel("S2_GATE",    lx + 315, cur_y + 6,  "GATE: INIT", OB_CLR_WARNING, 8, OB_FONT_UI, true);
      CreateLabel("S2_EXEC",    lx,       cur_y + 22, "EXEC: INACTIVE | SAFE MODE: OFF", OB_CLR_TEXT_SEC, 8, OB_FONT_UI, true);
      cur_y += h2 + 4;

      // 3. MARKET
      int h3 = 66;
      CreateRect("SEC3_BG", m_x + 4, cur_y, w - 8, h3, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S3_HDR",  lx, cur_y + 4,  "MARKET", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_MARKET] = ObjName("BTN_SEC3");
      CreateButton("BTN_SEC3", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S3_L1",   lx, cur_y + 20, "Class: UNKNOWN | Bid: 0.00000 | Ask: 0.00000", OB_CLR_TEXT, 8, OB_FONT_MONO, true);
      CreateLabel("S3_L2",   lx, cur_y + 34, "Spread: 0.0 pts | ATR: 0.0 pts | Age: 0s", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S3_L3",   lx, cur_y + 48, "Regime: UNKNOWN | MTF: NEUTRAL", OB_CLR_NEUTRAL, 8, OB_FONT_UI, true);
      cur_y += h3 + 4;

      // 4. AI (ONNX)
      int h4 = 80;
      CreateRect("SEC4_BG", m_x + 4, cur_y, w - 8, h4, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S4_HDR",  lx, cur_y + 4,  "AI / ONNX (ADVISORY ONLY)", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_AI] = ObjName("BTN_SEC4");
      CreateButton("BTN_SEC4", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S4_L1",   lx, cur_y + 20, "Status: NOT AVAILABLE | Model: N/A", OB_CLR_SELL, 8, OB_FONT_UI, true);
      CreateLabel("S4_L2",   lx, cur_y + 34, "Dir: HOLD | B: --  S: --  H: -- | 0.0 ms", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S4_L3",   lx, cur_y + 48, "AI Regime: UNKNOWN | Rec: HOLD", OB_CLR_TEXT_SEC, 8, OB_FONT_UI, true);
      CreateLabel("S4_L4",   lx, cur_y + 62, "Edge: 0.0% (AMBIGUOUS) | Calib T: 1.00", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      cur_y += h4 + 4;

      // 5. SIGNAL
      int h5 = 66;
      CreateRect("SEC5_BG", m_x + 4, cur_y, w - 8, h5, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S5_HDR",  lx, cur_y + 4,  "SIGNAL", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_SIGNAL] = ObjName("BTN_SEC5");
      CreateButton("BTN_SEC5", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S5_L1",   lx, cur_y + 20, "HOLD | NONE | Conf: 0.0% (HOLD)", OB_CLR_NEUTRAL, 8, OB_FONT_UI, true);
      CreateLabel("S5_L2",   lx, cur_y + 34, "Entry: 0.00000 | SL: 0.00000 | TP: 0.00000 | R: 0.00", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S5_L3",   lx, cur_y + 48, "Rationale: --", OB_CLR_TEXT_SEC, 8, OB_FONT_UI, true);
      cur_y += h5 + 4;

      // 6. POSITION / BASKET (strictly _Symbol + Magic)
      int h6 = 54;
      CreateRect("SEC6_BG", m_x + 4, cur_y, w - 8, h6, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S6_HDR",  lx, cur_y + 4,  "POSITION / BASKET (_Symbol + Magic)", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_POSITION] = ObjName("BTN_SEC6");
      CreateButton("BTN_SEC6", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S6_L1",   lx, cur_y + 20, "Open: 0 (B:0 S:0) | NetVol: 0.00 (B:0.00 S:0.00)", OB_CLR_TEXT, 8, OB_FONT_MONO, true);
      CreateLabel("S6_L2",   lx, cur_y + 34, "Float PnL: 0.00 | Risk: 0.00 | BE: 0.00000", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      cur_y += h6 + 4;

      // 7. RECOVERY (Grid / Hedge OFF default)
      int h7 = 54;
      CreateRect("SEC7_BG", m_x + 4, cur_y, w - 8, h7, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S7_HDR",  lx, cur_y + 4,  "RECOVERY (OPTIONAL - NO MARTINGALE)", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_RECOVERY] = ObjName("BTN_SEC7");
      CreateButton("BTN_SEC7", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S7_L1",   lx, cur_y + 20, "GRID: OFF (INACTIVE) | Levels: 0/0 | Mult: 1.0x", OB_CLR_NEUTRAL, 8, OB_FONT_MONO, true);
      CreateLabel("S7_L2",   lx, cur_y + 34, "HEDGE: OFF (INACTIVE) | Vol: 0.00 (0.0%)", OB_CLR_NEUTRAL, 8, OB_FONT_MONO, true);
      cur_y += h7 + 4;

      // 8. RISK
      int h8 = 70;
      CreateRect("SEC8_BG", m_x + 4, cur_y, w - 8, h8, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S8_HDR",  lx, cur_y + 4,  "RISK & DRAWDOWN GATE", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_RISK] = ObjName("BTN_SEC8");
      CreateButton("BTN_SEC8", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S8_L1",   lx, cur_y + 20, "Bal: 0.00 | Eq: 0.00 | FreeM: 0.00 | ML: 0.0%", OB_CLR_TEXT, 8, OB_FONT_MONO, true);
      CreateLabel("S8_L2",   lx, cur_y + 34, "DD Day: 0.00% | Tot: 0.00% | Bsk: 0.00% | Tier: NORMAL", OB_CLR_BUY, 8, OB_FONT_MONO, true);
      CreateLabel("S8_L3",   lx, cur_y + 50, "RISK GATE: NOT VALIDATED", OB_CLR_WARNING, 8, OB_FONT_UI, true);
      cur_y += h8 + 4;

      // 9. CONTROLS & FOOTER
      int h9 = 172;
      CreateRect("SEC9_BG", m_x + 4, cur_y, w - 8, h9, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S9_HDR",  lx, cur_y + 4,  "CONTROLS", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_CONTROLS] = ObjName("BTN_SEC9");
      CreateButton("BTN_SEC9", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);

      int bw = 140;
      int bh = 22;
      int bx1 = lx;
      int bx2 = lx + bw + 6;
      int bx3 = lx + (bw + 6) * 2;
      int by1 = cur_y + 22;
      int by2 = cur_y + 48;
      int by3 = cur_y + 74;

      m_btn_entries = ObjName("BTN_ENTRIES");
      m_btn_safe    = ObjName("BTN_SAFE");
      m_btn_estop   = ObjName("BTN_ESTOP");
      m_btn_grid    = ObjName("BTN_GRID");
      m_btn_hedge   = ObjName("BTN_HEDGE");
      m_btn_reset   = ObjName("BTN_RESET");
      m_btn_train   = ObjName("BTN_TRAIN");
      m_btn_reload  = ObjName("BTN_RELOAD");

      CreateButton("BTN_ENTRIES", bx1, by1, bw, bh, "ENTRIES: OFF", OB_CLR_NEUTRAL, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);
      CreateButton("BTN_SAFE",    bx2, by1, bw, bh, "SAFE MODE: OFF", OB_CLR_TEXT, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);
      CreateButton("BTN_ESTOP",   bx3, by1, bw, bh, "EMERGENCY STOP", OB_CLR_SELL, OB_CLR_SECONDARY, OB_CLR_SELL, 8, true);

      CreateButton("BTN_GRID",    bx1, by2, bw, bh, "GRID: OFF", OB_CLR_NEUTRAL, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);
      CreateButton("BTN_HEDGE",   bx2, by2, bw, bh, "HEDGE: OFF", OB_CLR_NEUTRAL, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);
      CreateButton("BTN_RESET",   bx3, by2, bw, bh, "RESET DAILY", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);

      CreateButton("BTN_TRAIN",   bx1, by3, bw * 2 + 6, bh, "TRAIN MODEL", OB_CLR_INFO, OB_CLR_SECONDARY, OB_CLR_INFO, 8, true);
      CreateButton("BTN_RELOAD",  bx3, by3, bw, bh, "RELOAD AI", OB_CLR_TEXT, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);

      CreateLabel("S9_TRN", lx, cur_y + 102, "Train: Idle", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S9_ORD", lx, cur_y + 118, "Last Order: NONE | Ret: 0 (NONE) | Err: 0", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S9_ERR", lx, cur_y + 134, "Event: -- | Up: 00:00:00 | Msg: --", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S9_INV", lx, cur_y + 150, "UI reads backend snapshot only | Controls never bypass RiskGate", OB_CLR_TEXT_SEC, 7, OB_FONT_UI, true);

      m_initialized = true;
      ApplyVisibility();
      ChartRedraw(m_chart_id);
      return true;
   }

   //--- Clean up all chart objects created by this dashboard
   void              Deinit()
   {
      if(m_prefix != "" && !m_headless_skip)
      {
         ObjectsDeleteAll(m_chart_id, m_prefix);
         ChartRedraw(m_chart_id);
      }
      m_initialized = false;
      m_body_count  = 0;
      ArrayResize(m_body_objects, 0);
   }

   //--- Fast pre-check so caller can skip building DashboardSnapshot when throttled/headless
   bool              ShouldUpdate(const bool force = false) const
   {
      if(!m_initialized || m_headless_skip)
         return false;
      if(force || m_last_update_ms == 0)
         return true;
      ulong min_interval_ms = (ulong)(1000 / MathMax(1, OB_DASHBOARD_MAX_HZ));
      return ((GetTickCount64() - m_last_update_ms) >= min_interval_ms);
   }

   //--- Throttled (max 1 Hz) render from backend DashboardSnapshot
   void              Update(const DashboardSnapshot &snap, const bool force = false)
   {
      if(!m_initialized || m_headless_skip)
         return;

      ulong now_ms = GetTickCount64();

      // Expire pending Reset Daily confirmation after timeout
      if(m_reset_confirm_pending && (now_ms - m_reset_confirm_ts_ms) >= OB_UI_RESET_CONFIRM_MS)
      {
         m_reset_confirm_pending = false;
         SetButtonStyle(m_btn_reset, "RESET DAILY", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER);
      }

      ulong min_interval_ms = (ulong)(1000 / MathMax(1, OB_DASHBOARD_MAX_HZ));
      if(!force && m_last_update_ms > 0 && (now_ms - m_last_update_ms) < min_interval_ms)
         return;

      m_last_update_ms = now_ms;

      int digits = (int)SymbolInfoInteger(snap.symbol != "" ? snap.symbol : _Symbol, SYMBOL_DIGITS);
      if(digits < 0 || digits > 8)
         digits = 5;

      // 1. Header
      string hdr_name = (snap.ea_name != "") ? snap.ea_name : OB_ASSET_EA_NAME;
      string hdr_ver  = (snap.ea_version != "") ? snap.ea_version : OB_ASSET_VERSION;
      string hdr_sym  = (snap.symbol != "") ? snap.symbol : _Symbol;
      string hdr_tfs  = (snap.active_timeframes != "") ? snap.active_timeframes : "D1/H4/H1/M15/M5";

      SetText("HDR_TITLE", hdr_name, OB_CLR_INFO);
      SetText("HDR_META",
              "v" + hdr_ver + " | " + hdr_sym + " | " + hdr_tfs + " | Magic: " + IntegerToString(snap.magic_number),
              OB_CLR_TEXT_SEC);

      string state_line = "SINGLE SYMBOL INSTANCE | STATE: " + StatusToString(snap.instance_status) +
                          " | MODE: " + TradingModeToString(snap.trading_mode);
      color state_clr = StatusColor(snap.instance_status);
      if(snap.safe_mode)
      {
         state_line = "SAFE MODE [" + SafeModeReasonToString(snap.safe_mode_reason) + "] | " +
                      TradingModeToString(snap.trading_mode);
         state_clr = OB_CLR_SELL;
      }
      SetText("HDR_STATE", state_line, state_clr);

      if(m_collapsed)
      {
         ChartRedraw(m_chart_id);
         return;
      }

      // 2. Status Strip
      SetText("S2_ENTRIES",
              snap.new_entries_allowed ? "ENTRIES: ON" : "ENTRIES: OFF",
              snap.new_entries_allowed ? OB_CLR_BUY : OB_CLR_NEUTRAL);
      SetText("S2_MARKET", "MKT: " + StatusToString(snap.market_status), StatusColor(snap.market_status));

      // Enforce: missing/unloaded AI model can never show ACTIVE
      ENUM_SYSTEM_STATUS effective_ai_status = snap.ai_status;
      if(snap.ai.status != STATUS_ACTIVE)
         effective_ai_status = snap.ai.status;
      SetText("S2_AI", "AI: " + StatusToString(effective_ai_status), StatusColor(effective_ai_status));
      SetText("S2_GATE", "GATE: " + StatusToString(snap.risk_gate_status), StatusColor(snap.risk_gate_status));
      SetText("S2_EXEC",
              "EXEC: " + StatusToString(snap.execution_status) + " | SAFE MODE: " +
              (snap.safe_mode ? ("ON (" + SafeModeReasonToString(snap.safe_mode_reason) + ")") : "OFF"),
              snap.safe_mode ? OB_CLR_SELL : StatusColor(snap.execution_status));

      // 3. Market
      SetText("S3_L1",
              StringFormat("Class: %s | Bid: %s | Ask: %s",
                           AssetClassToString(snap.asset_class),
                           DoubleToString(snap.bid, digits),
                           DoubleToString(snap.ask, digits)),
              OB_CLR_TEXT);
      SetText("S3_L2",
              StringFormat("Spread: %.1f pts | ATR: %.1f pts | Age: %ds",
                           snap.spread_points, snap.atr_points, snap.quote_age_sec),
              OB_CLR_TEXT_SEC);
      SetText("S3_L3",
              "Regime: " + RegimeToString(snap.regime) + " | MTF: " + snap.mtf_bias,
              RegimeColor(snap.regime));

      // 4. AI (missing model = ERROR / NOT AVAILABLE, never ACTIVE)
      bool ai_active = (snap.ai.status == STATUS_ACTIVE && snap.ai.model_version != "" && snap.ai.model_version != "N/A");
      ENUM_SYSTEM_STATUS ai_disp_status = ai_active ? STATUS_ACTIVE :
                                          (snap.ai.status == STATUS_ACTIVE ? STATUS_NOT_AVAILABLE : snap.ai.status);
      SetText("S4_L1",
              "Status: " + StatusToString(ai_disp_status) + " | Model: " +
              (snap.ai.model_version != "" ? snap.ai.model_version : "N/A"),
              StatusColor(ai_disp_status));
      if(ai_active)
      {
         SetText("S4_L2",
                 StringFormat("Dir: %s | B: %.1f%%  S: %.1f%%  H: %.1f%% | %.1f ms",
                              snap.ai.direction_label,
                              snap.ai.prob_buy * 100.0,
                              snap.ai.prob_sell * 100.0,
                              snap.ai.prob_hold * 100.0,
                              snap.ai.inference_ms),
                 OB_CLR_TEXT);
      }
      else
      {
         SetText("S4_L2", "Dir: HOLD | B: --  S: --  H: -- | 0.0 ms", OB_CLR_TEXT_SEC);
      }
      SetText("S4_L3",
              "AI Regime: " + RegimeToString(snap.ai.ai_regime) + " | Rec: " + AIRecoveryToString(snap.ai.ai_recovery),
              OB_CLR_TEXT_SEC);
      SetText("S4_L4",
              StringFormat("Edge: %.1f%% (%s) | Calib T: %.2f",
                           snap.ai.prob_margin * 100.0,
                           (snap.ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN ? "DECISIVE" : "AMBIGUOUS"),
                           snap.ai.calibration_temp),
              (snap.ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN) ? OB_CLR_TEXT : OB_CLR_TEXT_SEC);

      // 5. Signal
      SetText("S5_L1",
              StringFormat("%s | %s | Conf: %.1f%% (%s)",
                           DirectionToString(snap.signal.direction),
                           snap.signal.strategy_name,
                           snap.signal.confidence,
                           ConfidenceBandToString(snap.signal.confidence_band)),
              DirectionColor(snap.signal.direction));
      SetText("S5_L2",
              StringFormat("Entry: %s | SL: %s | TP: %s | R: %.2f",
                           DoubleToString(snap.signal.entry_price, digits),
                           DoubleToString(snap.signal.stop_loss, digits),
                           DoubleToString(snap.signal.take_profit, digits),
                           snap.signal.expected_r),
              OB_CLR_TEXT_SEC);
      string rat = (snap.signal.rationale != "") ? snap.signal.rationale : "--";
      SetText("S5_L3", "Rationale: " + Truncate(rat, 56), OB_CLR_TEXT_SEC);

      // 6. Position / Basket
      SetText("S6_L1",
              StringFormat("Open: %d (B:%d S:%d) | NetVol: %.2f (B:%.2f S:%.2f)",
                           snap.positions.total_count,
                           snap.positions.buy_count,
                           snap.positions.sell_count,
                           snap.positions.net_volume,
                           snap.positions.buy_volume,
                           snap.positions.sell_volume),
              OB_CLR_TEXT);
      color pnl_clr = (snap.positions.net_floating_pnl > 0.0) ? OB_CLR_BUY :
                      ((snap.positions.net_floating_pnl < 0.0) ? OB_CLR_SELL : OB_CLR_TEXT_SEC);
      SetText("S6_L2",
              StringFormat("Float PnL: %.2f | Risk: %.2f | BE: %s",
                           snap.positions.net_floating_pnl,
                           snap.positions.open_risk_money,
                           DoubleToString(snap.basket.breakeven_price, digits)),
              pnl_clr);

      // 7. Recovery
      SetText("S7_L1",
              StringFormat("GRID: %s (%s) | Levels: %d/%d | Mult: %.1fx",
                           snap.grid_enabled ? "ON" : "OFF",
                           StatusToString(snap.grid_status),
                           snap.grid_levels,
                           snap.grid_max_levels,
                           OB_GRID_MULTIPLIER_STRICT),
              snap.grid_enabled ? StatusColor(snap.grid_status) : OB_CLR_NEUTRAL);
      SetText("S7_L2",
              StringFormat("HEDGE: %s (%s) | Vol: %.2f (%.1f%%)",
                           snap.hedge_enabled ? "ON" : "OFF",
                           StatusToString(snap.hedge_status),
                           snap.hedge_volume,
                           snap.hedge_ratio * 100.0),
              snap.hedge_enabled ? StatusColor(snap.hedge_status) : OB_CLR_NEUTRAL);

      // 8. Risk
      SetText("S8_L1",
              StringFormat("Bal: %.2f | Eq: %.2f | FreeM: %.2f | ML: %.1f%%",
                           snap.balance, snap.equity, snap.free_margin, snap.margin_level),
              OB_CLR_TEXT);
      SetText("S8_L2",
              StringFormat("DD Day: %.2f%% | Tot: %.2f%% | Bsk: %.2f%% | Tier: %s",
                           snap.daily_dd_pct, snap.total_dd_pct, snap.basket_dd_pct,
                           DDBandToString(snap.dd_band)),
              DDBandColor(snap.dd_band));
      if(snap.last_risk_gate.passed)
      {
         SetText("S8_L3",
                 StringFormat("RISK GATE: PASS | Vol: %.2f | Risk: %.2f%%",
                              snap.last_risk_gate.allowed_volume,
                              snap.last_risk_gate.estimated_risk_pct),
                 OB_CLR_BUY);
      }
      else
      {
         SetText("S8_L3",
                 "RISK GATE: BLOCK (" + Truncate(snap.last_risk_gate.block_code + ": " + snap.last_risk_gate.reason, 44) + ")",
                 OB_CLR_SELL);
      }

      // 9. Controls & Footer
      SetButtonStyle(m_btn_entries,
                     snap.new_entries_allowed ? "ENTRIES: ON" : "ENTRIES: OFF",
                     snap.new_entries_allowed ? OB_CLR_BUY : OB_CLR_NEUTRAL,
                     OB_CLR_SECONDARY,
                     snap.new_entries_allowed ? OB_CLR_BUY : OB_CLR_BORDER);

      SetButtonStyle(m_btn_safe,
                     snap.safe_mode ? "SAFE MODE: ON" : "SAFE MODE: OFF",
                     snap.safe_mode ? OB_CLR_SELL : OB_CLR_TEXT,
                     OB_CLR_SECONDARY,
                     snap.safe_mode ? OB_CLR_SELL : OB_CLR_BORDER);

      SetButtonStyle(m_btn_grid,
                     snap.grid_enabled ? "GRID: ON" : "GRID: OFF",
                     snap.grid_enabled ? OB_CLR_WARNING : OB_CLR_NEUTRAL,
                     OB_CLR_SECONDARY,
                     snap.grid_enabled ? OB_CLR_WARNING : OB_CLR_BORDER);

      SetButtonStyle(m_btn_hedge,
                     snap.hedge_enabled ? "HEDGE: ON" : "HEDGE: OFF",
                     snap.hedge_enabled ? OB_CLR_WARNING : OB_CLR_NEUTRAL,
                     OB_CLR_SECONDARY,
                     snap.hedge_enabled ? OB_CLR_WARNING : OB_CLR_BORDER);

      if(!m_reset_confirm_pending)
         SetButtonStyle(m_btn_reset, "RESET DAILY", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER);

      color tr_clr     = OB_CLR_INFO;
      string tr_lbl    = "TRAIN MODEL";
      color tr_txt_clr = OB_CLR_TEXT_SEC;

      if(snap.train_status == TRAIN_EXPORTING)
      {
         tr_clr     = OB_CLR_WARNING;
         tr_lbl     = "EXPORTING...";
         tr_txt_clr = OB_CLR_WARNING;
      }
      else if(snap.train_status == TRAIN_WAITING_PYTHON || snap.train_status == TRAIN_TRAINING)
      {
         tr_clr     = OB_CLR_WARNING;
         tr_lbl     = "TRAINING...";
         tr_txt_clr = OB_CLR_WARNING;
      }
      else if(snap.train_status == TRAIN_READY)
      {
         tr_clr     = OB_CLR_BUY;
         tr_lbl     = "TRAIN MODEL";
         tr_txt_clr = OB_CLR_BUY;
      }
      else if(snap.train_status == TRAIN_ERROR)
      {
         tr_clr     = OB_CLR_SELL;
         tr_lbl     = "TRAIN FAILED";
         tr_txt_clr = OB_CLR_SELL;
      }
      else if(snap.train_status == TRAIN_BLOCKED_TESTER)
      {
         tr_clr     = OB_CLR_NEUTRAL;
         tr_lbl     = "TRAIN BLOCKED";
         tr_txt_clr = OB_CLR_TEXT_SEC;
      }
      SetButtonStyle(m_btn_train, tr_lbl, tr_clr, OB_CLR_SECONDARY,
                     (snap.train_status == TRAIN_BLOCKED_TESTER) ? OB_CLR_BORDER : tr_clr);

      string tr_status_line = (snap.train_status_text != "") ? snap.train_status_text : TrainStatusToString(snap.train_status);
      SetText("S9_TRN", "Train: " + Truncate(tr_status_line, 58), tr_txt_clr);

      SetText("S9_ORD",
              StringFormat("Last Order: %s | Ret: %u (%s) | Err: %d",
                           snap.last_order.action_label,
                           snap.last_order.retcode,
                           Truncate(snap.last_order.retcode_desc, 16),
                           snap.last_order.last_error),
              snap.last_order.success ? OB_CLR_BUY : OB_CLR_TEXT_SEC);

      string evt_time = (snap.last_event_time > 0) ? TimeToString(snap.last_event_time, TIME_SECONDS) : "--:--:--";
      string err_msg  = (snap.last_error_text != "") ? Truncate(snap.last_error_text, 28) : "--";
      SetText("S9_ERR",
              "Event: " + evt_time + " | Up: " + FormatUptime(snap.uptime_sec) + " | Msg: " + err_msg,
              (snap.last_error_text != "") ? OB_CLR_WARNING : OB_CLR_TEXT_SEC);

      ChartRedraw(m_chart_id);
   }

   //--- Handle chart button clicks; emits command request to backend
   ENUM_UI_COMMAND   OnChartEvent(const int id, const long &lparam,
                                  const double &dparam, const string &sparam)
   {
      if(!m_initialized || m_headless_skip)
         return UI_CMD_NONE;

      if(id != CHARTEVENT_OBJECT_CLICK)
         return UI_CMD_NONE;

      // Reset visual pressed state immediately
      if(ObjectFind(m_chart_id, sparam) >= 0)
         ObjectSetInteger(m_chart_id, sparam, OBJPROP_STATE, false);

      if(sparam == m_btn_collapse)
      {
         SetCollapsed(!m_collapsed);
         return UI_CMD_TOGGLE_COLLAPSE;
      }
      for(int i = 0; i < OB_SEC_COUNT; i++)
      {
         if(sparam == m_btn_sec[i])
         {
            m_sec_collapsed[i] = !m_sec_collapsed[i];
            if(!m_collapsed)
            {
               ApplyVisibility();
               ChartRedraw(m_chart_id);
            }
            return UI_CMD_NONE;
         }
      }
      if(sparam == m_btn_entries)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TOGGLE_NEW_ENTRIES;
      }
      if(sparam == m_btn_safe)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TOGGLE_SAFE_MODE;
      }
      if(sparam == m_btn_estop)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_EMERGENCY_STOP;
      }
      if(sparam == m_btn_grid)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TOGGLE_GRID;
      }
      if(sparam == m_btn_hedge)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TOGGLE_HEDGE;
      }
      if(sparam == m_btn_reset)
      {
         ulong now_ms = GetTickCount64();
         if(!m_reset_confirm_pending || (now_ms - m_reset_confirm_ts_ms) >= OB_UI_RESET_CONFIRM_MS)
         {
            m_reset_confirm_pending = true;
            m_reset_confirm_ts_ms   = now_ms;
            SetButtonStyle(m_btn_reset, "CONFIRM RESET?", OB_CLR_WARNING, OB_CLR_SECONDARY, OB_CLR_WARNING);
            ChartRedraw(m_chart_id);
            return UI_CMD_NONE;
         }
         m_reset_confirm_pending = false;
         SetButtonStyle(m_btn_reset, "RESET DAILY", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER);
         ChartRedraw(m_chart_id);
         return UI_CMD_RESET_DAILY_STATS;
      }
      if(sparam == m_btn_train)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TRAIN_MODEL;
      }
      if(sparam == m_btn_reload)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_RELOAD_AI;
      }

      return UI_CMD_NONE;
   }
};
//=== END BUNDLED: Include/Interface/Dashboard.mqh ===

//--- AI / ONNX (Local Only, Advisory)

//--- Strategy & Signal Coordinator

//--- Risk & Execution

//--- Optional Recovery (Grid & Hedge OFF by default)

//--- Dashboard UI

//+------------------------------------------------------------------+
//| Input Parameters (All Clamped & Validated at Init)               |
//+------------------------------------------------------------------+
input group "=== 1. Core & Instance Mode ==="
input long              InpMagicNumber          = OB_ASSET_MAGIC;         // Magic Number (Unique per Symbol+Account)
input ENUM_TRADING_MODE InpTradingMode          = MODE_SCAN_ONLY;          // Trading Mode (Default: SCAN_ONLY)
input bool              InpAllowNewEntries      = false;                   // Allow New Entries (Default: false)
input ENUM_TARGET_ASSET InpTargetAsset          = OB_ASSET_TARGET;         // Target Asset Profile (Auto or Override)
input ENUM_TIMEFRAMES   InpRegimeTF             = PERIOD_H1;               // Regime Timeframe
input ENUM_TIMEFRAMES   InpEntryTF              = PERIOD_M5;               // Entry & AI Feature Timeframe

input group "=== 2. Local AI / ONNX ==="
input bool              InpONNXRequired         = true;                    // Require Valid Local ONNX Model
input ENUM_TRAIN_PERIOD InpTrainPeriod          = TRAIN_PERIOD_90D;        // Training Lookback Period
input int               InpTrainCustomM5Bars    = 20000;                   // Custom Training M5 Bars (if CUSTOM)
input string            InpPythonPath           = "python";                // Python Executable Path (Auto-Train)
input string            InpTrainScriptPath      = "E:\\AntigravityEA\\OmniBrain\\Training\\train_watcher.py"; // Trainer Script Path

input group "=== 3. Optional Recovery (OFF by Default) ==="
input bool              InpUseGrid              = false;                   // Enable ATR Grid (1.0x Strict, No Martingale)
input bool              InpUseHedge             = false;                   // Enable Cost-Aware Hedge (Hedging Accounts)
input int               InpMaxGridLevels        = 3;                       // Max Grid Levels
input double            InpMaxHedgeRatio        = 0.50;                    // Max Hedge Volume Ratio (0.0 - 1.0)

input group "=== 4. Risk & Drawdown Limits ==="
input double            InpRiskPerTradePct      = 0.50;                    // Risk Per Trade (% Equity)
input double            InpMaxDailyDDPct        = 3.00;                    // Max Daily Equity Drawdown (%)
input double            InpMaxTotalDDPct        = 8.00;                    // Max Total Peak-to-Trough Drawdown (%)
input double            InpMaxBasketDDPct       = 4.00;                    // Max Basket Drawdown (%)
input ENUM_SPREAD_MODE  InpSpreadMode           = SPREAD_MODE_AUTO_HIST;   // Max Spread Mode (Auto Historical vs Manual)
input double            InpMaxSpreadPoints      = 50.0;                    // Max Allowed Spread (Points, if Manual)
input ENUM_SPREAD_MODE  InpDeviationMode        = SPREAD_MODE_AUTO_HIST;   // Max Deviation Mode (Auto Historical vs Manual)

input group "=== 5. Safety, Execution & UI ==="
input int               InpMaxQuoteAgeSec       = 15;                      // Max Quote Age (Seconds)
input int               InpMaxConsecutiveErrors = 5;                       // Max Consecutive Execution Errors
input int               InpExecutionRetries     = 3;                       // Max Order Send Retries
input int               InpSlippagePoints       = 20;                      // Max Deviation (Points)
input bool              InpEnableFileLog        = true;                    // Enable Structured File Logging
input bool              InpShowDashboard        = true;                    // Show Institutional Dashboard UI

//+------------------------------------------------------------------+
//| Global Subsystem Instances                                       |
//+------------------------------------------------------------------+
CSystemManager      g_system;
CIdentityGuard      g_identity;
CSymbolSpec         g_spec;
CAssetProfile       g_profile;
CStateManager       g_state;
CLogger             g_logger;
CPerformanceMonitor g_perf;

CAIManager          g_ai;
CModelTrainer       g_trainer;
CSignalCoordinator  g_signal;

CRiskManager        g_risk;
CPositionTracker    g_pos;
CBasketTracker      g_basket;
CExecutionEngine    g_exec;
CExitManager        g_exit;
CRecoveryManager    g_recovery;
CDashboard          g_dashboard;

//+------------------------------------------------------------------+
//| Runtime State Snapshots                                          |
//+------------------------------------------------------------------+
PositionSummary     g_pos_sum;
BasketSummary       g_basket_sum;
SignalStruct        g_last_signal;
OrderResultInfo     g_last_order;
datetime            g_last_traded_bar_time = 0;
datetime            g_last_grid_bar_time   = 0;
double              g_prev_close_ref       = 0.0;
int                 g_active_deviation_pts = 20;
bool                g_state_dirty          = false;

//+------------------------------------------------------------------+
//| Helper: Map Training Lookback Preset to (M5, H1) Bar Counts      |
//+------------------------------------------------------------------+
void ResolveTrainingBars(const ENUM_TRAIN_PERIOD period,
                         const int custom_m5_bars,
                         int &out_m5_bars,
                         int &out_h1_bars)
{
   switch(period)
   {
      case TRAIN_PERIOD_30D:
         out_m5_bars = 8640;
         out_h1_bars = 720;
         break;
      case TRAIN_PERIOD_90D:
         out_m5_bars = 25920;
         out_h1_bars = 2160;
         break;
      case TRAIN_PERIOD_180D:
         out_m5_bars = 51840;
         out_h1_bars = 4320;
         break;
      case TRAIN_PERIOD_365D:
         out_m5_bars = 105120;
         out_h1_bars = 8760;
         break;
      case TRAIN_PERIOD_CUSTOM:
      default:
         out_m5_bars = MathMax(500, custom_m5_bars);
         out_h1_bars = MathMax(100, out_m5_bars / 12);
         break;
   }
}

//+------------------------------------------------------------------+
//| Helper: Resolve Effective Execution Deviation Points             |
//+------------------------------------------------------------------+
int ResolveEffectiveDeviationPoints(const AssetProfileConfig &profile)
{
   if(InpDeviationMode == SPREAD_MODE_AUTO_HIST)
   {
      const double auto_dev = (profile.recommended_deviation_points > 0.0)
                              ? profile.recommended_deviation_points
                              : profile.max_slippage_points;
      if(auto_dev > 0.0)
         return (int)MathMax(1.0, MathRound(auto_dev));
   }
   return MathMax(1, InpSlippagePoints);
}

//+------------------------------------------------------------------+
//| Helper: Build Validated Raw Config from Inputs                   |
//+------------------------------------------------------------------+
SystemInputConfig BuildRawConfig()
{
   SystemInputConfig cfg;
   cfg.Reset();
   cfg.magic_number           = InpMagicNumber;
   cfg.trading_mode           = InpTradingMode;
   cfg.allow_new_entries      = InpAllowNewEntries;
   cfg.use_grid               = InpUseGrid;
   cfg.use_hedge              = InpUseHedge;
   cfg.onnx_required          = InpONNXRequired;
   cfg.risk_per_trade_pct     = InpRiskPerTradePct;
   cfg.max_daily_dd_pct       = InpMaxDailyDDPct;
   cfg.max_total_dd_pct       = InpMaxTotalDDPct;
   cfg.max_basket_dd_pct      = InpMaxBasketDDPct;
   cfg.spread_mode            = InpSpreadMode;
   cfg.max_spread_points      = InpMaxSpreadPoints;
   cfg.max_grid_levels        = InpMaxGridLevels;
   cfg.max_hedge_ratio        = InpMaxHedgeRatio;
   cfg.max_quote_age_sec      = InpMaxQuoteAgeSec;
   cfg.max_consecutive_errors = InpMaxConsecutiveErrors;
   return cfg;
}

//+------------------------------------------------------------------+
//| Helper: Sync Positions & Basket from Server Truth                |
//+------------------------------------------------------------------+
void SyncServerState()
{
   const SystemInputConfig cfg  = g_system.GetConfig();
   const SymbolSpecInfo    spec = g_spec.GetSpec();
   const double            eq   = AccountInfoDouble(ACCOUNT_EQUITY);

   g_pos.Sync(cfg.magic_number, g_pos_sum);
   g_basket.Update(g_pos, g_pos_sum, spec, eq, 0.0, g_basket_sum);
   g_state_dirty = false;
}

//+------------------------------------------------------------------+
//| Helper: Execute Hedge Close or Reduce (Risk Reduction)           |
//+------------------------------------------------------------------+
bool ExecuteHedgeExitOrReduce(const RecoveryDecision &dec,
                              const SymbolSpecInfo &spec,
                              const double close_vol_target)
{
   if(g_pos_sum.total_count <= 0 || dec.direction == DIR_NONE)
      return false;

   const ENUM_POSITION_TYPE target_type = (dec.direction == DIR_BUY) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   double remaining = close_vol_target;
   bool   any_ok    = false;

   for(int i = g_pos.GetCount() - 1; i >= 0; i--)
   {
      TrackedPosition tp;
      if(!g_pos.GetAt(i, tp))
         continue;
      if(tp.type != target_type)
         continue;

      if(dec.action == REC_ACTION_HEDGE_CLOSE || remaining >= tp.volume - 1e-9)
      {
         if(g_exec.ClosePosition(tp.ticket, spec, "OB_HEDGE_CLOSE", g_risk, g_last_order))
         {
            any_ok = true;
            const double filled = (g_last_order.filled_volume > 0.0) ? g_last_order.filled_volume : tp.volume;
            remaining = MathMax(0.0, remaining - filled);
         }
      }
      else if(remaining >= spec.volume_min - 1e-9)
      {
         if(g_exec.PartialClosePosition(tp.ticket, remaining, spec, "OB_HEDGE_REDUCE", g_risk, g_last_order))
         {
            any_ok = true;
            const double filled = (g_last_order.filled_volume > 0.0) ? g_last_order.filled_volume : remaining;
            remaining = MathMax(0.0, remaining - filled);
         }
      }

      if(dec.action == REC_ACTION_HEDGE_REDUCE && remaining < spec.volume_min - 1e-9)
         break;
   }
   return any_ok;
}

//+------------------------------------------------------------------+
//| Helper: Build Backend DashboardSnapshot & Push to UI             |
//+------------------------------------------------------------------+
void UpdateDashboard(const bool force = false)
{
   if(!InpShowDashboard)
      return;
   if(!g_dashboard.ShouldUpdate(force))
      return;

   DashboardSnapshot snap;
   snap.Reset();

   const SystemInputConfig  cfg     = g_system.GetConfig();
   const SymbolSpecInfo     spec    = g_spec.GetSpec();
   const AssetProfileConfig profile = g_profile.GetProfile();
   const AIStatusInfo       ai_info = g_ai.GetStatusInfo();

   MqlTick tick;
   const bool has_tick = g_spec.GetCurrentTick(tick);

   // 1. Header
   snap.ea_name           = OB_MAAT_NAME;
   snap.ea_version        = OB_MAAT_VERSION;
   snap.symbol            = _Symbol;
   snap.active_timeframes = "D1/H4/H1/M15/M5";
   snap.magic_number      = cfg.magic_number;
   snap.trading_mode      = cfg.trading_mode;
   snap.safe_mode         = (g_system.IsSafeMode() || g_risk.IsSafeMode());
   snap.safe_mode_reason  = (g_risk.IsSafeMode() && g_risk.GetSafeModeReason() != SAFE_NONE)
                            ? g_risk.GetSafeModeReason()
                            : g_system.GetSafeModeReason();

   if(snap.safe_mode)
      snap.instance_status = STATUS_BLOCKED;
   else if(cfg.trading_mode == MODE_SCAN_ONLY)
      snap.instance_status = STATUS_INACTIVE;
   else
      snap.instance_status = STATUS_ACTIVE;

   // 2. Status Strip
   snap.new_entries_allowed = (g_system.IsNewEntriesAllowed() && !g_risk.IsSafeMode());
   snap.market_status       = (spec.is_valid && g_spec.IsTradeAllowedOnSymbol() &&
                               g_spec.GetQuoteAgeSeconds() <= cfg.max_quote_age_sec)
                              ? STATUS_ACTIVE : STATUS_BLOCKED;
   snap.ai_status           = ai_info.status;
   snap.last_risk_gate      = g_risk.GetLastGateResult();
   snap.risk_gate_status    = snap.last_risk_gate.passed ? STATUS_ACTIVE :
                              ((snap.last_risk_gate.block_code == "INIT") ? STATUS_NOT_VALIDATED : STATUS_BLOCKED);
   snap.execution_status    = (cfg.trading_mode == MODE_SCAN_ONLY) ? STATUS_INACTIVE :
                              (snap.safe_mode ? STATUS_BLOCKED : STATUS_ACTIVE);

   // 3. Market
   snap.asset_class   = profile.asset_class;
   snap.bid           = has_tick ? tick.bid : 0.0;
   snap.ask           = has_tick ? tick.ask : 0.0;
   snap.spread_points = g_spec.GetSpreadPoints();
   snap.atr_points    = g_signal.GetATRPoints();
   snap.regime        = g_signal.GetRegimeType();
   snap.mtf_bias      = g_signal.GetMTFBiasLabel();
   snap.quote_age_sec = g_spec.GetQuoteAgeSeconds();

   // 4. AI
   snap.ai = ai_info;

   // 5. Signal
   snap.signal = g_last_signal;

   // 6. Position / Basket
   snap.positions = g_pos_sum;
   snap.basket    = g_basket_sum;

   // 7. Recovery
   g_recovery.FillDashboardSnapshot(snap);

   // 8. Risk
   snap.balance       = AccountInfoDouble(ACCOUNT_BALANCE);
   snap.equity        = AccountInfoDouble(ACCOUNT_EQUITY);
   snap.free_margin   = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   snap.margin_level  = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   snap.daily_dd_pct  = g_risk.GetDailyDDPct();
   snap.total_dd_pct  = g_risk.GetTotalDDPct();
   snap.basket_dd_pct = g_risk.GetBasketDDPct();
   snap.dd_band       = g_risk.GetDDBand();

   // 9. Footer
   snap.last_order        = g_last_order;
   snap.last_event_time   = g_logger.GetLastEventTime();
   snap.last_error_text   = g_logger.GetLastErrorText();
   snap.uptime_sec        = g_perf.GetUptimeSeconds();
   snap.train_status      = g_trainer.GetStatus();
   snap.train_status_text = g_trainer.GetStatusText();

   g_dashboard.Update(snap, force);
}

//+------------------------------------------------------------------+
//| Main Processing Cycle                                            |
//+------------------------------------------------------------------+
void RunCycle(const bool force_eval)
{
   g_perf.BeginCycle();
   g_identity.Heartbeat();

   if(g_identity.HasMagicConflict())
   {
      g_system.TriggerSafeMode(SAFE_MAGIC_CONFLICT, "Duplicate account+symbol+Magic detected");
      g_risk.SetMagicConflict(true);
   }

   g_spec.Refresh();
   const SystemInputConfig cfg = g_system.GetConfig();
   g_profile.BuildProfile(g_spec, cfg.max_spread_points, InpTargetAsset, InpSpreadMode, (double)InpSlippagePoints);
   const SymbolSpecInfo     spec    = g_spec.GetSpec();
   const AssetProfileConfig profile = g_profile.GetProfile();
   const int eff_dev = ResolveEffectiveDeviationPoints(profile);
   if(eff_dev != g_active_deviation_pts)
   {
      g_active_deviation_pts = eff_dev;
      g_exec.Init(cfg.magic_number, InpExecutionRetries, g_active_deviation_pts);
   }

   if(!spec.is_valid)
      g_system.TriggerSafeMode(SAFE_MISSING_SPEC, "Invalid SymbolSpec");

   g_state.UpdateEquityAndRollover();
   SyncServerState();

   const double equity       = AccountInfoDouble(ACCOUNT_EQUITY);
   const double free_margin  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   const double margin_level = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);

   MqlTick tick;
   double spread_pts = 0.0;
   int    quote_age  = 999999;
   double bid = 0.0, ask = 0.0;
   if(g_spec.GetTickMetrics(tick, spread_pts, quote_age))
   {
      bid = tick.bid;
      ask = tick.ask;
   }

   // 1. Local AI / ONNX update (new-bar / event cadence)
   const datetime entry_bar_time = iTime(_Symbol, InpEntryTF, 0);
   g_ai.Update(entry_bar_time, g_pos_sum, g_basket_sum, equity, margin_level, force_eval);
   const AIStatusInfo ai_info = g_ai.GetStatusInfo();

   // 2. Regime, MTF & Strategy SignalCoordinator
   const bool sig_ok = g_signal.Evaluate(spec, profile, ai_info, bid, ask, spread_pts, g_last_signal);
   const ENUM_REGIME_TYPE regime  = g_signal.GetRegimeType();
   const double           atr_pts = g_signal.GetATRPoints();

   static datetime s_last_block_log_bar = 0;
   const bool is_new_log_bar = (entry_bar_time > 0 && entry_bar_time != s_last_block_log_bar);
   if(is_new_log_bar && !sig_ok)
   {
      g_logger.Info("STRATEGY", "NO_ENTRY", g_last_signal.rationale);
      s_last_block_log_bar = entry_bar_time;
   }
   if(is_new_log_bar && g_ai.IsDriftWarning())
      g_logger.Warn("AI", "DRIFT_WARN", StringFormat("drift_ema=%.2f conf_ema=%.2f", g_ai.GetFeatureDriftEMA(), g_ai.GetConfidenceEMA()));

   // 3. Risk Health & Safe Mode evaluation
   g_risk.UpdateHealth(cfg, spec, profile, ai_info, g_basket_sum, regime, spread_pts, quote_age, TimeTradeServer());

   const bool mem_healthy = g_perf.IsMemoryHealthy();
   static datetime s_last_mem_warn = 0;
   if(!mem_healthy && (TimeCurrent() - s_last_mem_warn) >= 60)
   {
      s_last_mem_warn = TimeCurrent();
      g_logger.Warn("PERF", "MEM_HIGH", StringFormat("Used=%dMB Handles=%d", g_perf.GetUsedMemoryMB(), g_perf.GetActiveHandles()));
   }

   // 4. Unified ExitManager (always runs before any new exposure)
   if(g_exit.ManageExits(g_pos, g_pos_sum, g_basket_sum, spec, profile, ai_info,
                         cfg, g_risk, g_exec, regime, spread_pts, quote_age, atr_pts, g_last_order))
   {
      SyncServerState();
   }

   // 5. Optional Recovery (Hedge Exit/Reduce -> Grid Add -> Hedge Open)
   double gap_pts = 0.0;
   if(spec.point > 0.0)
   {
      const double prev_c = iClose(_Symbol, InpEntryTF, 1);
      const double cur_o  = iOpen(_Symbol, InpEntryTF, 0);
      if(prev_c > 0.0 && cur_o > 0.0)
         gap_pts = MathAbs(cur_o - prev_c) / spec.point;
   }

   const bool strong_opposing = (g_basket_sum.is_active &&
                                 ((g_basket_sum.primary_direction == DIR_BUY  && regime == REGIME_BEAR_TREND) ||
                                  (g_basket_sum.primary_direction == DIR_SELL && regime == REGIME_BULL_TREND)));
   const bool entries_ok = (g_system.IsNewEntriesAllowed() && !g_risk.IsSafeMode());

   RecoveryDecision rec = g_recovery.Evaluate(spec, profile, g_basket_sum, cfg.trading_mode,
                                              entries_ok, (g_system.IsSafeMode() || g_risk.IsSafeMode()),
                                              g_risk.GetDDBand(), regime, strong_opposing,
                                              bid, ask, atr_pts, gap_pts,
                                              quote_age, cfg.max_quote_age_sec,
                                              free_margin, margin_level);

   if(rec.action == REC_ACTION_HEDGE_CLOSE || rec.action == REC_ACTION_HEDGE_REDUCE)
   {
      if(cfg.trading_mode != MODE_SCAN_ONLY)
      {
         RiskGateResult rg_red;
         const double ref_p = (rec.direction == DIR_BUY) ? bid : ask;
         if(g_risk.ValidateRiskReduction(rec.direction, ref_p, rec.volume, cfg, spec, profile,
                                         ai_info, g_pos_sum, regime, spread_pts, quote_age, rg_red))
         {
            if(ExecuteHedgeExitOrReduce(rec, spec, rec.volume))
               SyncServerState();
         }
      }
   }
   else if(rec.action == REC_ACTION_GRID_ADD && entry_bar_time != g_last_grid_bar_time)
   {
      RiskGateResult rg_grid;
      const double entry_p = (rec.direction == DIR_BUY) ? ask : bid;
      const double sl_dist = (atr_pts > 0.0 && spec.point > 0.0) ? (atr_pts * profile.default_sl_atr_mult * spec.point) : 0.0;
      const double sl_p    = (sl_dist > 0.0) ? ((rec.direction == DIR_BUY) ? entry_p - sl_dist : entry_p + sl_dist) : 0.0;

      g_risk.ValidateGridAdd(rec.direction, entry_p, sl_p, rec.volume, cfg, spec, profile,
                             ai_info, g_pos_sum, regime, spread_pts, quote_age, rg_grid);
      g_recovery.ApplyRiskGate(rec, rg_grid);

      if(rec.action == REC_ACTION_GRID_ADD && rec.risk_gate_passed && cfg.trading_mode != MODE_SCAN_ONLY)
      {
         if(g_exec.OpenPosition(rec.direction, rec.volume, sl_p, 0.0, spec, "OB_GRID_ADD", g_risk, g_last_order))
         {
            g_last_grid_bar_time = entry_bar_time;
            SyncServerState();
         }
      }
   }
   else if(rec.action == REC_ACTION_HEDGE_OPEN)
   {
      RiskGateResult rg_hedge;
      const double entry_p  = (rec.direction == DIR_BUY) ? ask : bid;
      const double hedge_sl = rec.hedge_eval.suggested_sl;

      g_risk.ValidateHedgeAdd(rec.direction, entry_p, hedge_sl, rec.volume, cfg, spec, profile,
                              ai_info, g_pos_sum, regime, spread_pts, quote_age, rg_hedge);
      g_recovery.ApplyRiskGate(rec, rg_hedge);

      if(rec.action == REC_ACTION_HEDGE_OPEN && rec.risk_gate_passed && cfg.trading_mode != MODE_SCAN_ONLY)
      {
         if(g_exec.OpenPosition(rec.direction, rec.volume, hedge_sl, 0.0, spec, "OB_HEDGE_OPEN", g_risk, g_last_order))
            SyncServerState();
      }
   }

   // 6. New Entry Execution (Strict RiskGate + One Entry per Bar + No Pending Dups)
   if(entries_ok &&
      g_last_signal.is_valid &&
      g_last_signal.direction != DIR_NONE &&
      g_last_signal.bar_time > 0 &&
      g_last_signal.bar_time != g_last_traded_bar_time &&
      g_pos.CountPendingOrders(cfg.magic_number) == 0)
   {
      string val_err = "";
      if(CValidator::ValidateSignal(g_last_signal, spec, val_err))
      {
         RiskGateResult rg_entry;
         if(g_risk.ValidateNewEntry(g_last_signal, cfg, spec, profile, ai_info,
                                    g_pos_sum, spread_pts, quote_age, rg_entry))
         {
            if(rg_entry.passed && rg_entry.allowed_volume > 0.0)
            {
               const string cmt = "OB_" + g_last_signal.strategy_name;
               if(g_exec.OpenPosition(g_last_signal.direction, rg_entry.allowed_volume,
                                      g_last_signal.stop_loss, g_last_signal.take_profit,
                                      spec, cmt, g_risk, g_last_order))
               {
                  g_last_traded_bar_time = g_last_signal.bar_time;
                  g_logger.Info("EXEC", "ENTRY_OPEN",
                                StringFormat("%s vol=%.2f ticket=%I64u",
                                             DirectionToString(g_last_signal.direction),
                                             g_last_order.filled_volume,
                                             g_last_order.order_ticket));
                  SyncServerState();
               }
               else
               {
                  g_logger.Error("EXEC", "ENTRY_FAIL",
                                 StringFormat("%s (%d)", g_last_order.retcode_desc, g_last_order.last_error));
               }
            }
         }
         else if(is_new_log_bar)
         {
            g_logger.Info("RISK", "ENTRY_BLOCKED", rg_entry.block_code + ": " + rg_entry.reason);
            s_last_block_log_bar = entry_bar_time;
         }
      }
      else if(is_new_log_bar)
      {
         g_logger.Warn("VALIDATOR", "SIGNAL_INVALID", val_err);
         s_last_block_log_bar = entry_bar_time;
      }
   }

   g_perf.EndCycle();
   if(mem_healthy)
      UpdateDashboard(false);
}

//+------------------------------------------------------------------+
//| Expert Initialization                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   g_pos_sum.Reset();
   g_basket_sum.Reset();
   g_last_signal.Reset();
   g_last_order.Reset();
   g_last_traded_bar_time = 0;
   g_last_grid_bar_time   = 0;

   const SystemInputConfig raw_cfg = BuildRawConfig();
   g_system.Init(raw_cfg);
   const SystemInputConfig cfg = g_system.GetConfig();

   g_logger.Init(_Symbol, cfg.magic_number, LOG_INFO, InpEnableFileLog);
   g_perf.Init(16, 250, 768);

   if(!g_identity.Init(_Symbol, cfg.magic_number, 60))
   {
      g_system.TriggerSafeMode(SAFE_MAGIC_CONFLICT, "Duplicate account+symbol+Magic instance");
      g_risk.SetMagicConflict(true);
      g_logger.Critical("CORE", "MAGIC_CONFLICT",
                        StringFormat("Duplicate instance on %s magic=%I64d", _Symbol, cfg.magic_number));
   }

   if(!g_spec.Refresh(true))
   {
      g_system.TriggerSafeMode(SAFE_MISSING_SPEC, "Failed to read MT5 SymbolSpec");
      g_logger.Error("CORE", "SPEC_FAIL", "SymbolSpec refresh failed");
   }
   g_profile.BuildProfile(g_spec, cfg.max_spread_points, InpTargetAsset, InpSpreadMode, (double)InpSlippagePoints);
   const AssetProfileConfig init_profile = g_profile.GetProfile();
   g_active_deviation_pts = ResolveEffectiveDeviationPoints(init_profile);

   g_state.Init(_Symbol, cfg.magic_number);
   g_risk.Init(cfg);
   g_exec.Init(cfg.magic_number, InpExecutionRetries, g_active_deviation_pts);

   ExitConfig exit_cfg;
   exit_cfg.Reset();
   g_exit.Configure(exit_cfg);

   g_recovery.Init(cfg, init_profile);

   if(!g_ai.Init(InpEntryTF, cfg.onnx_required))
   {
      g_logger.Warn("AI", "ONNX_UNAVAILABLE", g_ai.GetStatusInfo().last_error);
   }
   int train_m5_bars = 25920, train_h1_bars = 2160;
   ResolveTrainingBars(InpTrainPeriod, InpTrainCustomM5Bars, train_m5_bars, train_h1_bars);
   g_trainer.Configure(train_m5_bars, train_h1_bars, 6, 180, InpPythonPath, InpTrainScriptPath, InpEntryTF);

   if(!g_signal.Init(InpRegimeTF, InpEntryTF, 2))
   {
      g_logger.Error("STRATEGY", "INIT_FAIL", "SignalCoordinator indicator init failed");
   }
   else
   {
      const int total_handles = g_signal.GetHandleCount() + 10;
      for(int h = 0; h < total_handles; h++)
         g_perf.RegisterHandle();
   }

   SyncServerState();

   if(!(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)))
      ChartSetInteger(0, CHART_SHOW_GRID, false);

   if(InpShowDashboard)
      g_dashboard.Init(ChartID(), cfg.magic_number);

   if(!(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)))
      EventSetTimer(1);
   RunCycle(true);
   UpdateDashboard(true);

   g_logger.Info("SYSTEM", "INIT",
                 StringFormat("v%s Mode=%s Magic=%I64d ONNXReq=%s",
                              OB_MAAT_VERSION,
                              TradingModeToString(cfg.trading_mode),
                              cfg.magic_number,
                              cfg.onnx_required ? "true" : "false"));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert Deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   g_dashboard.Deinit();
   g_signal.Deinit();
   g_ai.Deinit();
   g_identity.Release();
   g_logger.Info("SYSTEM", "DEINIT", StringFormat("Reason=%d", reason));
   g_logger.Deinit();
}

//+------------------------------------------------------------------+
//| Expert Tick Handler                                              |
//+------------------------------------------------------------------+
void OnTick()
{
   RunCycle(false);
}

//+------------------------------------------------------------------+
//| Expert Timer Handler (1 Hz)                                      |
//+------------------------------------------------------------------+
void OnTimer()
{
   g_identity.Heartbeat();
   g_state.UpdateEquityAndRollover();
   const long magic = g_system.GetConfig().magic_number;
   if(g_state_dirty || g_pos_sum.total_count > 0 || g_pos.CountPendingOrders(magic) > 0)
      SyncServerState();

   bool train_done = false, train_fail = false;
   if(g_trainer.Poll(train_done, train_fail) && train_done)
   {
      g_ai.ReloadModels(g_trainer.GetDirSHA256(), g_trainer.GetRegSHA256());
      g_ai.Update(iTime(_Symbol, InpEntryTF, 0), g_pos_sum, g_basket_sum,
                  AccountInfoDouble(ACCOUNT_EQUITY), AccountInfoDouble(ACCOUNT_MARGIN_LEVEL), true);
      g_logger.Info("AI", "TRAIN_RELOAD", g_trainer.GetStatusText());
      UpdateDashboard(true);
   }
   else if(train_fail)
   {
      g_logger.Error("AI", "TRAIN_FAIL", g_trainer.GetLastError());
      UpdateDashboard(true);
   }
   else
   {
      UpdateDashboard(false);
   }
}

//+------------------------------------------------------------------+
//| Chart Event Handler (Interactive Dashboard Controls)             |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(!InpShowDashboard)
      return;

   const ENUM_UI_COMMAND cmd = g_dashboard.OnChartEvent(id, lparam, dparam, sparam);
   if(cmd == UI_CMD_NONE)
      return;

   switch(cmd)
   {
      case UI_CMD_TOGGLE_NEW_ENTRIES:
      {
         const bool next = !g_system.GetConfig().allow_new_entries;
         g_system.SetAllowNewEntries(next);
         g_logger.Info("UI", "TOGGLE_ENTRIES", next ? "ENABLED" : "DISABLED");
         break;
      }
      case UI_CMD_TOGGLE_SAFE_MODE:
      {
         const bool next = !g_risk.IsSafeMode();
         g_risk.SetManualSafeMode(next);
         if(next)
            g_system.TriggerSafeMode(SAFE_MANUAL, "UI Safe Mode toggle");
         else
            g_system.ClearSafeMode(false);
         g_logger.Info("UI", "TOGGLE_SAFE_MODE", next ? "ENGAGED" : "CLEARED");
         break;
      }
      case UI_CMD_EMERGENCY_STOP:
      {
         g_system.SetEmergencyStop(true);
         g_risk.SetManualSafeMode(true);
         g_logger.Critical("UI", "EMERGENCY_STOP", "Emergency Stop engaged via Dashboard");
         break;
      }
      case UI_CMD_TOGGLE_GRID:
      {
         const bool next = !g_recovery.IsGridEnabled();
         g_recovery.SetGridEnabled(next);
         g_system.SetUseGrid(next);
         g_logger.Info("UI", "TOGGLE_GRID", next ? "ON" : "OFF");
         break;
      }
      case UI_CMD_TOGGLE_HEDGE:
      {
         const bool next = !g_recovery.IsHedgeEnabled();
         g_recovery.SetHedgeEnabled(next);
         g_system.SetUseHedge(next);
         g_logger.Info("UI", "TOGGLE_HEDGE", next ? "ON" : "OFF");
         break;
      }
      case UI_CMD_RESET_DAILY_STATS:
      {
         g_state.ResetDailyStats();
         g_risk.ResetDailyStats();
         g_logger.Info("UI", "RESET_DAILY_STATS", "Daily stats reset confirmed");
         break;
      }
      case UI_CMD_TRAIN_MODEL:
      {
         if(g_trainer.StartTraining())
            g_logger.Info("AI", "TRAIN_START", "Exported M5/H1 bars for Python ONNX training");
         else
            g_logger.Warn("AI", "TRAIN_BLOCKED", g_trainer.GetLastError());
         break;
      }
      case UI_CMD_RELOAD_AI:
      {
         const bool ok = g_ai.ReloadModels();
         g_ai.Update(iTime(_Symbol, InpEntryTF, 0), g_pos_sum, g_basket_sum,
                     AccountInfoDouble(ACCOUNT_EQUITY), AccountInfoDouble(ACCOUNT_MARGIN_LEVEL), true);
         if(ok)
            g_logger.Info("AI", "RELOAD", "ONNX models reloaded: " + g_ai.GetStatusInfo().model_version);
         else
            g_logger.Warn("AI", "RELOAD_WARN", g_ai.GetStatusInfo().last_error);
         break;
      }
      case UI_CMD_TOGGLE_COLLAPSE:
      default:
         break;
   }

   UpdateDashboard(true);
}

//+------------------------------------------------------------------+
//| Trade Transaction Handler (Server-Truth Sync)                    |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.symbol != "" && trans.symbol != _Symbol)
      return;

   const long magic = g_system.GetConfig().magic_number;
   if(request.magic != 0 && (long)request.magic != magic)
      return;

   if(trans.type == TRADE_TRANSACTION_DEAL_ADD && trans.deal > 0 && HistoryDealSelect(trans.deal))
   {
      if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != magic)
         return;
   }

   if(trans.type == TRADE_TRANSACTION_DEAL_ADD ||
      trans.type == TRADE_TRANSACTION_POSITION ||
      trans.type == TRADE_TRANSACTION_ORDER_DELETE)
   {
      g_state_dirty = true;
      SyncServerState();
      UpdateDashboard(true);
   }
}
//+------------------------------------------------------------------+
