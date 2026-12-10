//+------------------------------------------------------------------+
//|                                                     Identity.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|    Instance Identity & Duplicate Account+Symbol+Magic Guard      |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_IDENTITY_MQH__
#define __OB_MAAT_IDENTITY_MQH__

#include "Contracts.mqh"

class CIdentityGuard
{
private:
   long     m_account_login;
   string   m_symbol;
   long     m_magic;
   long     m_chart_id;
   string   m_gv_time_key;
   string   m_gv_chart_key;
   bool     m_owns_lock;
   bool     m_has_conflict;
   int      m_stale_lock_seconds;
   datetime m_last_heartbeat;

   double ChartIdToDouble(const long cid) const
   {
      return (double)(cid % 1000000000LL);
   }

public:
   CIdentityGuard()
   {
      m_account_login      = 0;
      m_symbol             = _Symbol;
      m_magic              = OB_DEFAULT_MAGIC_NUMBER;
      m_chart_id           = 0;
      m_gv_time_key        = "";
      m_gv_chart_key       = "";
      m_owns_lock          = false;
      m_has_conflict       = false;
      m_stale_lock_seconds = 60;
      m_last_heartbeat     = 0;
   }

   ~CIdentityGuard()
   {
      Release();
   }

   bool Init(const string symbol, const long magic, const int stale_seconds = 60)
   {
      m_account_login      = AccountInfoInteger(ACCOUNT_LOGIN);
      m_symbol             = symbol;
      m_magic              = magic;
      m_chart_id           = ChartID();
      m_stale_lock_seconds = MathMax(15, stale_seconds);
      m_owns_lock          = false;
      m_has_conflict       = false;

      string prefix  = StringFormat("OBMAAT_%I64d_%s_%I64d", m_account_login, m_symbol, m_magic);
      m_gv_time_key  = prefix + "_TS";
      m_gv_chart_key = prefix + "_CID";

      datetime now = TimeLocal();
      double my_cid = ChartIdToDouble(m_chart_id);

      if(GlobalVariableCheck(m_gv_time_key) && GlobalVariableCheck(m_gv_chart_key))
      {
         datetime existing_ts  = (datetime)GlobalVariableGet(m_gv_time_key);
         double   existing_cid = GlobalVariableGet(m_gv_chart_key);

         if(MathAbs(existing_cid - my_cid) > 0.5 && (now - existing_ts) <= m_stale_lock_seconds)
         {
            m_has_conflict = true;
            m_owns_lock    = false;
            return false;
         }
      }

      GlobalVariableSet(m_gv_time_key, (double)now);
      GlobalVariableSet(m_gv_chart_key, my_cid);
      m_owns_lock      = true;
      m_last_heartbeat = now;
      return true;
   }

   void Heartbeat()
   {
      if(!m_owns_lock || m_has_conflict)
         return;

      datetime now = TimeLocal();
      if((now - m_last_heartbeat) < 5)
         return;

      // Verify nobody else hijacked the lock
      if(GlobalVariableCheck(m_gv_chart_key))
      {
         double cid = GlobalVariableGet(m_gv_chart_key);
         if(MathAbs(cid - ChartIdToDouble(m_chart_id)) > 0.5)
         {
            m_has_conflict = true;
            m_owns_lock    = false;
            return;
         }
      }

      GlobalVariableSet(m_gv_time_key, (double)now);
      m_last_heartbeat = now;
   }

   void Release()
   {
      if(m_owns_lock && !m_has_conflict)
      {
         if(GlobalVariableCheck(m_gv_time_key))
            GlobalVariableDel(m_gv_time_key);
         if(GlobalVariableCheck(m_gv_chart_key))
            GlobalVariableDel(m_gv_chart_key);
      }
      m_owns_lock = false;
   }

   bool MatchesOrderFilter(const string order_symbol, const long order_magic) const
   {
      return (order_symbol == m_symbol && order_magic == m_magic);
   }

   bool   HasMagicConflict() const { return m_has_conflict; }
   bool   OwnsLock()         const { return m_owns_lock; }
   long   GetAccountLogin()  const { return m_account_login; }
   string GetSymbol()        const { return m_symbol; }
   long   GetMagic()         const { return m_magic; }
   long   GetChartId()       const { return m_chart_id; }
};

#endif // __OB_MAAT_IDENTITY_MQH__
