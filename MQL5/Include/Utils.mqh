//+------------------------------------------------------------------+
//|                                                      Utils.mqh   |
//|                                        Copyright 2026, Okizman   |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Okizman"
#property link      ""

//+------------------------------------------------------------------+
//| Helper to read indicator buffer values safely                    |
//+------------------------------------------------------------------+
double GetBufferValue(int handle, int buffer_index, int shift)
  {
   double val[1];
   if(CopyBuffer(handle, buffer_index, shift, 1, val) > 0)
      return val[0];
   return EMPTY_VALUE;
  }

//+------------------------------------------------------------------+
//| Cooldown tracker to prevent overtrading                          |
//+------------------------------------------------------------------+
bool IsCooldownActive(datetime &trade_time_ref, int cooldown_candles, ENUM_TIMEFRAMES period)
  {
   if(trade_time_ref == 0) return false;
   int shift = iBarShift(Symbol(), period, trade_time_ref);
   if(shift >= 0 && shift < cooldown_candles) return true;
   return false;
  }

//+------------------------------------------------------------------+
//| Helper to read indicator buffer values safely with success flag  |
//+------------------------------------------------------------------+
bool GetBufferSafe(int handle, int buffer_index, int shift, double &out_value)
  {
   double val[1];
   if(CopyBuffer(handle, buffer_index, shift, 1, val) > 0)
     {
      out_value = val[0];
      return true;
     }
   return false;
  }
//+------------------------------------------------------------------+
