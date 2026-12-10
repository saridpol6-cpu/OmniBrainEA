//+------------------------------------------------------------------+
//|                                                       Margin.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Pre-Order Margin Check & Post-Fill Margin Verification    |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_MARGIN_MQH__
#define __OB_MAAT_MARGIN_MQH__

#include "..\Core\Contracts.mqh"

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

#endif // __OB_MAAT_MARGIN_MQH__
