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

#endif // __OB_MAAT_ASSETPROFILE_MQH__
