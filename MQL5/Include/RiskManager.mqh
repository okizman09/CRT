//+------------------------------------------------------------------+
//|                                                RiskManager.mqh   |
//|                                        Copyright 2026, Okizman   |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Okizman"
#property link      ""

//+------------------------------------------------------------------+
//| Calculate Lot Size based on risk percentage and SL distance      |
//+------------------------------------------------------------------+
double CalculateLotSize(double risk_percent, double sl_distance_points)
  {
   if(sl_distance_points <= 0) return 0.0;
   
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double risk_money = balance * (risk_percent / 100.0);
   
   double tick_value = SymbolInfoDouble(Symbol(), SYMBOL_TRADE_TICK_VALUE);
   double tick_size = SymbolInfoDouble(Symbol(), SYMBOL_TRADE_TICK_SIZE);
   
   if(tick_size == 0 || tick_value == 0) return 0.0;
   
   double money_per_point = tick_value / (tick_size / Point());
   double loss_per_lot = sl_distance_points * money_per_point;
   
   if(loss_per_lot == 0) return 0.0;
   
   double lot = risk_money / loss_per_lot;
   
   double min_lot = SymbolInfoDouble(Symbol(), SYMBOL_VOLUME_MIN);
   double max_lot = SymbolInfoDouble(Symbol(), SYMBOL_VOLUME_MAX);
   double step_lot = SymbolInfoDouble(Symbol(), SYMBOL_VOLUME_STEP);
   
   lot = MathRound(lot / step_lot) * step_lot;
   if(lot < min_lot) lot = min_lot;
   if(lot > max_lot) lot = max_lot;
   
   return lot;
  }
//+------------------------------------------------------------------+
