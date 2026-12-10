//+------------------------------------------------------------------+
//|                                                        Hedge.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Optional Cost-Aware Exposure-Reducing Hedge Recovery        |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_HEDGE_MQH__
#define __OB_MAAT_HEDGE_MQH__

#include "../Core/Contracts.mqh"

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

#endif // __OB_MAAT_HEDGE_MQH__
