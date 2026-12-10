//+------------------------------------------------------------------+
//|                                                 AssetProfile.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Adaptive Asset Classification & Clamped Parameter Bounds    |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_ASSETPROFILE_MQH__
#define __OB_MAAT_ASSETPROFILE_MQH__

#include "Contracts.mqh"
#include "SymbolSpec.mqh"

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
      m_cached_digits          = -1;
      m_cached_calc_mode       = (ENUM_SYMBOL_CALC_MODE)-1;
      m_cached_symbol          = "";
   }

   static AdaptiveTrailingConfig ResolveTrailingConfig(const AssetProfileConfig &profile,
                                                       const SymbolSpecInfo &spec,
                                                       const string symbol = "")
   {
      AdaptiveTrailingConfig tr;
      tr.Reset();

      string sym_upper = (symbol != "") ? symbol : spec.symbol;
      if(sym_upper == "")
         sym_upper = _Symbol;
      StringToUpper(sym_upper);

      const double scale = ComputeAssetPointScale(profile.asset_class, spec, sym_upper);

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
            tr.trail_start_r         = 1.0;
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
            tr.min_trail_dist_points = (IsBTCSymbol(sym_upper) ? 250.0 : 150.0) * scale;
            tr.min_trail_step_points = (IsBTCSymbol(sym_upper) ? 40.0 : 25.0) * scale;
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

      tr.trail_start_r        = ClampD(tr.trail_start_r, 0.5, 3.0);
      tr.trail_start_atr_mult = ClampD(tr.trail_start_atr_mult, 0.8, 4.0);
      tr.trail_dist_atr_mult  = ClampD(tr.trail_dist_atr_mult, 0.5, 3.5);
      tr.trail_step_atr_mult  = ClampD(tr.trail_step_atr_mult, 0.05, 1.0);
      tr.be_trigger_r         = ClampD(tr.be_trigger_r, 0.4, 2.0);
      tr.be_offset_atr_mult   = ClampD(tr.be_offset_atr_mult, 0.0, 0.5);
      tr.validated            = true;
      return tr;
   }

   bool BuildProfile(const CSymbolSpec &spec_mgr, const double user_max_spread_points = 0.0)
   {
      SymbolSpecInfo spec = spec_mgr.GetSpec();
      if(!spec.is_valid)
      {
         m_profile.Reset();
         m_trailing.Reset();
         m_cached_user_max_spread = -1.0;
         return false;
      }

      if(m_profile.validated &&
         MathAbs(m_cached_user_max_spread - user_max_spread_points) < 1e-9 &&
         m_cached_digits == spec.digits &&
         m_cached_calc_mode == spec.calc_mode &&
         m_cached_symbol == spec.symbol)
      {
         return true;
      }

      string sym_upper = (spec.symbol != "") ? spec.symbol : _Symbol;
      StringToUpper(sym_upper);

      m_profile.asset_class = DetectAssetClass(spec);
      const double scale = ComputeAssetPointScale(m_profile.asset_class, spec, sym_upper);

      // Adaptive defaults with strict clamped min/max per asset class & symbol scale
      switch(m_profile.asset_class)
      {
         case ASSET_FOREX:
            m_profile.max_spread_points     = MathMax(5.0, 35.0 * scale);
            m_profile.max_spread_atr_ratio  = 0.22;
            m_profile.min_atr_points        = MathMax(2.0, 15.0 * scale);
            m_profile.max_atr_points        = MathMax(250.0, 2500.0 * scale);
            m_profile.default_sl_atr_mult   = 1.5;
            m_profile.default_tp_atr_mult   = 2.5;
            m_profile.grid_spacing_atr_mult = 1.2;
            m_profile.max_slippage_points   = MathMax(3.0, 15.0 * scale);
            m_profile.allow_overnight       = true;
            break;

         case ASSET_METALS:
         {
            const bool is_silver = (StringFind(sym_upper, "XAG") >= 0 || StringFind(sym_upper, "SILVER") >= 0);
            m_profile.max_spread_points     = (is_silver ? 60.0 : 80.0) * scale;
            m_profile.max_spread_atr_ratio  = 0.25;
            m_profile.min_atr_points        = 30.0 * scale;
            m_profile.max_atr_points        = 8000.0 * scale;
            m_profile.default_sl_atr_mult   = 1.6;
            m_profile.default_tp_atr_mult   = 2.8;
            m_profile.grid_spacing_atr_mult = 1.35;
            m_profile.max_slippage_points   = 30.0 * scale;
            m_profile.allow_overnight       = true;
            break;
         }

         case ASSET_CRYPTO_CFD:
            m_profile.max_spread_points     = (IsBTCSymbol(sym_upper) ? 500.0 : 350.0) * scale;
            m_profile.max_spread_atr_ratio  = 0.30;
            m_profile.min_atr_points        = 40.0 * scale;
            m_profile.max_atr_points        = 50000.0 * scale;
            m_profile.default_sl_atr_mult   = 2.0;
            m_profile.default_tp_atr_mult   = 3.2;
            m_profile.grid_spacing_atr_mult = 1.6;
            m_profile.max_slippage_points   = (IsBTCSymbol(sym_upper) ? 80.0 : 50.0) * scale;
            m_profile.allow_overnight       = true;
            break;

         case ASSET_ENERGY:
         case ASSET_INDEX_CFD:
            m_profile.max_spread_points     = 120.0 * scale;
            m_profile.max_spread_atr_ratio  = 0.25;
            m_profile.min_atr_points        = 25.0 * scale;
            m_profile.max_atr_points        = 15000.0 * scale;
            m_profile.default_sl_atr_mult   = 1.6;
            m_profile.default_tp_atr_mult   = 2.6;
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
            m_profile.default_tp_atr_mult   = 2.5;
            m_profile.grid_spacing_atr_mult = 1.2;
            m_profile.max_slippage_points   = 25.0;
            m_profile.allow_overnight       = true;
            break;
      }

      if(user_max_spread_points > 0.0)
         m_profile.max_spread_points = ClampD(user_max_spread_points, 1.0, 100000.0);

      m_profile.default_sl_atr_mult   = ClampD(m_profile.default_sl_atr_mult, 0.8, 4.0);
      m_profile.default_tp_atr_mult   = ClampD(m_profile.default_tp_atr_mult, 1.0, 6.0);
      m_profile.grid_spacing_atr_mult = ClampD(m_profile.grid_spacing_atr_mult, 0.8, 3.0);
      m_profile.validated             = true;

      m_trailing = ResolveTrailingConfig(m_profile, spec, sym_upper);

      m_cached_user_max_spread        = user_max_spread_points;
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

#endif // __OB_MAAT_ASSETPROFILE_MQH__
