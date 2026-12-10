//+------------------------------------------------------------------+
//|                                                  Performance.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Bounded Memory, Handle & Latency Monitor (1 GB VPS Safe)    |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_PERFORMANCE_MQH__
#define __OB_MAAT_PERFORMANCE_MQH__

#include "..\Core\Contracts.mqh"

class CPerformanceMonitor
{
private:
   datetime m_start_time;
   ulong    m_cycle_start_us;
   double   m_last_cycle_ms;
   double   m_peak_cycle_ms;
   int      m_active_handles;
   int      m_max_handles;
   int      m_max_chart_objects;
   int      m_memory_limit_mb;
   int      m_used_memory_mb;
   int      m_avail_memory_mb;
   datetime m_last_mem_check;

public:
   CPerformanceMonitor()
   {
      m_start_time        = 0;
      m_cycle_start_us    = 0;
      m_last_cycle_ms     = 0.0;
      m_peak_cycle_ms     = 0.0;
      m_active_handles    = 0;
      m_max_handles       = 16;
      m_max_chart_objects = 250;
      m_memory_limit_mb   = 768;   // Conservative ceiling for 1 GB RAM VPS
      m_used_memory_mb    = 0;
      m_avail_memory_mb   = 0;
      m_last_mem_check    = 0;
   }

   void Init(const int max_handles = 16,
             const int max_chart_objects = 250,
             const int memory_limit_mb = 768)
   {
      m_start_time        = TimeCurrent();
      m_last_cycle_ms     = 0.0;
      m_peak_cycle_ms     = 0.0;
      m_active_handles    = 0;
      m_max_handles       = MathMax(4, max_handles);
      m_max_chart_objects = MathMax(50, max_chart_objects);
      m_memory_limit_mb   = MathMax(256, memory_limit_mb);
      RefreshMemoryStats();
   }

   void BeginCycle()
   {
      m_cycle_start_us = GetMicrosecondCount();
   }

   void EndCycle()
   {
      ulong elapsed_us = GetMicrosecondCount() - m_cycle_start_us;
      m_last_cycle_ms = (double)elapsed_us / 1000.0;
      if(m_last_cycle_ms > m_peak_cycle_ms)
         m_peak_cycle_ms = m_last_cycle_ms;
   }

   void RefreshMemoryStats()
   {
      datetime now = TimeCurrent();
      if(m_last_mem_check > 0 && (now - m_last_mem_check) < 10)
         return;
      m_last_mem_check  = now;
      m_used_memory_mb  = (int)TerminalInfoInteger(TERMINAL_MEMORY_USED);
      m_avail_memory_mb = (int)TerminalInfoInteger(TERMINAL_MEMORY_AVAILABLE);
   }

   void RegisterHandle()
   {
      m_active_handles++;
   }

   void UnregisterHandle()
   {
      if(m_active_handles > 0)
         m_active_handles--;
   }

   bool IsMemoryHealthy()
   {
      RefreshMemoryStats();
      if(m_used_memory_mb > 0 && m_used_memory_mb >= m_memory_limit_mb)
         return false;
      if(m_active_handles > m_max_handles)
         return false;
      return true;
   }

   bool IsChartObjectCountHealthy(const long chart_id = 0) const
   {
      int total = ObjectsTotal(chart_id);
      return (total <= m_max_chart_objects);
   }

   long   GetUptimeSeconds() const
   {
      if(m_start_time <= 0)
         return 0;
      return MathMax(0, (long)(TimeCurrent() - m_start_time));
   }

   double GetLastCycleMs()   const { return m_last_cycle_ms; }
   double GetPeakCycleMs()   const { return m_peak_cycle_ms; }
   int    GetActiveHandles() const { return m_active_handles; }
   int    GetUsedMemoryMB()  const { return m_used_memory_mb; }
   int    GetAvailMemoryMB() const { return m_avail_memory_mb; }
};

#endif // __OB_MAAT_PERFORMANCE_MQH__
