//+------------------------------------------------------------------+
//|                                        Liquidity_Zones_Pro.mq5   |
//|                                        Copyright 2026, Okizman |
//|                                                                  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Okizman"
#property link      ""
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 5
#property indicator_plots   0

//--- Input parameters
input int    InpATRPeriod    = 14;    // ATR Period for Tolerance
input double InpATRTolerance = 0.2;   // ATR Multiplier for Equal Highs/Lows
input int    InpMaxTouches   = 2;     // Max touches before zone is invalidated
input int    InpMaxZones     = 10;    // Maximum active zones to track

//--- Indicator buffers (EA Data)
double BuyZoneBuffer[];       // Buffer 0: Buy Liquidity Zone Price
double SellZoneBuffer[];      // Buffer 1: Sell Liquidity Zone Price
double SweepSignalBuffer[];   // Buffer 2: Sweep Signal (1=buy sweep, -1=sell sweep)
double ZoneStrengthBuffer[];  // Buffer 3: Zone Strength
double TargetBuffer[];        // Buffer 4: Nearest Opposite Target

// Internal state tracking for zones
struct Zone {
   datetime creation_time;
   double price;
   int type;         // 1 for Buy (Low), -1 for Sell (High)
   int touches;
   bool active;
   string obj_name;
};
Zone active_zones[];

int atr_handle;
double atr_buffer[];

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
  {
   SetIndexBuffer(0, BuyZoneBuffer, INDICATOR_DATA);
   SetIndexBuffer(1, SellZoneBuffer, INDICATOR_DATA);
   SetIndexBuffer(2, SweepSignalBuffer, INDICATOR_DATA);
   SetIndexBuffer(3, ZoneStrengthBuffer, INDICATOR_DATA);
   SetIndexBuffer(4, TargetBuffer, INDICATOR_DATA);

   for(int i = 0; i < 5; i++)
     {
      PlotIndexSetInteger(i, PLOT_DRAW_TYPE, DRAW_NONE);
      PlotIndexSetDouble(i, PLOT_EMPTY_VALUE, EMPTY_VALUE);
     }
     
   PlotIndexSetString(0, PLOT_LABEL, "Buy Zone Price");
   PlotIndexSetString(1, PLOT_LABEL, "Sell Zone Price");
   PlotIndexSetString(2, PLOT_LABEL, "Sweep Signal");
   PlotIndexSetString(3, PLOT_LABEL, "Zone Strength");
   PlotIndexSetString(4, PLOT_LABEL, "Opposite Target");

   ArrayInitialize(BuyZoneBuffer, EMPTY_VALUE);
   ArrayInitialize(SellZoneBuffer, EMPTY_VALUE);
   ArrayInitialize(SweepSignalBuffer, 0.0);
   ArrayInitialize(ZoneStrengthBuffer, 0.0);
   ArrayInitialize(TargetBuffer, EMPTY_VALUE);

   atr_handle = iATR(_Symbol, PERIOD_CURRENT, InpATRPeriod);
   if(atr_handle == INVALID_HANDLE)
     {
      Print("Error initializing ATR handle");
      return(INIT_FAILED);
     }
     
   ArrayResize(active_zones, 0);

   Print("Liquidity Zones Pro Initialized.");
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Custom indicator deinitialization function                       |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   IndicatorRelease(atr_handle);
   ObjectsDeleteAll(0, "LiqZone_");
  }

//+------------------------------------------------------------------+
//| Custom indicator iteration function                              |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   ArraySetAsSeries(time, true);
   ArraySetAsSeries(high, true);
   ArraySetAsSeries(low, true);
   ArraySetAsSeries(close, true);
   
   ArraySetAsSeries(BuyZoneBuffer, true);
   ArraySetAsSeries(SellZoneBuffer, true);
   ArraySetAsSeries(SweepSignalBuffer, true);
   ArraySetAsSeries(ZoneStrengthBuffer, true);
   ArraySetAsSeries(TargetBuffer, true);

   if(rates_total < InpATRPeriod + 10) return 0;

   int limit = rates_total - prev_calculated;
   if(limit > 1) 
     {
      limit = rates_total - 4; 
      ArrayResize(active_zones, 0);
      ObjectsDeleteAll(0, "LiqZone_");
     }
   if(limit <= 0) limit = 1; // Update current bar and previous just in case

   // Ensure ATR buffer is large enough
   if(ArraySize(atr_buffer) < limit + 1)
      ArrayResize(atr_buffer, limit + 1);
      
   int copied = CopyBuffer(atr_handle, 0, 0, limit + 1, atr_buffer);
   if(copied <= 0) return 0;
   ArraySetAsSeries(atr_buffer, true);

   for(int i = limit; i >= 0; i--)
     {
      if(i + 2 >= rates_total) continue;
      
      BuyZoneBuffer[i] = EMPTY_VALUE;
      SellZoneBuffer[i] = EMPTY_VALUE;
      SweepSignalBuffer[i] = 0;
      ZoneStrengthBuffer[i] = 0;
      TargetBuffer[i] = EMPTY_VALUE;
      
      double current_atr = atr_buffer[i];
      double tolerance = current_atr * InpATRTolerance;
      bool is_closed = (i > 0);
      
      // 1. Detect Sweeps
      int sweep_signal = 0;
      for(int z = 0; z < ArraySize(active_zones); z++)
        {
         if(!active_zones[z].active) continue;
         
         if(active_zones[z].type == -1) // Sell Zone (Above)
           {
            if(high[i] > active_zones[z].price)
              {
               sweep_signal = -1; // Sell Sweep
               if(is_closed)
                 {
                  active_zones[z].active = false;
                  if(active_zones[z].obj_name != "") 
                    {
                     ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_RAY_RIGHT, false);
                     ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_TIME, 1, time[i]);
                    }
                 }
              }
           }
         else if(active_zones[z].type == 1) // Buy Zone (Below)
           {
            if(low[i] < active_zones[z].price)
              {
               sweep_signal = 1; // Buy Sweep
               if(is_closed)
                 {
                  active_zones[z].active = false;
                  if(active_zones[z].obj_name != "") 
                    {
                     ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_RAY_RIGHT, false);
                     ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_TIME, 1, time[i]);
                    }
                 }
              }
           }
        }
      SweepSignalBuffer[i] = sweep_signal;
      
      // 2. Detect Swings at i+1 (Only commit if i > 0 to avoid mutating state incorrectly)
      if(is_closed)
        {
         bool isSwingHigh = (high[i+1] > high[i+2]) && (high[i+1] > high[i]);
         bool isSwingLow = (low[i+1] < low[i+2]) && (low[i+1] < low[i]);
         
         if(isSwingHigh)
           {
            bool merged = false;
            for(int z = 0; z < ArraySize(active_zones); z++)
              {
               if(active_zones[z].active && active_zones[z].type == -1)
                 {
                  if(MathAbs(active_zones[z].price - high[i+1]) <= tolerance)
                    {
                     active_zones[z].touches++;
                     active_zones[z].price = MathMax(active_zones[z].price, high[i+1]); 
                     if(active_zones[z].obj_name != "")
                        ObjectSetDouble(0, active_zones[z].obj_name, OBJPROP_PRICE, 0, active_zones[z].price);
                     merged = true;
                     if(active_zones[z].touches > InpMaxTouches)
                       {
                        active_zones[z].active = false; // Invalidate weak zone
                        if(active_zones[z].obj_name != "") 
                          {
                           ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_RAY_RIGHT, false);
                           ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_TIME, 1, time[i+1]);
                           ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_COLOR, clrDarkGray);
                          }
                       }
                     break;
                    }
                 }
              }
            if(!merged) AddNewZone(-1, high[i+1], time[i+1]);
           }
           
         if(isSwingLow)
           {
            bool merged = false;
            for(int z = 0; z < ArraySize(active_zones); z++)
              {
               if(active_zones[z].active && active_zones[z].type == 1)
                 {
                  if(MathAbs(active_zones[z].price - low[i+1]) <= tolerance)
                    {
                     active_zones[z].touches++;
                     active_zones[z].price = MathMin(active_zones[z].price, low[i+1]);
                     if(active_zones[z].obj_name != "")
                        ObjectSetDouble(0, active_zones[z].obj_name, OBJPROP_PRICE, 0, active_zones[z].price);
                     merged = true;
                     if(active_zones[z].touches > InpMaxTouches)
                       {
                        active_zones[z].active = false;
                        if(active_zones[z].obj_name != "") 
                          {
                           ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_RAY_RIGHT, false);
                           ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_TIME, 1, time[i+1]);
                           ObjectSetInteger(0, active_zones[z].obj_name, OBJPROP_COLOR, clrDarkGray);
                          }
                       }
                     break;
                    }
                 }
              }
            if(!merged) AddNewZone(1, low[i+1], time[i+1]);
           }
           
         CleanOldZones();
        }
      
      // 3. Populate Buffers with Nearest Zones
      double nearest_buy = 0;
      double nearest_sell = 9999999;
      int buy_str = 0, sell_str = 0;
      
      for(int z = 0; z < ArraySize(active_zones); z++)
        {
         if(!active_zones[z].active) continue;
         
         if(active_zones[z].type == 1)
           {
            if(active_zones[z].price > nearest_buy && active_zones[z].price < close[i])
              {
               nearest_buy = active_zones[z].price;
               buy_str = active_zones[z].touches;
              }
           }
         else if(active_zones[z].type == -1)
           {
            if(active_zones[z].price < nearest_sell && active_zones[z].price > close[i])
              {
               nearest_sell = active_zones[z].price;
               sell_str = active_zones[z].touches;
              }
           }
        }
        
      if(nearest_buy > 0) BuyZoneBuffer[i] = nearest_buy;
      if(nearest_sell < 9999999) SellZoneBuffer[i] = nearest_sell;
      
      if(sweep_signal == 1 && nearest_sell < 9999999) TargetBuffer[i] = nearest_sell;
      else if(sweep_signal == -1 && nearest_buy > 0) TargetBuffer[i] = nearest_buy;
      
      ZoneStrengthBuffer[i] = MathMax(buy_str, sell_str);
     }
     
   return(rates_total);
  }

//+------------------------------------------------------------------+
//| Add a new active zone                                            |
//+------------------------------------------------------------------+
void AddNewZone(int type, double price, datetime time)
  {
   int size = ArraySize(active_zones);
   ArrayResize(active_zones, size + 1);
   
   active_zones[size].type = type;
   active_zones[size].price = price;
   active_zones[size].creation_time = time;
   active_zones[size].touches = 1;
   active_zones[size].active = true;
   
   string name = "LiqZone_" + IntegerToString(type) + "_" + TimeToString(time);
   active_zones[size].obj_name = name;
   
   ObjectCreate(0, name, OBJ_TREND, 0, time, price, time, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, type == 1 ? clrDodgerBlue : clrOrangeRed);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
  }

//+------------------------------------------------------------------+
//| Clean old zones to keep maximum active zones limit               |
//+------------------------------------------------------------------+
void CleanOldZones()
  {
   int active_count = 0;
   // Count from newest to oldest
   for(int i = ArraySize(active_zones) - 1; i >= 0; i--)
     {
      if(active_zones[i].active)
        {
         active_count++;
         if(active_count > InpMaxZones)
           {
            active_zones[i].active = false;
            if(active_zones[i].obj_name != "") 
              {
               ObjectSetInteger(0, active_zones[i].obj_name, OBJPROP_RAY_RIGHT, false);
               ObjectSetInteger(0, active_zones[i].obj_name, OBJPROP_COLOR, clrDarkGray);
              }
           }
        }
     }
  }
//+------------------------------------------------------------------+
