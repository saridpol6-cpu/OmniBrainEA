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
#ifndef __OB_MAAT_CONTRACTS_MQH__
#define __OB_MAAT_CONTRACTS_MQH__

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

#endif // __OB_MAAT_CONTRACTS_MQH__
