//+------------------------------------------------------------------+
//|                                                CIE_CRT_Pro.mq5   |
//|                                        Copyright 2026, Okizman |
//|                                                                  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Okizman"
#property link      ""
#property version   "1.00"
#property indicator_chart_window

// EA BUFFERS + VISUAL BUFFERS + STATE BUFFER
#property indicator_buffers 9
#property indicator_plots   8

//--- Input parameters
input ENUM_TIMEFRAMES InpHTFPeriod = PERIOD_H4;   // HTF Trend Period
input ENUM_TIMEFRAMES InpMacroPeriod = PERIOD_D1; // Macro PD Array Period
input int      InpMinScore     = 2;               // Minimum Score (Max 3)
input bool     InpEnableAlerts = true;            // Enable Pop-up Alerts
input bool     InpEnablePush   = true;            // Enable Push Notifications

//--- Indicator buffers
double         BuyBuffer[];       // Buffer 0: 1 or EMPTY
double         SellBuffer[];      // Buffer 1: -1 or EMPTY
double         EntryBuffer[];     // Buffer 2: Entry Price
double         SweepHighBuffer[]; // Buffer 3: Sweep High
double         SweepLowBuffer[];  // Buffer 4: Sweep Low
double         ScoreBuffer[];     // Buffer 5: Signal Strength (Score)
double         VisualBuyBuffer[]; // Buffer 6: Visual Buy Arrow
double         VisualSellBuffer[];// Buffer 7: Visual Sell Arrow
double         StateBuffer[];     // Buffer 8: State Tracking

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
  {
//--- EA Data Buffers (Plot 0 to 5 -> DRAW_NONE)
   SetIndexBuffer(0, BuyBuffer, INDICATOR_DATA);
   SetIndexBuffer(1, SellBuffer, INDICATOR_DATA);
   SetIndexBuffer(2, EntryBuffer, INDICATOR_DATA);
   SetIndexBuffer(3, SweepHighBuffer, INDICATOR_DATA);
   SetIndexBuffer(4, SweepLowBuffer, INDICATOR_DATA);
   SetIndexBuffer(5, ScoreBuffer, INDICATOR_DATA);
   
//--- Visual Buffers (Plot 6 to 7)
   SetIndexBuffer(6, VisualBuyBuffer, INDICATOR_DATA);
   SetIndexBuffer(7, VisualSellBuffer, INDICATOR_DATA);

//--- State Buffer
   SetIndexBuffer(8, StateBuffer, INDICATOR_CALCULATIONS);

//--- Configure Data Plots (Hide from chart, keep data available)
   for(int i = 0; i <= 5; i++)
     {
      PlotIndexSetInteger(i, PLOT_DRAW_TYPE, DRAW_NONE);
      PlotIndexSetDouble(i, PLOT_EMPTY_VALUE, EMPTY_VALUE);
     }
   
   PlotIndexSetString(0, PLOT_LABEL, "Buy Signal (EA)");
   PlotIndexSetString(1, PLOT_LABEL, "Sell Signal (EA)");
   PlotIndexSetString(2, PLOT_LABEL, "Entry Price");
   PlotIndexSetString(3, PLOT_LABEL, "Sweep High");
   PlotIndexSetString(4, PLOT_LABEL, "Sweep Low");
   PlotIndexSetString(5, PLOT_LABEL, "Score");

//--- Configure Visual Plots
   PlotIndexSetInteger(6, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(6, PLOT_ARROW, 233); // Up Arrow
   PlotIndexSetInteger(6, PLOT_LINE_COLOR, clrLime);
   PlotIndexSetInteger(6, PLOT_LINE_WIDTH, 3);
   PlotIndexSetString(6, PLOT_LABEL, "CRT Buy (Visual)");
   PlotIndexSetDouble(6, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(7, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(7, PLOT_ARROW, 234); // Down Arrow
   PlotIndexSetInteger(7, PLOT_LINE_COLOR, clrRed);
   PlotIndexSetInteger(7, PLOT_LINE_WIDTH, 3);
   PlotIndexSetString(7, PLOT_LABEL, "CRT Sell (Visual)");
   PlotIndexSetDouble(7, PLOT_EMPTY_VALUE, EMPTY_VALUE);

//--- Initialize arrays
   ArrayInitialize(BuyBuffer, EMPTY_VALUE);
   ArrayInitialize(SellBuffer, EMPTY_VALUE);
   ArrayInitialize(EntryBuffer, EMPTY_VALUE);
   ArrayInitialize(SweepHighBuffer, EMPTY_VALUE);
   ArrayInitialize(SweepLowBuffer, EMPTY_VALUE);
   ArrayInitialize(ScoreBuffer, EMPTY_VALUE);
   ArrayInitialize(VisualBuyBuffer, EMPTY_VALUE);
   ArrayInitialize(VisualSellBuffer, EMPTY_VALUE);
   ArrayInitialize(StateBuffer, 0.0);

   Print("CIE CRT Pro Initialized. Pure Price Action Engine.");
   return(INIT_SUCCEEDED);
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
   ArraySetAsSeries(open, true);
   ArraySetAsSeries(high, true);
   ArraySetAsSeries(low, true);
   ArraySetAsSeries(close, true);
   
   ArraySetAsSeries(BuyBuffer, true);
   ArraySetAsSeries(SellBuffer, true);
   ArraySetAsSeries(EntryBuffer, true);
   ArraySetAsSeries(SweepHighBuffer, true);
   ArraySetAsSeries(SweepLowBuffer, true);
   ArraySetAsSeries(ScoreBuffer, true);
   ArraySetAsSeries(VisualBuyBuffer, true);
   ArraySetAsSeries(VisualSellBuffer, true);
   ArraySetAsSeries(StateBuffer, true);

   if(rates_total < 50) return 0;

   int limit = rates_total - prev_calculated;
   if(limit > 1) limit = rates_total - 4; 
   if(limit <= 0) limit = 1;

   for(int i = limit; i > 0; i--)
     {
      if(i + 3 >= rates_total) 
        {
         StateBuffer[i] = 0.0;
         continue;
        }
      
      // Reset buffers
      BuyBuffer[i] = EMPTY_VALUE;
      SellBuffer[i] = EMPTY_VALUE;
      EntryBuffer[i] = EMPTY_VALUE;
      SweepHighBuffer[i] = EMPTY_VALUE;
      SweepLowBuffer[i] = EMPTY_VALUE;
      ScoreBuffer[i] = EMPTY_VALUE;
      VisualBuyBuffer[i] = EMPTY_VALUE;
      VisualSellBuffer[i] = EMPTY_VALUE;
      
      int currentState = (i + 1 < rates_total) ? (int)StateBuffer[i+1] : 0;
      StateBuffer[i] = currentState; 
      
      int c3 = i;     // Candle 3: Confirmation
      int c2 = i + 1; // Candle 2: Sweep
      int c1 = i + 2; // Candle 1: Range Reference
      int pre = i + 3;// Preceding context bar
      
      //------------- 1. CORE CRT STRUCTURE -------------
      
      // Sweep check
      bool sellSweep = (high[c2] > high[c1]);
      bool buySweep  = (low[c2] < low[c1]);
      
      // Momentum Check (Candle 3 must have strong body, filtering dojis)
      double atrC3 = high[c3] - low[c3];
      double bodyC3 = MathAbs(open[c3] - close[c3]);
      bool strongMomentum = (atrC3 > 0) && (bodyC3 > atrC3 * 0.5); 
      
      // Rejection Direction & Range Penetration Check
      bool bearishConf = (close[c3] < open[c3]) && (close[c3] < high[c1]);
      bool bullishConf = (close[c3] > open[c3]) && (close[c3] > low[c1]);
      
      bool potentialSell = (sellSweep && bearishConf && strongMomentum);
      bool potentialBuy  = (buySweep && bullishConf && strongMomentum);
      
      if(!potentialSell && !potentialBuy) continue;
      
      //------------- 2. SCORING (MAX 3) -------------
      int score = 0;
         
      // Protocol 1: Institutional HTF Alignment (+1)
      int htfShift = iBarShift(_Symbol, InpHTFPeriod, time[c3]);
      if(htfShift >= 0)
        {
         double htfOpn = iOpen(_Symbol, InpHTFPeriod, htfShift);
         double htfCls = iClose(_Symbol, InpHTFPeriod, htfShift);
         
         if(potentialSell && htfCls < htfOpn) score++;
         if(potentialBuy  && htfCls > htfOpn) score++;
        }
        
      // Protocol 2: Advanced PD Array Filter (+1)
      int pdShift = iBarShift(_Symbol, InpMacroPeriod, time[c3]);
      if(pdShift >= 0)
        {
         double macroHigh = iHigh(_Symbol, InpMacroPeriod, pdShift + 1);
         double macroLow  = iLow(_Symbol, InpMacroPeriod, pdShift + 1);
         
         if(potentialSell && high[c2] >= macroHigh) score++;
         if(potentialBuy  && low[c2] <= macroLow)  score++;
        }
        
      // Protocol 3: Inside Bar Context - Accumulation Phase (+1)
      if(high[c1] <= high[pre] && low[c1] >= low[pre]) 
        {
         score++;
        }
        
      //------------- 3. SIGNAL GENERATION -------------
      if(score >= InpMinScore)
        {
         double offset = atrC3 * 1.5; 
         if(offset == 0) offset = Point() * 40;
         
         if(potentialSell && currentState != -1) // Opposite signal entry/exit
           {
            SellBuffer[i] = -1; // Specific EA value
            EntryBuffer[i] = close[c3];
            SweepHighBuffer[i] = high[c2];
            SweepLowBuffer[i] = low[c2];
            ScoreBuffer[i] = score;
            
            VisualSellBuffer[i] = high[c3] + offset; // Display logic
            
            currentState = -1; 
            StateBuffer[i] = currentState; 
            
            if(i == 1 && (InpEnableAlerts || InpEnablePush))
              {
               static datetime lastAlertSell = 0;
               if(time[i] != lastAlertSell)
                 {
                  string msg = "CRT PRO SELL on " + _Symbol + " (Score: " + IntegerToString(score) + ")";
                  if(InpEnableAlerts) Alert(msg);
                  if(InpEnablePush) SendNotification(msg);
                  lastAlertSell = time[i];
                 }
              }
           }
         else if(potentialBuy && currentState != 1) // Opposite signal entry/exit
           {
            BuyBuffer[i] = 1; // Specific EA value
            EntryBuffer[i] = close[c3];
            SweepHighBuffer[i] = high[c2];
            SweepLowBuffer[i] = low[c2];
            ScoreBuffer[i] = score;
            
            VisualBuyBuffer[i] = low[c3] - offset; // Display logic
            
            currentState = 1; 
            StateBuffer[i] = currentState; 
            
            if(i == 1 && (InpEnableAlerts || InpEnablePush))
              {
               static datetime lastAlertBuy = 0;
               if(time[i] != lastAlertBuy)
                 {
                  string msg = "CRT PRO BUY on " + _Symbol + " (Score: " + IntegerToString(score) + ")";
                  if(InpEnableAlerts) Alert(msg);
                  if(InpEnablePush) SendNotification(msg);
                  lastAlertBuy = time[i];
                 }
              }
           }
        }
        
      StateBuffer[i] = currentState;
     }
     
   return(rates_total);
  }
//+------------------------------------------------------------------+
