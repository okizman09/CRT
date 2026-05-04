//+------------------------------------------------------------------+
//|                                                CIE_Indicator.mq5 |
//|                                        Copyright 2026, Okizman |
//|                                                                  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Okizman"
#property link      ""
#property version   "1.01"
#property indicator_chart_window
#property indicator_buffers 3
#property indicator_plots   2

//--- plot BuySignal
#property indicator_label1  "CRT Buy (Score)"
#property indicator_type1   DRAW_ARROW
#property indicator_color1  clrLime
#property indicator_style1  STYLE_SOLID
#property indicator_width1  3

//--- plot SellSignal
#property indicator_label2  "CRT Sell (Score)"
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrRed
#property indicator_style2  STYLE_SOLID
#property indicator_width2  3

//--- Enumerations
enum ENUM_TRADING_STYLE
  {
   STYLE_INTRADAY = 0, // Intraday (Strict Session Times)
   STYLE_SWING = 1     // Swing (Macro PD Arrays / HTF Bias)
  };

//--- Input parameters
input ENUM_TRADING_STYLE InpTradingStyle = STYLE_INTRADAY;  // Trading Style
input string   InpSessionStart = "07:00";       // Intraday Session Start (EST overlap)
input string   InpSessionEnd   = "11:00";       // Intraday Session End
input ENUM_TIMEFRAMES InpHTFPeriod = PERIOD_H4; // HTF Period (H4 for 15M, D1 for H1)
input int      InpMinScore     = 3;             // Minimum Score (Max 5, 3+ recommended)
input bool     InpEnableAlerts = true;          // Enable Pop-up Alerts
input bool     InpEnablePush   = true;          // Enable Push Notifications

//--- Indicator buffers
double         BuyBuffer[];
double         SellBuffer[];
double         StateBuffer[];

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
  {
//--- indicator buffers mapping
   SetIndexBuffer(0, BuyBuffer, INDICATOR_DATA);
   SetIndexBuffer(1, SellBuffer, INDICATOR_DATA);
   SetIndexBuffer(2, StateBuffer, INDICATOR_CALCULATIONS);
   
   PlotIndexSetInteger(0, PLOT_ARROW, 233); // Up Arrow
   PlotIndexSetInteger(1, PLOT_ARROW, 234); // Down Arrow
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   ArrayInitialize(BuyBuffer, EMPTY_VALUE);
   ArrayInitialize(SellBuffer, EMPTY_VALUE);
   ArrayInitialize(StateBuffer, 0.0);

   Print("CIE Strict EA Engine Initialized.");
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Helper to check if a specific time is within session string      |
//+------------------------------------------------------------------+
bool IsInSession(datetime time, string startStr, string endStr)
  {
   MqlDateTime dt;
   TimeToStruct(time, dt);
   
   string dtStr = StringFormat("%02d:%02d", dt.hour, dt.min);
   if(startStr < endStr)
      return (dtStr >= startStr && dtStr <= endStr);
   else
      return (dtStr >= startStr || dtStr <= endStr); // Over-night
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
//--- set arrays as series
   ArraySetAsSeries(time, true);
   ArraySetAsSeries(open, true);
   ArraySetAsSeries(high, true);
   ArraySetAsSeries(low, true);
   ArraySetAsSeries(close, true);
   
   ArraySetAsSeries(BuyBuffer, true);
   ArraySetAsSeries(SellBuffer, true);
   ArraySetAsSeries(StateBuffer, true);

   if(rates_total < 50) return 0;

   //--- Determine calculation range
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
      
      BuyBuffer[i] = EMPTY_VALUE;
      SellBuffer[i] = EMPTY_VALUE;
      
      int currentState = (i + 1 < rates_total) ? (int)StateBuffer[i+1] : 0;
      StateBuffer[i] = currentState; // Propagate state immediately so 'continue' doesn't break the chain
      
      int c3 = i;     // Candle 3: Confirmation
      int c2 = i + 1; // Candle 2: Sweep
      int c1 = i + 2; // Candle 1: Range Reference
      int pre = i + 3;// Preceding context bar
      
      //------------- 1. CORE CRT STRUCTURE WITH MOMENTUM CHECK -------------
      
      // Sweep check
      bool sellSweep = (high[c2] > high[c1]);
      bool buySweep  = (low[c2] < low[c1]);
      
      // Momentum Base Check (Candle 3 must have strong body, filtering dojis/weak closes)
      double atrC3 = high[c3] - low[c3];
      double bodyC3 = MathAbs(open[c3] - close[c3]);
      bool strongMomentum = (atrC3 > 0) && (bodyC3 > atrC3 * 0.5); // Body must be > 50% of the candle range
      
      // Rejection Direction Check & Range Penetration Check
      // For Sell: Closes bearish AND closes back below C1's high (a true rejection).
      bool bearishConf = (close[c3] < open[c3]) && (close[c3] < high[c1]);
      // For Buy: Closes bullish AND closes back above C1's low.
      bool bullishConf = (close[c3] > open[c3]) && (close[c3] > low[c1]);
      
      bool potentialSell = (sellSweep && bearishConf && strongMomentum);
      bool potentialBuy  = (buySweep && bullishConf && strongMomentum);
      
      if(!potentialSell && !potentialBuy) continue;
      
      
      //------------- 2. STRICT PROTOCOL SCORING (MAX 5) -------------
      int score = 0;
      
      // A & B: Time Based Elements (Weight shifts based on trading style)
      if(InpTradingStyle == STYLE_INTRADAY)
        {
         // Protocol A: Confirmation Formed within strict session
         if(IsInSession(time[c3], InpSessionStart, InpSessionEnd)) score++;
         
         // Protocol B: CRT structure & sweep formed within session (Timing Purge Alignment)
         if(IsInSession(time[c1], InpSessionStart, InpSessionEnd) && 
            IsInSession(time[c2], InpSessionStart, InpSessionEnd)) score++;
        }
      else // STYLE_SWING
        {
         // Swing trading does not rely on intraday sessions.
         // Pass time checks automatically to focus strictly on macro HTF alignment.
         score += 2; 
        }
         
      // Protocol C: Institutional HTF Alignment (+1)
      int htfShift = iBarShift(_Symbol, InpHTFPeriod, time[c3]);
      if(htfShift >= 0)
        {
         double htfOpn = iOpen(_Symbol, InpHTFPeriod, htfShift);
         double htfCls = iClose(_Symbol, InpHTFPeriod, htfShift);
         
         if(potentialSell && htfCls < htfOpn) score++;
         if(potentialBuy  && htfCls > htfOpn) score++;
        }
        
      // Protocol D: Advanced PD Array Filter (+1) -> Liquidity Trap
      // If Sweep hits Previous Day High (Intraday) or Previous Weekly High (Swing)
      ENUM_TIMEFRAMES pdTf = (InpTradingStyle == STYLE_INTRADAY) ? PERIOD_D1 : PERIOD_W1;
      int pdShift = iBarShift(_Symbol, pdTf, time[c3]);
      if(pdShift >= 0)
        {
         double macroHigh = iHigh(_Symbol, pdTf, pdShift + 1);
         double macroLow  = iLow(_Symbol, pdTf, pdShift + 1);
         
         if(potentialSell && high[c2] >= macroHigh) score++;
         if(potentialBuy  && low[c2] <= macroLow)  score++;
        }
        
      // Protocol E: Inside Bar Context - Accumulation Phase (+1)
      if(high[c1] <= high[pre] && low[c1] >= low[pre]) 
        {
         score++;
        }
        
      //------------- 3. FINAL EA OUTPUT SIGNAL -------------
      if(score >= InpMinScore)
        {
         double offset = atrC3 * 1.5; // Increased visual clearance
         if(offset == 0) offset = Point() * 40;
         
         if(potentialSell && currentState != -1) // Opposite signal entry/exit
           {
            SellBuffer[i] = high[c3] + offset; 
            currentState = -1; // Set state to SELL
            StateBuffer[i] = currentState; // Update overridden state
             if(i == 1 && (InpEnableAlerts || InpEnablePush))
               {
                static datetime lastAlertSell = 0;
                if(time[i] != lastAlertSell)
                  {
                   string msg = "CIE SELL Signal on " + _Symbol + " (Score: " + IntegerToString(score) + ")";
                   if(InpEnableAlerts) Alert(msg);
                   if(InpEnablePush) SendNotification(msg);
                   lastAlertSell = time[i];
                  }
               }
           }
         else if(potentialBuy && currentState != 1) // Opposite signal entry/exit
           {
            BuyBuffer[i] = low[c3] - offset;
            currentState = 1; // Set state to BUY
            StateBuffer[i] = currentState; // Update overridden state
             if(i == 1 && (InpEnableAlerts || InpEnablePush))
               {
                static datetime lastAlertBuy = 0;
                if(time[i] != lastAlertBuy)
                  {
                   string msg = "CIE BUY Signal on " + _Symbol + " (Score: " + IntegerToString(score) + ")";
                   if(InpEnableAlerts) Alert(msg);
                   if(InpEnablePush) SendNotification(msg);
                   lastAlertBuy = time[i];
                  }
               }
           }
        }
        
      StateBuffer[i] = currentState; // Carry state forward to next bar
     }
     
   return(rates_total);
  }
//+------------------------------------------------------------------+
