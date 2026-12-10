//+------------------------------------------------------------------+
//|                                                    Dashboard.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|        Institutional Dark Quant Terminal UI (Chart Objects)      |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_DASHBOARD_MQH__
#define __OB_MAAT_DASHBOARD_MQH__

#include "../Core/Contracts.mqh"

//+------------------------------------------------------------------+
//| Institutional Dark Quant Color Palette                           |
//+------------------------------------------------------------------+
#define OB_CLR_BG           C'13,17,23'     // #0D1117
#define OB_CLR_PANEL        C'22,27,34'     // #161B22
#define OB_CLR_SECONDARY    C'33,40,51'     // #212833
#define OB_CLR_BORDER       C'48,56,68'     // #303844
#define OB_CLR_TEXT         C'230,237,243'  // #E6EDF3
#define OB_CLR_TEXT_SEC     C'139,152,167'  // #8B98A7
#define OB_CLR_BUY          C'34,197,94'    // #22C55E
#define OB_CLR_SELL         C'239,68,68'    // #EF4444
#define OB_CLR_WARNING      C'245,158,11'   // #F59E0B
#define OB_CLR_INFO         C'56,189,248'   // #38BDF8
#define OB_CLR_NEUTRAL      C'161,161,170'  // #A1A1AA

#define OB_FONT_UI          "Segoe UI"
#define OB_FONT_MONO        "Consolas"

#define OB_UI_WIDTH         460
#define OB_UI_PAD           10
#define OB_UI_RESET_CONFIRM_MS 5000

#define OB_SEC_MARKET       0
#define OB_SEC_AI           1
#define OB_SEC_SIGNAL       2
#define OB_SEC_POSITION     3
#define OB_SEC_RECOVERY     4
#define OB_SEC_RISK         5
#define OB_SEC_CONTROLS     6
#define OB_SEC_COUNT        7

//+------------------------------------------------------------------+
//| CDashboard: Bounded, 1-Hz Throttled Chart Object Terminal UI     |
//+------------------------------------------------------------------+
class CDashboard
{
private:
   long              m_chart_id;
   long              m_magic;
   string            m_prefix;
   int               m_x;
   int               m_y;
   bool              m_initialized;
   bool              m_collapsed;
   bool              m_headless_skip;
   ulong             m_last_update_ms;
   bool              m_reset_confirm_pending;
   ulong             m_reset_confirm_ts_ms;

   // Tracked body object names for fast collapse/expand visibility toggle
   string            m_body_objects[];
   int               m_body_count;
   bool              m_sec_collapsed[OB_SEC_COUNT];
   string            m_btn_sec[OB_SEC_COUNT];

   // Cached button names
   string            m_btn_collapse;
   string            m_btn_entries;
   string            m_btn_safe;
   string            m_btn_estop;
   string            m_btn_grid;
   string            m_btn_hedge;
   string            m_btn_reset;
   string            m_btn_train;
   string            m_btn_reload;

   //--- Internal helper: full object name
   string            ObjName(const string suffix) const
   {
      return m_prefix + suffix;
   }

   //--- Register object in body list for collapse/expand
   void              RegisterBodyObject(const string name)
   {
      int idx = m_body_count;
      if(ArrayResize(m_body_objects, idx + 1) > idx)
      {
         m_body_objects[idx] = name;
         m_body_count++;
      }
   }

   //--- Create or update rectangle panel
   bool              CreateRect(const string suffix,
                                const int x, const int y,
                                const int w, const int h,
                                const color bg, const color border,
                                const bool is_body = true)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) < 0)
      {
         if(!ObjectCreate(m_chart_id, name, OBJ_RECTANGLE_LABEL, 0, 0, 0))
            return false;
      }
      ObjectSetInteger(m_chart_id, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XSIZE, w);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YSIZE, h);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BORDER_COLOR, border);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BACK, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTED, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(m_chart_id, name, OBJPROP_ZORDER, 0);

      if(is_body)
         RegisterBodyObject(name);
      return true;
   }

   //--- Create or update text label
   bool              CreateLabel(const string suffix,
                                 const int x, const int y,
                                 const string text,
                                 const color clr,
                                 const int font_size = 8,
                                 const string font = OB_FONT_UI,
                                 const bool is_body = true)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) < 0)
      {
         if(!ObjectCreate(m_chart_id, name, OBJ_LABEL, 0, 0, 0))
            return false;
      }
      ObjectSetInteger(m_chart_id, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
      ObjectSetString(m_chart_id, name, OBJPROP_TEXT, text);
      ObjectSetInteger(m_chart_id, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(m_chart_id, name, OBJPROP_FONTSIZE, font_size);
      ObjectSetString(m_chart_id, name, OBJPROP_FONT, font);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BACK, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTED, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(m_chart_id, name, OBJPROP_ZORDER, 2);

      if(is_body)
         RegisterBodyObject(name);
      return true;
   }

   //--- Create or update interactive button
   bool              CreateButton(const string suffix,
                                  const int x, const int y,
                                  const int w, const int h,
                                  const string text,
                                  const color fg, const color bg, const color border,
                                  const int font_size = 8,
                                  const bool is_body = true)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) < 0)
      {
         if(!ObjectCreate(m_chart_id, name, OBJ_BUTTON, 0, 0, 0))
            return false;
      }
      ObjectSetInteger(m_chart_id, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(m_chart_id, name, OBJPROP_XSIZE, w);
      ObjectSetInteger(m_chart_id, name, OBJPROP_YSIZE, h);
      ObjectSetString(m_chart_id, name, OBJPROP_TEXT, text);
      ObjectSetInteger(m_chart_id, name, OBJPROP_COLOR, fg);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BORDER_COLOR, border);
      ObjectSetInteger(m_chart_id, name, OBJPROP_FONTSIZE, font_size);
      ObjectSetString(m_chart_id, name, OBJPROP_FONT, OB_FONT_UI);
      ObjectSetInteger(m_chart_id, name, OBJPROP_STATE, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_BACK, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_SELECTED, false);
      ObjectSetInteger(m_chart_id, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(m_chart_id, name, OBJPROP_ZORDER, 3);

      if(is_body)
         RegisterBodyObject(name);
      return true;
   }

   //--- Fast label setter
   void              SetText(const string suffix, const string text, const color clr)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) >= 0)
      {
         ObjectSetString(m_chart_id, name, OBJPROP_TEXT, text);
         ObjectSetInteger(m_chart_id, name, OBJPROP_COLOR, clr);
      }
   }

   //--- Fast button setter
   void              SetButtonStyle(const string full_name, const string text,
                                    const color fg, const color bg, const color border)
   {
      if(ObjectFind(m_chart_id, full_name) >= 0)
      {
         ObjectSetString(m_chart_id, full_name, OBJPROP_TEXT, text);
         ObjectSetInteger(m_chart_id, full_name, OBJPROP_COLOR, fg);
         ObjectSetInteger(m_chart_id, full_name, OBJPROP_BGCOLOR, bg);
         ObjectSetInteger(m_chart_id, full_name, OBJPROP_BORDER_COLOR, border);
      }
   }

   //--- Move object Y and set visibility
   void              SetObjYAndVisible(const string suffix, const int y, const bool visible)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) >= 0)
      {
         ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
         ObjectSetInteger(m_chart_id, name, OBJPROP_TIMEFRAMES, visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
      }
   }

   //--- Move rectangle Y/height and set visibility
   void              SetRectYAndVisible(const string suffix, const int y, const int h, const bool visible)
   {
      string name = ObjName(suffix);
      if(ObjectFind(m_chart_id, name) >= 0)
      {
         ObjectSetInteger(m_chart_id, name, OBJPROP_YDISTANCE, y);
         ObjectSetInteger(m_chart_id, name, OBJPROP_YSIZE, h);
         ObjectSetInteger(m_chart_id, name, OBJPROP_TIMEFRAMES, visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
      }
   }

   //--- Reflow all body sections dynamically based on individual collapse state
   void              ReflowLayout()
   {
      int body_y = m_y + 66;
      int cur_y  = body_y;

      // 2. Status strip (always visible when body is expanded)
      SetRectYAndVisible("SEC2_BG", cur_y + 2, 38, true);
      SetObjYAndVisible("S2_ENTRIES", cur_y + 6,  true);
      SetObjYAndVisible("S2_MARKET",  cur_y + 6,  true);
      SetObjYAndVisible("S2_AI",      cur_y + 6,  true);
      SetObjYAndVisible("S2_GATE",    cur_y + 6,  true);
      SetObjYAndVisible("S2_EXEC",    cur_y + 22, true);
      cur_y += 38 + 4;

      // 3. MARKET
      bool c3 = m_sec_collapsed[OB_SEC_MARKET];
      int  h3 = c3 ? 22 : 66;
      SetRectYAndVisible("SEC3_BG", cur_y, h3, true);
      SetObjYAndVisible("S3_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC3", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_MARKET]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_MARKET], OBJPROP_TEXT, c3 ? "[+]" : "[-]");
      SetObjYAndVisible("S3_L1", cur_y + 20, !c3);
      SetObjYAndVisible("S3_L2", cur_y + 34, !c3);
      SetObjYAndVisible("S3_L3", cur_y + 48, !c3);
      cur_y += h3 + 4;

      // 4. AI / ONNX
      bool c4 = m_sec_collapsed[OB_SEC_AI];
      int  h4 = c4 ? 22 : 80;
      SetRectYAndVisible("SEC4_BG", cur_y, h4, true);
      SetObjYAndVisible("S4_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC4", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_AI]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_AI], OBJPROP_TEXT, c4 ? "[+]" : "[-]");
      SetObjYAndVisible("S4_L1", cur_y + 20, !c4);
      SetObjYAndVisible("S4_L2", cur_y + 34, !c4);
      SetObjYAndVisible("S4_L3", cur_y + 48, !c4);
      SetObjYAndVisible("S4_L4", cur_y + 62, !c4);
      cur_y += h4 + 4;

      // 5. SIGNAL
      bool c5 = m_sec_collapsed[OB_SEC_SIGNAL];
      int  h5 = c5 ? 22 : 66;
      SetRectYAndVisible("SEC5_BG", cur_y, h5, true);
      SetObjYAndVisible("S5_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC5", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_SIGNAL]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_SIGNAL], OBJPROP_TEXT, c5 ? "[+]" : "[-]");
      SetObjYAndVisible("S5_L1", cur_y + 20, !c5);
      SetObjYAndVisible("S5_L2", cur_y + 34, !c5);
      SetObjYAndVisible("S5_L3", cur_y + 48, !c5);
      cur_y += h5 + 4;

      // 6. POSITION / BASKET
      bool c6 = m_sec_collapsed[OB_SEC_POSITION];
      int  h6 = c6 ? 22 : 54;
      SetRectYAndVisible("SEC6_BG", cur_y, h6, true);
      SetObjYAndVisible("S6_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC6", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_POSITION]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_POSITION], OBJPROP_TEXT, c6 ? "[+]" : "[-]");
      SetObjYAndVisible("S6_L1", cur_y + 20, !c6);
      SetObjYAndVisible("S6_L2", cur_y + 34, !c6);
      cur_y += h6 + 4;

      // 7. RECOVERY
      bool c7 = m_sec_collapsed[OB_SEC_RECOVERY];
      int  h7 = c7 ? 22 : 54;
      SetRectYAndVisible("SEC7_BG", cur_y, h7, true);
      SetObjYAndVisible("S7_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC7", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_RECOVERY]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_RECOVERY], OBJPROP_TEXT, c7 ? "[+]" : "[-]");
      SetObjYAndVisible("S7_L1", cur_y + 20, !c7);
      SetObjYAndVisible("S7_L2", cur_y + 34, !c7);
      cur_y += h7 + 4;

      // 8. RISK & DRAWDOWN GATE
      bool c8 = m_sec_collapsed[OB_SEC_RISK];
      int  h8 = c8 ? 22 : 70;
      SetRectYAndVisible("SEC8_BG", cur_y, h8, true);
      SetObjYAndVisible("S8_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC8", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_RISK]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_RISK], OBJPROP_TEXT, c8 ? "[+]" : "[-]");
      SetObjYAndVisible("S8_L1", cur_y + 20, !c8);
      SetObjYAndVisible("S8_L2", cur_y + 34, !c8);
      SetObjYAndVisible("S8_L3", cur_y + 50, !c8);
      cur_y += h8 + 4;

      // 9. CONTROLS & FOOTER
      bool c9 = m_sec_collapsed[OB_SEC_CONTROLS];
      int  h9 = c9 ? 22 : 172;
      SetRectYAndVisible("SEC9_BG", cur_y, h9, true);
      SetObjYAndVisible("S9_HDR",   cur_y + 4, true);
      SetObjYAndVisible("BTN_SEC9", cur_y + 2, true);
      if(ObjectFind(m_chart_id, m_btn_sec[OB_SEC_CONTROLS]) >= 0)
         ObjectSetString(m_chart_id, m_btn_sec[OB_SEC_CONTROLS], OBJPROP_TEXT, c9 ? "[+]" : "[-]");
      SetObjYAndVisible("BTN_ENTRIES", cur_y + 22, !c9);
      SetObjYAndVisible("BTN_SAFE",    cur_y + 22, !c9);
      SetObjYAndVisible("BTN_ESTOP",   cur_y + 22, !c9);
      SetObjYAndVisible("BTN_GRID",    cur_y + 48, !c9);
      SetObjYAndVisible("BTN_HEDGE",   cur_y + 48, !c9);
      SetObjYAndVisible("BTN_RESET",   cur_y + 48, !c9);
      SetObjYAndVisible("BTN_TRAIN",   cur_y + 74, !c9);
      SetObjYAndVisible("BTN_RELOAD",  cur_y + 74, !c9);
      SetObjYAndVisible("S9_TRN",      cur_y + 102, !c9);
      SetObjYAndVisible("S9_ORD",      cur_y + 118, !c9);
      SetObjYAndVisible("S9_ERR",      cur_y + 134, !c9);
      SetObjYAndVisible("S9_INV",      cur_y + 150, !c9);
      cur_y += h9 + 4;

      SetRectYAndVisible("BG_BODY", body_y, cur_y - body_y, true);
   }

   //--- Apply collapse/expand visibility to all body objects
   void              ApplyVisibility()
   {
      if(m_collapsed)
      {
         for(int i = 0; i < m_body_count; i++)
         {
            if(ObjectFind(m_chart_id, m_body_objects[i]) >= 0)
               ObjectSetInteger(m_chart_id, m_body_objects[i], OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS);
         }
         if(ObjectFind(m_chart_id, m_btn_collapse) >= 0)
            ObjectSetString(m_chart_id, m_btn_collapse, OBJPROP_TEXT, "[+]");
         return;
      }

      if(ObjectFind(m_chart_id, m_btn_collapse) >= 0)
         ObjectSetString(m_chart_id, m_btn_collapse, OBJPROP_TEXT, "[-]");
      ReflowLayout();
   }

   //--- Color helpers
   color             StatusColor(const ENUM_SYSTEM_STATUS st) const
   {
      switch(st)
      {
         case STATUS_ACTIVE:        return OB_CLR_BUY;
         case STATUS_INACTIVE:      return OB_CLR_NEUTRAL;
         case STATUS_BLOCKED:       return OB_CLR_WARNING;
         case STATUS_ERROR:         return OB_CLR_SELL;
         case STATUS_NOT_AVAILABLE: return OB_CLR_SELL;
         case STATUS_NOT_VALIDATED: return OB_CLR_WARNING;
         default:                   return OB_CLR_SELL;
      }
   }

   color             RegimeColor(const ENUM_REGIME_TYPE r) const
   {
      switch(r)
      {
         case REGIME_BULL_TREND:      return OB_CLR_BUY;
         case REGIME_BEAR_TREND:      return OB_CLR_SELL;
         case REGIME_SIDEWAY:         return OB_CLR_INFO;
         case REGIME_HIGH_VOLATILITY: return OB_CLR_WARNING;
         case REGIME_ABNORMAL:        return OB_CLR_SELL;
         default:                     return OB_CLR_NEUTRAL;
      }
   }

   color             DirectionColor(const ENUM_SIGNAL_DIRECTION d) const
   {
      switch(d)
      {
         case DIR_BUY:  return OB_CLR_BUY;
         case DIR_SELL: return OB_CLR_SELL;
         default:       return OB_CLR_NEUTRAL;
      }
   }

   color             DDBandColor(const ENUM_DD_BAND b) const
   {
      switch(b)
      {
         case DD_NORMAL:    return OB_CLR_BUY;
         case DD_DEFENSE:   return OB_CLR_WARNING;
         case DD_CRITICAL:  return OB_CLR_SELL;
         case DD_EMERGENCY: return OB_CLR_SELL;
         default:           return OB_CLR_NEUTRAL;
      }
   }

   string            AIRecoveryToString(const ENUM_AI_RECOVERY_ACTION act) const
   {
      switch(act)
      {
         case AI_REC_HOLD:   return "HOLD";
         case AI_REC_REDUCE: return "REDUCE";
         case AI_REC_GRID:   return "GRID";
         case AI_REC_HEDGE:  return "HEDGE";
         case AI_REC_EXIT:   return "EXIT";
         default:            return "HOLD";
      }
   }

   string            Truncate(const string s, const int max_len) const
   {
      if(StringLen(s) <= max_len)
         return s;
      if(max_len <= 3)
         return StringSubstr(s, 0, max_len);
      return StringSubstr(s, 0, max_len - 3) + "...";
   }

   string            FormatUptime(const long sec) const
   {
      if(sec <= 0)
         return "00:00:00";
      long h = sec / 3600;
      long m = (sec % 3600) / 60;
      long s = sec % 60;
      return StringFormat("%02d:%02d:%02d", (int)h, (int)m, (int)s);
   }

public:
                     CDashboard()
   {
      m_chart_id              = 0;
      m_magic                 = OB_DEFAULT_MAGIC_NUMBER;
      m_prefix                = "";
      m_x                     = 12;
      m_y                     = 20;
      m_initialized           = false;
      m_collapsed             = false;
      m_headless_skip         = false;
      m_last_update_ms        = 0;
      m_reset_confirm_pending = false;
      m_reset_confirm_ts_ms   = 0;
      m_body_count            = 0;
      for(int i = 0; i < OB_SEC_COUNT; i++)
      {
         m_sec_collapsed[i] = false;
         m_btn_sec[i]       = "";
      }
   }

                    ~CDashboard()
   {
      Deinit();
   }

   bool              IsCollapsed() const { return m_collapsed; }

   void              SetCollapsed(const bool collapsed)
   {
      m_collapsed = collapsed;
      if(m_initialized && !m_headless_skip)
      {
         ApplyVisibility();
         ChartRedraw(m_chart_id);
      }
   }

   //--- Initialize bounded chart objects
   bool              Init(const long chart_id, const long magic_number,
                          const int x = 12, const int y = 20)
   {
      m_chart_id              = chart_id;
      m_magic                 = magic_number;
      m_x                     = x;
      m_y                     = y;
      m_prefix                = "OBMAAT_" + IntegerToString(magic_number) + "_";
      m_last_update_ms        = 0;
      m_reset_confirm_pending = false;
      m_reset_confirm_ts_ms   = 0;
      m_body_count            = 0;
      ArrayResize(m_body_objects, 0);
      for(int i = 0; i < OB_SEC_COUNT; i++)
         m_sec_collapsed[i] = false;

      // Skip UI rendering in non-visual Strategy Tester to preserve speed
      m_headless_skip = (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE));
      if(m_headless_skip)
      {
         m_initialized = true;
         return true;
      }

      // Remove any stale objects with our prefix before creating
      ObjectsDeleteAll(m_chart_id, m_prefix);

      int w      = OB_UI_WIDTH;
      int lx     = m_x + OB_UI_PAD;
      int cur_y  = m_y;

      // 1. HEADER (always visible, even when collapsed)
      int h1 = 64;
      CreateRect("BG_HDR", m_x, cur_y, w, h1, OB_CLR_BG, OB_CLR_BORDER, false);
      CreateLabel("HDR_TITLE", lx, cur_y + 6, OB_ASSET_EA_NAME, OB_CLR_INFO, 9, OB_FONT_UI, false);
      m_btn_collapse = ObjName("BTN_COLLAPSE");
      CreateButton("BTN_COLLAPSE", m_x + w - 34, cur_y + 6, 26, 18, "[-]",
                   OB_CLR_TEXT, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, false);
      CreateLabel("HDR_META", lx, cur_y + 24,
                  "v" + OB_MAAT_VERSION + " | " + _Symbol + " | D1/H4/H1/M15/M5 | Magic: " + IntegerToString(m_magic),
                  OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, false);
      CreateLabel("HDR_STATE", lx, cur_y + 42,
                  "SINGLE SYMBOL INSTANCE | STATE: INIT | MODE: SCAN_ONLY",
                  OB_CLR_WARNING, 8, OB_FONT_UI, false);
      cur_y += h1 + 2;

      // Outer body backdrop (sections 2..9)
      int body_y = cur_y;
      CreateRect("BG_BODY", m_x, body_y, w, 620, OB_CLR_BG, OB_CLR_BORDER, true);

      // 2. STATUS STRIP
      int h2 = 38;
      CreateRect("SEC2_BG", m_x + 4, cur_y + 2, w - 8, h2, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S2_ENTRIES", lx, cur_y + 6,  "ENTRIES: PAUSED", OB_CLR_NEUTRAL, 8, OB_FONT_UI, true);
      CreateLabel("S2_MARKET",  lx + 115, cur_y + 6,  "MKT: INIT",  OB_CLR_WARNING, 8, OB_FONT_UI, true);
      CreateLabel("S2_AI",      lx + 215, cur_y + 6,  "AI: N/A",    OB_CLR_SELL,    8, OB_FONT_UI, true);
      CreateLabel("S2_GATE",    lx + 315, cur_y + 6,  "GATE: INIT", OB_CLR_WARNING, 8, OB_FONT_UI, true);
      CreateLabel("S2_EXEC",    lx,       cur_y + 22, "EXEC: INACTIVE | SAFE MODE: OFF", OB_CLR_TEXT_SEC, 8, OB_FONT_UI, true);
      cur_y += h2 + 4;

      // 3. MARKET
      int h3 = 66;
      CreateRect("SEC3_BG", m_x + 4, cur_y, w - 8, h3, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S3_HDR",  lx, cur_y + 4,  "MARKET", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_MARKET] = ObjName("BTN_SEC3");
      CreateButton("BTN_SEC3", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S3_L1",   lx, cur_y + 20, "Class: UNKNOWN | Bid: 0.00000 | Ask: 0.00000", OB_CLR_TEXT, 8, OB_FONT_MONO, true);
      CreateLabel("S3_L2",   lx, cur_y + 34, "Spread: 0.0 pts | ATR: 0.0 pts | Age: 0s", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S3_L3",   lx, cur_y + 48, "Regime: UNKNOWN | MTF: NEUTRAL", OB_CLR_NEUTRAL, 8, OB_FONT_UI, true);
      cur_y += h3 + 4;

      // 4. AI (ONNX)
      int h4 = 80;
      CreateRect("SEC4_BG", m_x + 4, cur_y, w - 8, h4, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S4_HDR",  lx, cur_y + 4,  "AI / ONNX (ADVISORY ONLY)", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_AI] = ObjName("BTN_SEC4");
      CreateButton("BTN_SEC4", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S4_L1",   lx, cur_y + 20, "Status: NOT AVAILABLE | Model: N/A", OB_CLR_SELL, 8, OB_FONT_UI, true);
      CreateLabel("S4_L2",   lx, cur_y + 34, "Dir: HOLD | B: --  S: --  H: -- | 0.0 ms", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S4_L3",   lx, cur_y + 48, "AI Regime: UNKNOWN | Rec: HOLD", OB_CLR_TEXT_SEC, 8, OB_FONT_UI, true);
      CreateLabel("S4_L4",   lx, cur_y + 62, "Edge: 0.0% (AMBIGUOUS) | Calib T: 1.00", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      cur_y += h4 + 4;

      // 5. SIGNAL
      int h5 = 66;
      CreateRect("SEC5_BG", m_x + 4, cur_y, w - 8, h5, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S5_HDR",  lx, cur_y + 4,  "SIGNAL", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_SIGNAL] = ObjName("BTN_SEC5");
      CreateButton("BTN_SEC5", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S5_L1",   lx, cur_y + 20, "HOLD | NONE | Conf: 0.0% (HOLD)", OB_CLR_NEUTRAL, 8, OB_FONT_UI, true);
      CreateLabel("S5_L2",   lx, cur_y + 34, "Entry: 0.00000 | SL: 0.00000 | TP: 0.00000 | R: 0.00", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S5_L3",   lx, cur_y + 48, "Rationale: --", OB_CLR_TEXT_SEC, 8, OB_FONT_UI, true);
      cur_y += h5 + 4;

      // 6. POSITION / BASKET (strictly _Symbol + Magic)
      int h6 = 54;
      CreateRect("SEC6_BG", m_x + 4, cur_y, w - 8, h6, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S6_HDR",  lx, cur_y + 4,  "POSITION / BASKET (_Symbol + Magic)", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_POSITION] = ObjName("BTN_SEC6");
      CreateButton("BTN_SEC6", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S6_L1",   lx, cur_y + 20, "Open: 0 (B:0 S:0) | NetVol: 0.00 (B:0.00 S:0.00)", OB_CLR_TEXT, 8, OB_FONT_MONO, true);
      CreateLabel("S6_L2",   lx, cur_y + 34, "Float PnL: 0.00 | Risk: 0.00 | BE: 0.00000", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      cur_y += h6 + 4;

      // 7. RECOVERY (Grid / Hedge OFF default)
      int h7 = 54;
      CreateRect("SEC7_BG", m_x + 4, cur_y, w - 8, h7, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S7_HDR",  lx, cur_y + 4,  "RECOVERY (OPTIONAL - NO MARTINGALE)", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_RECOVERY] = ObjName("BTN_SEC7");
      CreateButton("BTN_SEC7", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S7_L1",   lx, cur_y + 20, "GRID: OFF (INACTIVE) | Levels: 0/0 | Mult: 1.0x", OB_CLR_NEUTRAL, 8, OB_FONT_MONO, true);
      CreateLabel("S7_L2",   lx, cur_y + 34, "HEDGE: OFF (INACTIVE) | Vol: 0.00 (0.0%)", OB_CLR_NEUTRAL, 8, OB_FONT_MONO, true);
      cur_y += h7 + 4;

      // 8. RISK
      int h8 = 70;
      CreateRect("SEC8_BG", m_x + 4, cur_y, w - 8, h8, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S8_HDR",  lx, cur_y + 4,  "RISK & DRAWDOWN GATE", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_RISK] = ObjName("BTN_SEC8");
      CreateButton("BTN_SEC8", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);
      CreateLabel("S8_L1",   lx, cur_y + 20, "Bal: 0.00 | Eq: 0.00 | FreeM: 0.00 | ML: 0.0%", OB_CLR_TEXT, 8, OB_FONT_MONO, true);
      CreateLabel("S8_L2",   lx, cur_y + 34, "DD Day: 0.00% | Tot: 0.00% | Bsk: 0.00% | Tier: NORMAL", OB_CLR_BUY, 8, OB_FONT_MONO, true);
      CreateLabel("S8_L3",   lx, cur_y + 50, "RISK GATE: NOT VALIDATED", OB_CLR_WARNING, 8, OB_FONT_UI, true);
      cur_y += h8 + 4;

      // 9. CONTROLS & FOOTER
      int h9 = 172;
      CreateRect("SEC9_BG", m_x + 4, cur_y, w - 8, h9, OB_CLR_PANEL, OB_CLR_BORDER, true);
      CreateLabel("S9_HDR",  lx, cur_y + 4,  "CONTROLS", OB_CLR_INFO, 8, OB_FONT_UI, true);
      m_btn_sec[OB_SEC_CONTROLS] = ObjName("BTN_SEC9");
      CreateButton("BTN_SEC9", m_x + w - 34, cur_y + 2, 24, 16, "[-]", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 7, true);

      int bw = 140;
      int bh = 22;
      int bx1 = lx;
      int bx2 = lx + bw + 6;
      int bx3 = lx + (bw + 6) * 2;
      int by1 = cur_y + 22;
      int by2 = cur_y + 48;
      int by3 = cur_y + 74;

      m_btn_entries = ObjName("BTN_ENTRIES");
      m_btn_safe    = ObjName("BTN_SAFE");
      m_btn_estop   = ObjName("BTN_ESTOP");
      m_btn_grid    = ObjName("BTN_GRID");
      m_btn_hedge   = ObjName("BTN_HEDGE");
      m_btn_reset   = ObjName("BTN_RESET");
      m_btn_train   = ObjName("BTN_TRAIN");
      m_btn_reload  = ObjName("BTN_RELOAD");

      CreateButton("BTN_ENTRIES", bx1, by1, bw, bh, "ENTRIES: OFF", OB_CLR_NEUTRAL, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);
      CreateButton("BTN_SAFE",    bx2, by1, bw, bh, "SAFE MODE: OFF", OB_CLR_TEXT, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);
      CreateButton("BTN_ESTOP",   bx3, by1, bw, bh, "EMERGENCY STOP", OB_CLR_SELL, OB_CLR_SECONDARY, OB_CLR_SELL, 8, true);

      CreateButton("BTN_GRID",    bx1, by2, bw, bh, "GRID: OFF", OB_CLR_NEUTRAL, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);
      CreateButton("BTN_HEDGE",   bx2, by2, bw, bh, "HEDGE: OFF", OB_CLR_NEUTRAL, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);
      CreateButton("BTN_RESET",   bx3, by2, bw, bh, "RESET DAILY", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);

      CreateButton("BTN_TRAIN",   bx1, by3, bw * 2 + 6, bh, "TRAIN MODEL", OB_CLR_INFO, OB_CLR_SECONDARY, OB_CLR_INFO, 8, true);
      CreateButton("BTN_RELOAD",  bx3, by3, bw, bh, "RELOAD AI", OB_CLR_TEXT, OB_CLR_SECONDARY, OB_CLR_BORDER, 8, true);

      CreateLabel("S9_TRN", lx, cur_y + 102, "Train: Idle", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S9_ORD", lx, cur_y + 118, "Last Order: NONE | Ret: 0 (NONE) | Err: 0", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S9_ERR", lx, cur_y + 134, "Event: -- | Up: 00:00:00 | Msg: --", OB_CLR_TEXT_SEC, 8, OB_FONT_MONO, true);
      CreateLabel("S9_INV", lx, cur_y + 150, "UI reads backend snapshot only | Controls never bypass RiskGate", OB_CLR_TEXT_SEC, 7, OB_FONT_UI, true);

      m_initialized = true;
      ApplyVisibility();
      ChartRedraw(m_chart_id);
      return true;
   }

   //--- Clean up all chart objects created by this dashboard
   void              Deinit()
   {
      if(m_prefix != "" && !m_headless_skip)
      {
         ObjectsDeleteAll(m_chart_id, m_prefix);
         ChartRedraw(m_chart_id);
      }
      m_initialized = false;
      m_body_count  = 0;
      ArrayResize(m_body_objects, 0);
   }

   //--- Fast pre-check so caller can skip building DashboardSnapshot when throttled/headless
   bool              ShouldUpdate(const bool force = false) const
   {
      if(!m_initialized || m_headless_skip)
         return false;
      if(force || m_last_update_ms == 0)
         return true;
      ulong min_interval_ms = (ulong)(1000 / MathMax(1, OB_DASHBOARD_MAX_HZ));
      return ((GetTickCount64() - m_last_update_ms) >= min_interval_ms);
   }

   //--- Throttled (max 1 Hz) render from backend DashboardSnapshot
   void              Update(const DashboardSnapshot &snap, const bool force = false)
   {
      if(!m_initialized || m_headless_skip)
         return;

      ulong now_ms = GetTickCount64();

      // Expire pending Reset Daily confirmation after timeout
      if(m_reset_confirm_pending && (now_ms - m_reset_confirm_ts_ms) >= OB_UI_RESET_CONFIRM_MS)
      {
         m_reset_confirm_pending = false;
         SetButtonStyle(m_btn_reset, "RESET DAILY", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER);
      }

      ulong min_interval_ms = (ulong)(1000 / MathMax(1, OB_DASHBOARD_MAX_HZ));
      if(!force && m_last_update_ms > 0 && (now_ms - m_last_update_ms) < min_interval_ms)
         return;

      m_last_update_ms = now_ms;

      int digits = (int)SymbolInfoInteger(snap.symbol != "" ? snap.symbol : _Symbol, SYMBOL_DIGITS);
      if(digits < 0 || digits > 8)
         digits = 5;

      // 1. Header
      string hdr_name = (snap.ea_name != "") ? snap.ea_name : OB_ASSET_EA_NAME;
      string hdr_ver  = (snap.ea_version != "") ? snap.ea_version : OB_ASSET_VERSION;
      string hdr_sym  = (snap.symbol != "") ? snap.symbol : _Symbol;
      string hdr_tfs  = (snap.active_timeframes != "") ? snap.active_timeframes : "D1/H4/H1/M15/M5";

      SetText("HDR_TITLE", hdr_name, OB_CLR_INFO);
      SetText("HDR_META",
              "v" + hdr_ver + " | " + hdr_sym + " | " + hdr_tfs + " | Magic: " + IntegerToString(snap.magic_number),
              OB_CLR_TEXT_SEC);

      string state_line = "SINGLE SYMBOL INSTANCE | STATE: " + StatusToString(snap.instance_status) +
                          " | MODE: " + TradingModeToString(snap.trading_mode);
      color state_clr = StatusColor(snap.instance_status);
      if(snap.safe_mode)
      {
         state_line = "SAFE MODE [" + SafeModeReasonToString(snap.safe_mode_reason) + "] | " +
                      TradingModeToString(snap.trading_mode);
         state_clr = OB_CLR_SELL;
      }
      SetText("HDR_STATE", state_line, state_clr);

      if(m_collapsed)
      {
         ChartRedraw(m_chart_id);
         return;
      }

      // 2. Status Strip
      SetText("S2_ENTRIES",
              snap.new_entries_allowed ? "ENTRIES: ON" : "ENTRIES: OFF",
              snap.new_entries_allowed ? OB_CLR_BUY : OB_CLR_NEUTRAL);
      SetText("S2_MARKET", "MKT: " + StatusToString(snap.market_status), StatusColor(snap.market_status));

      // Enforce: missing/unloaded AI model can never show ACTIVE
      ENUM_SYSTEM_STATUS effective_ai_status = snap.ai_status;
      if(snap.ai.status != STATUS_ACTIVE)
         effective_ai_status = snap.ai.status;
      SetText("S2_AI", "AI: " + StatusToString(effective_ai_status), StatusColor(effective_ai_status));
      SetText("S2_GATE", "GATE: " + StatusToString(snap.risk_gate_status), StatusColor(snap.risk_gate_status));
      SetText("S2_EXEC",
              "EXEC: " + StatusToString(snap.execution_status) + " | SAFE MODE: " +
              (snap.safe_mode ? ("ON (" + SafeModeReasonToString(snap.safe_mode_reason) + ")") : "OFF"),
              snap.safe_mode ? OB_CLR_SELL : StatusColor(snap.execution_status));

      // 3. Market
      SetText("S3_L1",
              StringFormat("Class: %s | Bid: %s | Ask: %s",
                           AssetClassToString(snap.asset_class),
                           DoubleToString(snap.bid, digits),
                           DoubleToString(snap.ask, digits)),
              OB_CLR_TEXT);
      SetText("S3_L2",
              StringFormat("Spread: %.1f pts | ATR: %.1f pts | Age: %ds",
                           snap.spread_points, snap.atr_points, snap.quote_age_sec),
              OB_CLR_TEXT_SEC);
      SetText("S3_L3",
              "Regime: " + RegimeToString(snap.regime) + " | MTF: " + snap.mtf_bias,
              RegimeColor(snap.regime));

      // 4. AI (missing model = ERROR / NOT AVAILABLE, never ACTIVE)
      bool ai_active = (snap.ai.status == STATUS_ACTIVE && snap.ai.model_version != "" && snap.ai.model_version != "N/A");
      ENUM_SYSTEM_STATUS ai_disp_status = ai_active ? STATUS_ACTIVE :
                                          (snap.ai.status == STATUS_ACTIVE ? STATUS_NOT_AVAILABLE : snap.ai.status);
      SetText("S4_L1",
              "Status: " + StatusToString(ai_disp_status) + " | Model: " +
              (snap.ai.model_version != "" ? snap.ai.model_version : "N/A"),
              StatusColor(ai_disp_status));
      if(ai_active)
      {
         SetText("S4_L2",
                 StringFormat("Dir: %s | B: %.1f%%  S: %.1f%%  H: %.1f%% | %.1f ms",
                              snap.ai.direction_label,
                              snap.ai.prob_buy * 100.0,
                              snap.ai.prob_sell * 100.0,
                              snap.ai.prob_hold * 100.0,
                              snap.ai.inference_ms),
                 OB_CLR_TEXT);
      }
      else
      {
         SetText("S4_L2", "Dir: HOLD | B: --  S: --  H: -- | 0.0 ms", OB_CLR_TEXT_SEC);
      }
      SetText("S4_L3",
              "AI Regime: " + RegimeToString(snap.ai.ai_regime) + " | Rec: " + AIRecoveryToString(snap.ai.ai_recovery),
              OB_CLR_TEXT_SEC);
      SetText("S4_L4",
              StringFormat("Edge: %.1f%% (%s) | Calib T: %.2f",
                           snap.ai.prob_margin * 100.0,
                           (snap.ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN ? "DECISIVE" : "AMBIGUOUS"),
                           snap.ai.calibration_temp),
              (snap.ai.prob_margin >= OB_AI_MIN_EDGE_MARGIN) ? OB_CLR_TEXT : OB_CLR_TEXT_SEC);

      // 5. Signal
      SetText("S5_L1",
              StringFormat("%s | %s | Conf: %.1f%% (%s)",
                           DirectionToString(snap.signal.direction),
                           snap.signal.strategy_name,
                           snap.signal.confidence,
                           ConfidenceBandToString(snap.signal.confidence_band)),
              DirectionColor(snap.signal.direction));
      SetText("S5_L2",
              StringFormat("Entry: %s | SL: %s | TP: %s | R: %.2f",
                           DoubleToString(snap.signal.entry_price, digits),
                           DoubleToString(snap.signal.stop_loss, digits),
                           DoubleToString(snap.signal.take_profit, digits),
                           snap.signal.expected_r),
              OB_CLR_TEXT_SEC);
      string rat = (snap.signal.rationale != "") ? snap.signal.rationale : "--";
      SetText("S5_L3", "Rationale: " + Truncate(rat, 56), OB_CLR_TEXT_SEC);

      // 6. Position / Basket
      SetText("S6_L1",
              StringFormat("Open: %d (B:%d S:%d) | NetVol: %.2f (B:%.2f S:%.2f)",
                           snap.positions.total_count,
                           snap.positions.buy_count,
                           snap.positions.sell_count,
                           snap.positions.net_volume,
                           snap.positions.buy_volume,
                           snap.positions.sell_volume),
              OB_CLR_TEXT);
      color pnl_clr = (snap.positions.net_floating_pnl > 0.0) ? OB_CLR_BUY :
                      ((snap.positions.net_floating_pnl < 0.0) ? OB_CLR_SELL : OB_CLR_TEXT_SEC);
      SetText("S6_L2",
              StringFormat("Float PnL: %.2f | Risk: %.2f | BE: %s",
                           snap.positions.net_floating_pnl,
                           snap.positions.open_risk_money,
                           DoubleToString(snap.basket.breakeven_price, digits)),
              pnl_clr);

      // 7. Recovery
      SetText("S7_L1",
              StringFormat("GRID: %s (%s) | Levels: %d/%d | Mult: %.1fx",
                           snap.grid_enabled ? "ON" : "OFF",
                           StatusToString(snap.grid_status),
                           snap.grid_levels,
                           snap.grid_max_levels,
                           OB_GRID_MULTIPLIER_STRICT),
              snap.grid_enabled ? StatusColor(snap.grid_status) : OB_CLR_NEUTRAL);
      SetText("S7_L2",
              StringFormat("HEDGE: %s (%s) | Vol: %.2f (%.1f%%)",
                           snap.hedge_enabled ? "ON" : "OFF",
                           StatusToString(snap.hedge_status),
                           snap.hedge_volume,
                           snap.hedge_ratio * 100.0),
              snap.hedge_enabled ? StatusColor(snap.hedge_status) : OB_CLR_NEUTRAL);

      // 8. Risk
      SetText("S8_L1",
              StringFormat("Bal: %.2f | Eq: %.2f | FreeM: %.2f | ML: %.1f%%",
                           snap.balance, snap.equity, snap.free_margin, snap.margin_level),
              OB_CLR_TEXT);
      SetText("S8_L2",
              StringFormat("DD Day: %.2f%% | Tot: %.2f%% | Bsk: %.2f%% | Tier: %s",
                           snap.daily_dd_pct, snap.total_dd_pct, snap.basket_dd_pct,
                           DDBandToString(snap.dd_band)),
              DDBandColor(snap.dd_band));
      if(snap.last_risk_gate.passed)
      {
         SetText("S8_L3",
                 StringFormat("RISK GATE: PASS | Vol: %.2f | Risk: %.2f%%",
                              snap.last_risk_gate.allowed_volume,
                              snap.last_risk_gate.estimated_risk_pct),
                 OB_CLR_BUY);
      }
      else
      {
         SetText("S8_L3",
                 "RISK GATE: BLOCK (" + Truncate(snap.last_risk_gate.block_code + ": " + snap.last_risk_gate.reason, 44) + ")",
                 OB_CLR_SELL);
      }

      // 9. Controls & Footer
      SetButtonStyle(m_btn_entries,
                     snap.new_entries_allowed ? "ENTRIES: ON" : "ENTRIES: OFF",
                     snap.new_entries_allowed ? OB_CLR_BUY : OB_CLR_NEUTRAL,
                     OB_CLR_SECONDARY,
                     snap.new_entries_allowed ? OB_CLR_BUY : OB_CLR_BORDER);

      SetButtonStyle(m_btn_safe,
                     snap.safe_mode ? "SAFE MODE: ON" : "SAFE MODE: OFF",
                     snap.safe_mode ? OB_CLR_SELL : OB_CLR_TEXT,
                     OB_CLR_SECONDARY,
                     snap.safe_mode ? OB_CLR_SELL : OB_CLR_BORDER);

      SetButtonStyle(m_btn_grid,
                     snap.grid_enabled ? "GRID: ON" : "GRID: OFF",
                     snap.grid_enabled ? OB_CLR_WARNING : OB_CLR_NEUTRAL,
                     OB_CLR_SECONDARY,
                     snap.grid_enabled ? OB_CLR_WARNING : OB_CLR_BORDER);

      SetButtonStyle(m_btn_hedge,
                     snap.hedge_enabled ? "HEDGE: ON" : "HEDGE: OFF",
                     snap.hedge_enabled ? OB_CLR_WARNING : OB_CLR_NEUTRAL,
                     OB_CLR_SECONDARY,
                     snap.hedge_enabled ? OB_CLR_WARNING : OB_CLR_BORDER);

      if(!m_reset_confirm_pending)
         SetButtonStyle(m_btn_reset, "RESET DAILY", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER);

      color tr_clr     = OB_CLR_INFO;
      string tr_lbl    = "TRAIN MODEL";
      color tr_txt_clr = OB_CLR_TEXT_SEC;

      if(snap.train_status == TRAIN_EXPORTING)
      {
         tr_clr     = OB_CLR_WARNING;
         tr_lbl     = "EXPORTING...";
         tr_txt_clr = OB_CLR_WARNING;
      }
      else if(snap.train_status == TRAIN_WAITING_PYTHON || snap.train_status == TRAIN_TRAINING)
      {
         tr_clr     = OB_CLR_WARNING;
         tr_lbl     = "TRAINING...";
         tr_txt_clr = OB_CLR_WARNING;
      }
      else if(snap.train_status == TRAIN_READY)
      {
         tr_clr     = OB_CLR_BUY;
         tr_lbl     = "TRAIN MODEL";
         tr_txt_clr = OB_CLR_BUY;
      }
      else if(snap.train_status == TRAIN_ERROR)
      {
         tr_clr     = OB_CLR_SELL;
         tr_lbl     = "TRAIN FAILED";
         tr_txt_clr = OB_CLR_SELL;
      }
      else if(snap.train_status == TRAIN_BLOCKED_TESTER)
      {
         tr_clr     = OB_CLR_NEUTRAL;
         tr_lbl     = "TRAIN BLOCKED";
         tr_txt_clr = OB_CLR_TEXT_SEC;
      }
      SetButtonStyle(m_btn_train, tr_lbl, tr_clr, OB_CLR_SECONDARY,
                     (snap.train_status == TRAIN_BLOCKED_TESTER) ? OB_CLR_BORDER : tr_clr);

      string tr_status_line = (snap.train_status_text != "") ? snap.train_status_text : TrainStatusToString(snap.train_status);
      SetText("S9_TRN", "Train: " + Truncate(tr_status_line, 58), tr_txt_clr);

      SetText("S9_ORD",
              StringFormat("Last Order: %s | Ret: %u (%s) | Err: %d",
                           snap.last_order.action_label,
                           snap.last_order.retcode,
                           Truncate(snap.last_order.retcode_desc, 16),
                           snap.last_order.last_error),
              snap.last_order.success ? OB_CLR_BUY : OB_CLR_TEXT_SEC);

      string evt_time = (snap.last_event_time > 0) ? TimeToString(snap.last_event_time, TIME_SECONDS) : "--:--:--";
      string err_msg  = (snap.last_error_text != "") ? Truncate(snap.last_error_text, 28) : "--";
      SetText("S9_ERR",
              "Event: " + evt_time + " | Up: " + FormatUptime(snap.uptime_sec) + " | Msg: " + err_msg,
              (snap.last_error_text != "") ? OB_CLR_WARNING : OB_CLR_TEXT_SEC);

      ChartRedraw(m_chart_id);
   }

   //--- Handle chart button clicks; emits command request to backend
   ENUM_UI_COMMAND   OnChartEvent(const int id, const long &lparam,
                                  const double &dparam, const string &sparam)
   {
      if(!m_initialized || m_headless_skip)
         return UI_CMD_NONE;

      if(id != CHARTEVENT_OBJECT_CLICK)
         return UI_CMD_NONE;

      // Reset visual pressed state immediately
      if(ObjectFind(m_chart_id, sparam) >= 0)
         ObjectSetInteger(m_chart_id, sparam, OBJPROP_STATE, false);

      if(sparam == m_btn_collapse)
      {
         SetCollapsed(!m_collapsed);
         return UI_CMD_TOGGLE_COLLAPSE;
      }
      for(int i = 0; i < OB_SEC_COUNT; i++)
      {
         if(sparam == m_btn_sec[i])
         {
            m_sec_collapsed[i] = !m_sec_collapsed[i];
            if(!m_collapsed)
            {
               ApplyVisibility();
               ChartRedraw(m_chart_id);
            }
            return UI_CMD_NONE;
         }
      }
      if(sparam == m_btn_entries)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TOGGLE_NEW_ENTRIES;
      }
      if(sparam == m_btn_safe)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TOGGLE_SAFE_MODE;
      }
      if(sparam == m_btn_estop)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_EMERGENCY_STOP;
      }
      if(sparam == m_btn_grid)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TOGGLE_GRID;
      }
      if(sparam == m_btn_hedge)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TOGGLE_HEDGE;
      }
      if(sparam == m_btn_reset)
      {
         ulong now_ms = GetTickCount64();
         if(!m_reset_confirm_pending || (now_ms - m_reset_confirm_ts_ms) >= OB_UI_RESET_CONFIRM_MS)
         {
            m_reset_confirm_pending = true;
            m_reset_confirm_ts_ms   = now_ms;
            SetButtonStyle(m_btn_reset, "CONFIRM RESET?", OB_CLR_WARNING, OB_CLR_SECONDARY, OB_CLR_WARNING);
            ChartRedraw(m_chart_id);
            return UI_CMD_NONE;
         }
         m_reset_confirm_pending = false;
         SetButtonStyle(m_btn_reset, "RESET DAILY", OB_CLR_TEXT_SEC, OB_CLR_SECONDARY, OB_CLR_BORDER);
         ChartRedraw(m_chart_id);
         return UI_CMD_RESET_DAILY_STATS;
      }
      if(sparam == m_btn_train)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_TRAIN_MODEL;
      }
      if(sparam == m_btn_reload)
      {
         ChartRedraw(m_chart_id);
         return UI_CMD_RELOAD_AI;
      }

      return UI_CMD_NONE;
   }
};

#endif // __OB_MAAT_DASHBOARD_MQH__
