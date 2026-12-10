//+------------------------------------------------------------------+
//|                                                    Validator.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Market, Spec, Quote Freshness & Order Parameter Validator   |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_VALIDATOR_MQH__
#define __OB_MAAT_VALIDATOR_MQH__

#include "Contracts.mqh"
#include "SymbolSpec.mqh"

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

#endif // __OB_MAAT_VALIDATOR_MQH__
