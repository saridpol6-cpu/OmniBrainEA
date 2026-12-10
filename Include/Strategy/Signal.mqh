//+------------------------------------------------------------------+
//|                                                       Signal.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|         Signal Coordinator (Regime + MTF + Strategies + AI)      |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_STRATEGY_SIGNAL_MQH__
#define __OB_MAAT_STRATEGY_SIGNAL_MQH__

#include "Trend.mqh"
#include "MeanReversion.mqh"
#include "Breakout.mqh"
#include "Structure.mqh"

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

#endif // __OB_MAAT_STRATEGY_SIGNAL_MQH__
