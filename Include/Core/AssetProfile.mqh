//+------------------------------------------------------------------+
//|                                                 AssetProfile.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Adaptive Asset Classification & Clamped Parameter Bounds    |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_ASSETPROFILE_MQH__
#define __OB_MAAT_ASSETPROFILE_MQH__

#include "Contracts.mqh"
#include "SymbolSpec.mqh"

class CAssetProfile
{
private:
   AssetProfileConfig m_profile;

   double ClampD(const double v, const double lo, const double hi) const
   {
      if(v < lo) return lo;
      if(v > hi) return hi;
      return v;
   }

   ENUM_ASSET_CLASS DetectAssetClass(const SymbolSpecInfo &spec) const
   {
      ENUM_SYMBOL_SECTOR sector = (ENUM_SYMBOL_SECTOR)SymbolInfoInteger(_Symbol, SYMBOL_SECTOR);
      string path_upper = SymbolInfoString(_Symbol, SYMBOL_PATH);
      StringToUpper(path_upper);
      string sym_upper = _Symbol;
      StringToUpper(sym_upper);

      if(sector == SECTOR_CURRENCY || spec.calc_mode == SYMBOL_CALC_MODE_FOREX || spec.calc_mode == SYMBOL_CALC_MODE_FOREX_NO_LEVERAGE)
      {
         if(StringFind(sym_upper, "XAU") >= 0 || StringFind(sym_upper, "XAG") >= 0 ||
            StringFind(sym_upper, "GOLD") >= 0 || StringFind(sym_upper, "SILVER") >= 0)
            return ASSET_METALS;
         return ASSET_FOREX;
      }

      if(sector == SECTOR_CURRENCY_CRYPTO ||
         StringFind(path_upper, "CRYPTO") >= 0 ||
         StringFind(sym_upper, "BTC") >= 0 || StringFind(sym_upper, "ETH") >= 0)
         return ASSET_CRYPTO_CFD;

      if(sector == SECTOR_COMMODITIES)
      {
         if(StringFind(sym_upper, "XAU") >= 0 || StringFind(sym_upper, "XAG") >= 0 ||
            StringFind(sym_upper, "GOLD") >= 0 || StringFind(sym_upper, "SILVER") >= 0)
            return ASSET_METALS;
         if(StringFind(sym_upper, "WTI") >= 0 || StringFind(sym_upper, "BRENT") >= 0 ||
            StringFind(sym_upper, "OIL") >= 0 || StringFind(sym_upper, "NGAS") >= 0)
            return ASSET_ENERGY;
         return ASSET_GENERIC_CFD;
      }

      if(sector == SECTOR_INDEXES || StringFind(path_upper, "IND") >= 0)
         return ASSET_INDEX_CFD;

      if(spec.calc_mode == SYMBOL_CALC_MODE_EXCH_STOCKS || StringFind(path_upper, "STOCK") >= 0 || StringFind(path_upper, "EQUIT") >= 0)
         return ASSET_STOCK_CFD;

      if(spec.calc_mode == SYMBOL_CALC_MODE_CFD || spec.calc_mode == SYMBOL_CALC_MODE_CFDINDEX ||
         spec.calc_mode == SYMBOL_CALC_MODE_CFDLEVERAGE)
         return ASSET_GENERIC_CFD;

      return ASSET_UNKNOWN;
   }

public:
   CAssetProfile()
   {
      m_profile.Reset();
   }

   bool BuildProfile(const CSymbolSpec &spec_mgr, const double user_max_spread_points = 0.0)
   {
      SymbolSpecInfo spec = spec_mgr.GetSpec();
      if(!spec.is_valid)
      {
         m_profile.Reset();
         return false;
      }

      m_profile.asset_class = DetectAssetClass(spec);

      // Adaptive defaults with strict clamped min/max per asset class
      switch(m_profile.asset_class)
      {
         case ASSET_FOREX:
            m_profile.max_spread_points     = 35.0;
            m_profile.max_spread_atr_ratio  = 0.22;
            m_profile.min_atr_points        = 15.0;
            m_profile.max_atr_points        = 2500.0;
            m_profile.default_sl_atr_mult   = 1.5;
            m_profile.default_tp_atr_mult   = 2.5;
            m_profile.grid_spacing_atr_mult = 1.2;
            m_profile.max_slippage_points   = 15.0;
            m_profile.allow_overnight       = true;
            break;

         case ASSET_METALS:
         {
            const double metal_scale = (spec.digits >= 3) ? 6.0 : 1.0;
            m_profile.max_spread_points     = 80.0 * metal_scale;
            m_profile.max_spread_atr_ratio  = 0.25;
            m_profile.min_atr_points        = 30.0 * metal_scale;
            m_profile.max_atr_points        = 8000.0 * metal_scale;
            m_profile.default_sl_atr_mult   = 1.6;
            m_profile.default_tp_atr_mult   = 2.6;
            m_profile.grid_spacing_atr_mult = 1.3;
            m_profile.max_slippage_points   = 30.0 * metal_scale;
            m_profile.allow_overnight       = true;
            break;
         }

         case ASSET_CRYPTO_CFD:
            m_profile.max_spread_points     = 500.0;
            m_profile.max_spread_atr_ratio  = 0.30;
            m_profile.min_atr_points        = 50.0;
            m_profile.max_atr_points        = 50000.0;
            m_profile.default_sl_atr_mult   = 2.0;
            m_profile.default_tp_atr_mult   = 3.0;
            m_profile.grid_spacing_atr_mult = 1.5;
            m_profile.max_slippage_points   = 100.0;
            m_profile.allow_overnight       = true;
            break;

         case ASSET_ENERGY:
         case ASSET_INDEX_CFD:
            m_profile.max_spread_points     = 150.0;
            m_profile.max_spread_atr_ratio  = 0.25;
            m_profile.min_atr_points        = 20.0;
            m_profile.max_atr_points        = 15000.0;
            m_profile.default_sl_atr_mult   = 1.6;
            m_profile.default_tp_atr_mult   = 2.5;
            m_profile.grid_spacing_atr_mult = 1.3;
            m_profile.max_slippage_points   = 40.0;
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
         m_profile.max_spread_points = ClampD(user_max_spread_points, 1.0, 10000.0);

      m_profile.default_sl_atr_mult   = ClampD(m_profile.default_sl_atr_mult, 0.8, 4.0);
      m_profile.default_tp_atr_mult   = ClampD(m_profile.default_tp_atr_mult, 1.0, 6.0);
      m_profile.grid_spacing_atr_mult = ClampD(m_profile.grid_spacing_atr_mult, 0.8, 3.0);
      m_profile.validated             = true;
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

   AssetProfileConfig GetProfile()    const { return m_profile; }
   ENUM_ASSET_CLASS   GetAssetClass() const { return m_profile.asset_class; }
};

#endif // __OB_MAAT_ASSETPROFILE_MQH__
