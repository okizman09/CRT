//+------------------------------------------------------------------+
//|                                           TrendScore_Pro.mq5     |
//|                                        Copyright 2026, Okizman   |
//|                                                                  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Okizman"
#property link      ""
#property version   "1.00"
#property indicator_separate_window
#property indicator_buffers 5
#property indicator_plots   1

#property indicator_label1  "Trend Score"
#property indicator_type1   DRAW_HISTOGRAM
#property indicator_color1  clrDodgerBlue
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2

//--- Input parameters
input int InpRSIPeriod   = 14; // RSI Period
input int InpADXPeriod   = 14; // ADX Period
input int InpATRPeriod   = 14; // ATR Period
input int InpSlopePeriod = 50; // Linear Regression Period

//--- Indicator buffers
double ScoreBuffer[];     // Buffer 0: Trend Score
double DirectionBuffer[]; // Buffer 1: Trend Direction (1, -1, 0)
double ADXBuffer[];       // Buffer 2: ADX Value
double RSIBuffer[];       // Buffer 3: RSI Value
double ATRBuffer[];       // Buffer 4: ATR Value

int rsi_handle;
int adx_handle;
int atr_handle;

double rsi_val[];
double adx_val[];
double pdi_val[];
double mdi_val[];
double atr_val[];

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
  {
   SetIndexBuffer(0, ScoreBuffer, INDICATOR_DATA);
   SetIndexBuffer(1, DirectionBuffer, INDICATOR_DATA);
   SetIndexBuffer(2, ADXBuffer, INDICATOR_DATA);
   SetIndexBuffer(3, RSIBuffer, INDICATOR_DATA);
   SetIndexBuffer(4, ATRBuffer, INDICATOR_DATA);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_NONE);
   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_NONE);
   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_NONE);
   PlotIndexSetInteger(4, PLOT_DRAW_TYPE, DRAW_NONE);

   PlotIndexSetString(0, PLOT_LABEL, "Trend Score");
   PlotIndexSetString(1, PLOT_LABEL, "Direction");
   PlotIndexSetString(2, PLOT_LABEL, "ADX");
   PlotIndexSetString(3, PLOT_LABEL, "RSI");
   PlotIndexSetString(4, PLOT_LABEL, "ATR");

   rsi_handle = iRSI(_Symbol, PERIOD_CURRENT, InpRSIPeriod, PRICE_CLOSE);
   adx_handle = iADX(_Symbol, PERIOD_CURRENT, InpADXPeriod);
   atr_handle = iATR(_Symbol, PERIOD_CURRENT, InpATRPeriod);

   if(rsi_handle == INVALID_HANDLE || adx_handle == INVALID_HANDLE || atr_handle == INVALID_HANDLE)
     {
      Print("Error initializing indicator handles.");
      return(INIT_FAILED);
     }

   ArrayInitialize(ScoreBuffer, 0.0);
   ArrayInitialize(DirectionBuffer, 0.0);
   ArrayInitialize(ADXBuffer, 0.0);
   ArrayInitialize(RSIBuffer, 0.0);
   ArrayInitialize(ATRBuffer, 0.0);

   Print("Trend Score Pro Initialized.");
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Linear Regression Slope Calculation                              |
//+------------------------------------------------------------------+
double CalculateSlope(int period, int shift, const double &close[])
  {
   double sum_x = 0;
   double sum_y = 0;
   double sum_xy = 0;
   double sum_x2 = 0;
   
   for(int i = 0; i < period; i++)
     {
      // x = 1 for oldest, x = period for newest (shift)
      double x = period - i; 
      double y = close[shift + i]; // close[shift] is newest, close[shift + period - 1] is oldest
      sum_x += x;
      sum_y += y;
      sum_xy += (x * y);
      sum_x2 += (x * x);
     }
   
   double n = (double)period;
   double denominator = (n * sum_x2 - sum_x * sum_x);
   if(denominator == 0) return 0;
   
   return (n * sum_xy - sum_x * sum_y) / denominator;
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
   ArraySetAsSeries(close, true);
   
   ArraySetAsSeries(ScoreBuffer, true);
   ArraySetAsSeries(DirectionBuffer, true);
   ArraySetAsSeries(ADXBuffer, true);
   ArraySetAsSeries(RSIBuffer, true);
   ArraySetAsSeries(ATRBuffer, true);

   int max_period = MathMax(InpSlopePeriod, MathMax(InpRSIPeriod, MathMax(InpADXPeriod, InpATRPeriod)));
   if(rates_total < max_period + 10) return 0;

   int limit = rates_total - prev_calculated;
   if(limit > 1) limit = rates_total - max_period - 1;
   if(limit <= 0) limit = 1;

   int to_copy = limit + 2; // +1 to ensure previous value access for ATR
   
   if(CopyBuffer(rsi_handle, 0, 0, to_copy, rsi_val) <= 0) return 0;
   if(CopyBuffer(adx_handle, 0, 0, to_copy, adx_val) <= 0) return 0;
   if(CopyBuffer(adx_handle, 1, 0, to_copy, pdi_val) <= 0) return 0;
   if(CopyBuffer(adx_handle, 2, 0, to_copy, mdi_val) <= 0) return 0;
   if(CopyBuffer(atr_handle, 0, 0, to_copy, atr_val) <= 0) return 0;

   ArraySetAsSeries(rsi_val, true);
   ArraySetAsSeries(adx_val, true);
   ArraySetAsSeries(pdi_val, true);
   ArraySetAsSeries(mdi_val, true);
   ArraySetAsSeries(atr_val, true);

   for(int i = limit; i >= 0; i--)
     {
      if(i + InpSlopePeriod >= rates_total) continue;
      if(i + 1 >= ArraySize(atr_val)) continue; // Need previous ATR
      
      int score = 0;
      
      // 1. Linear Regression Slope
      double slope = CalculateSlope(InpSlopePeriod, i, close);
      if(slope > 0) score += 2;
      else if(slope < 0) score -= 2;
      
      // 2. RSI Momentum
      if(rsi_val[i] > 55) score += 1;
      else if(rsi_val[i] < 45) score -= 1;
      
      // 3. ADX Trend Strength & Direction
      if(adx_val[i] > 25)
        {
         if(pdi_val[i] > mdi_val[i]) score += 1;
         else if(mdi_val[i] > pdi_val[i]) score -= 1;
        }
      
      // 4. ATR Volatility Expansion
      // Expand existing score logic: +1 if amplifying trend
      if(atr_val[i] > atr_val[i+1])
        {
         if(score > 0) score += 1;
         else if(score < 0) score -= 1;
        }
        
      // Ensure bounds
      if(score > 5) score = 5;
      if(score < -5) score = -5;

      ScoreBuffer[i] = score;
      
      if(score >= 3) DirectionBuffer[i] = 1;
      else if(score <= -3) DirectionBuffer[i] = -1;
      else DirectionBuffer[i] = 0;
      
      // Paint Histogram based on Direction
      if(DirectionBuffer[i] == 1) PlotIndexSetInteger(0, PLOT_LINE_COLOR, 0, clrLimeGreen);
      else if(DirectionBuffer[i] == -1) PlotIndexSetInteger(0, PLOT_LINE_COLOR, 0, clrRed);
      else PlotIndexSetInteger(0, PLOT_LINE_COLOR, 0, clrDarkGray);
      
      ADXBuffer[i] = adx_val[i];
      RSIBuffer[i] = rsi_val[i];
      ATRBuffer[i] = atr_val[i];
     }

   return(rates_total);
  }
//+------------------------------------------------------------------+
