//+------------------------------------------------------------------+
//|                                                    Execution.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|    Deterministic Order Execution, Bounded Retries & Retcodes     |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_EXECUTION_MQH__
#define __OB_MAAT_EXECUTION_MQH__

#include "..\Core\Contracts.mqh"
#include "..\Risk\RiskManager.mqh"

//+------------------------------------------------------------------+
//| CExecutionEngine: Strict _Symbol + Magic Order Execution         |
//+------------------------------------------------------------------+
class CExecutionEngine
{
private:
   long m_magic;
   int  m_max_retries;
   int  m_deviation_points;
   int  m_retry_sleep_ms;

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
      const int vol_digits = (int)MathMax(0, MathCeil(-MathLog10(spec.volume_step) - 1e-9));
      return NormalizeDouble(vol, vol_digits);
   }

   static bool IsRetryableRetcode(const uint retcode)
   {
      switch(retcode)
      {
         case TRADE_RETCODE_REQUOTE:
         case TRADE_RETCODE_PRICE_CHANGED:
         case TRADE_RETCODE_PRICE_OFF:
         case TRADE_RETCODE_TOO_MANY_REQUESTS:
         case TRADE_RETCODE_TIMEOUT:
         case TRADE_RETCODE_CONNECTION:
            return true;
         default:
            return false;
      }
   }

   bool SendWithRetries(MqlTradeRequest &req,
                        const SymbolSpecInfo &spec,
                        const bool refresh_price_on_retry,
                        const bool is_buy_market_price,
                        const string action_label,
                        OrderResultInfo &out)
   {
      out.Reset();
      out.action_label     = action_label;
      out.requested_volume = req.volume;
      out.requested_price  = req.price;

      MqlTradeCheckResult check_res;
      MqlTradeResult      res;

      for(int attempt = 0; attempt <= m_max_retries; attempt++)
      {
         ZeroMemory(check_res);
         ZeroMemory(res);

         if(attempt > 0 && refresh_price_on_retry)
         {
            MqlTick tick;
            if(SymbolInfoTick(_Symbol, tick))
            {
               req.price = NormalizePrice(is_buy_market_price ? tick.ask : tick.bid, spec);
               out.requested_price = req.price;
            }
         }

         ResetLastError();
         if(!OrderCheck(req, check_res))
         {
            out.retcode      = check_res.retcode;
            out.retcode_desc = RetcodeToString(check_res.retcode);
            out.last_error   = GetLastError();
            out.retries_used = attempt;
            out.executed_at  = TimeTradeServer();
            return false;
         }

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
            out.success = true;
            return true;
         }

         if(!IsRetryableRetcode(res.retcode) || attempt >= m_max_retries)
            return false;

         Sleep(m_retry_sleep_ms);
      }

      return false;
   }

public:
   CExecutionEngine()
   {
      m_magic            = OB_DEFAULT_MAGIC_NUMBER;
      m_max_retries      = 3;
      m_deviation_points = 20;
      m_retry_sleep_ms   = 150;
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
      req.comment      = comment;

      const bool ok = SendWithRetries(req, spec, true, is_buy,
                                      is_buy ? "OPEN_BUY" : "OPEN_SELL", out);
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
      req.comment      = comment;

      const bool ok = SendWithRetries(req, spec, true, close_with_buy, "CLOSE_POS", out);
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
      req.comment      = comment;

      const bool ok = SendWithRetries(req, spec, true, close_with_buy, "PARTIAL_CLOSE", out);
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

      const bool ok = SendWithRetries(req, spec, false, false, "MODIFY_SLTP", out);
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
};

#endif // __OB_MAAT_EXECUTION_MQH__
