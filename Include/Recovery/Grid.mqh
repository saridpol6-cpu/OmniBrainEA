//+------------------------------------------------------------------+
//|                                                         Grid.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Optional Non-Martingale ATR Grid Recovery Module         |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_GRID_MQH__
#define __OB_MAAT_GRID_MQH__

#include "../Core/Contracts.mqh"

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

#endif // __OB_MAAT_GRID_MQH__
