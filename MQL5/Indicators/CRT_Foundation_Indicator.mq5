//+------------------------------------------------------------------+
//|                                    CRT_Foundation_Indicator.mq5  |
//|  Draws what the EA sees: candle-1 range, swept side, HTF zone,   |
//|  catalyst arrow and entry/SL/TP levels. Uses the SAME engine.    |
//|  Attach to the ENTRY timeframe chart (e.g. M15 with H4 range).   |
//+------------------------------------------------------------------+
#property copyright "CRT Foundation"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 2
#property indicator_plots   2

#property indicator_label1  "CRT buy catalyst"
#property indicator_type1   DRAW_ARROW
#property indicator_color1  clrLime
#property indicator_width1  2

#property indicator_label2  "CRT sell catalyst"
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrRed
#property indicator_width2  2

#include <CRT/CRT_Inputs.mqh>

input group "=== Display ==="
input int   InpHistoryRangeBars = 40;    // Range-TF candles of history to analyse
input bool  InpDrawBoxes        = true;  // Candle-1 range box
input bool  InpDrawZones        = true;  // HTF zone box
input bool  InpDrawLevels       = true;  // Entry / SL / TP lines at the catalyst

#define PFX "CRTF_"

CCRTEngine g_engine;
SCRTConfig g_cfg;

double BuyArrow[];
double SellArrow[];

//+------------------------------------------------------------------+
void DeleteSetupObjects(const datetime t3)
  {
   string k=PFX+IntegerToString((long)t3);
   ObjectDelete(0,k+"_box");
   ObjectDelete(0,k+"_lbl");
   ObjectDelete(0,k+"_zone");
   ObjectDelete(0,k+"_en");
   ObjectDelete(0,k+"_sl");
   ObjectDelete(0,k+"_tp");
  }

void DrawRect(const string name,const datetime t1,const double p1,const datetime t2,const double p2,
              const color clr,const ENUM_LINE_STYLE style)
  {
   ObjectDelete(0,name);
   if(!ObjectCreate(0,name,OBJ_RECTANGLE,0,t1,p1,t2,p2)) return;
   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,name,OBJPROP_STYLE,style);
   ObjectSetInteger(0,name,OBJPROP_FILL,false);
   ObjectSetInteger(0,name,OBJPROP_BACK,true);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
  }

void DrawLine(const string name,const datetime t1,const datetime t2,const double price,const color clr)
  {
   ObjectDelete(0,name);
   if(!ObjectCreate(0,name,OBJ_TREND,0,t1,price,t2,price)) return;
   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,name,OBJPROP_RAY_RIGHT,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
  }

//--- analyse one range-TF candle-3 window and draw it
void Pass(const int k)
  {
   SCRTSetup s;
   g_engine.BuildSetup(k,s);
   if(s.t3==0) return;
   DeleteSetupObjects(s.t3);

   int psec=PeriodSeconds(g_cfg.range_tf);
   int s_start=iBarShift(_Symbol,_Period,s.t3,false);
   int s_end=iBarShift(_Symbol,_Period,s.t3+psec-1,false);
   if(s_start<0) return;
   if(s_end<0) s_end=0;
   int total=Bars(_Symbol,_Period);
   for(int sh=s_end;sh<=s_start && sh<total;sh++)
     {
      BuyArrow[sh]=EMPTY_VALUE;
      SellArrow[sh]=EMPTY_VALUE;
     }
   if(!s.valid) return;

   string key=PFX+IntegerToString((long)s.t3);
   color  clr=(s.dir>0)?clrSeaGreen:clrTomato;
   if(InpDrawBoxes)
     {
      DrawRect(key+"_box",s.t1,s.h1,s.t3+psec,s.l1,clr,STYLE_SOLID);
      string name=key+"_lbl";
      ObjectDelete(0,name);
      if(ObjectCreate(0,name,OBJ_TEXT,0,s.t1,s.h1))
        {
         ObjectSetString(0,name,OBJPROP_TEXT,(s.dir>0?"CRT BUY ":"CRT SELL ")+IntegerToString(s.score)+" "+s.score_txt);
         ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
         ObjectSetInteger(0,name,OBJPROP_FONTSIZE,8);
         ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
        }
     }
   if(InpDrawZones && s.zone_touches>0)
      DrawRect(key+"_zone",s.t1,s.zone_upper,s.t3+psec,s.zone_lower,clrGoldenrod,STYLE_DOT);

   //--- first catalyst inside candle 3 (bar must be closed, so shift >= 1)
   int from=MathMax(s_end,1);
   for(int sh=s_start;sh>=from;sh--)
     {
      datetime bt=iTime(_Symbol,_Period,sh);
      if(bt<s.t3) continue;
      SCRTCatalyst c;
      if(!g_engine.CheckCatalyst(s,sh,c)) continue;
      double off=(c.bar_high-c.bar_low)*0.5;
      if(s.dir>0) BuyArrow[sh]=c.bar_low-off;
      else        SellArrow[sh]=c.bar_high+off;
      if(InpDrawLevels)
        {
         datetime tend=s.t3+psec;
         DrawLine(key+"_en",c.bar_time,tend,c.entry,clrDodgerBlue);
         DrawLine(key+"_sl",c.bar_time,tend,c.sl,clrRed);
         DrawLine(key+"_tp",c.bar_time,tend,c.tp,clrLime);
        }
      break;
     }
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   CRT_LoadConfig(g_cfg);
   if(!g_engine.Init(g_cfg,_Period,InpFormHours,InpPurgeHours,InpServerToNY))
     {
      Print("CRT indicator: range TF must be higher than the chart (entry) TF.");
      return(INIT_FAILED);
     }
   SetIndexBuffer(0,BuyArrow,INDICATOR_DATA);
   SetIndexBuffer(1,SellArrow,INDICATOR_DATA);
   ArraySetAsSeries(BuyArrow,true);
   ArraySetAsSeries(SellArrow,true);
   PlotIndexSetInteger(0,PLOT_ARROW,233);
   PlotIndexSetInteger(1,PLOT_ARROW,234);
   PlotIndexSetDouble(0,PLOT_EMPTY_VALUE,EMPTY_VALUE);
   PlotIndexSetDouble(1,PLOT_EMPTY_VALUE,EMPTY_VALUE);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(0,PFX);
  }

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
   static datetime last_bar=0;
   if(rates_total<50) return(0);
   datetime cur=iTime(_Symbol,_Period,0);

   if(prev_calculated==0)
     {
      ArrayInitialize(BuyArrow,EMPTY_VALUE);
      ArrayInitialize(SellArrow,EMPTY_VALUE);
      ObjectsDeleteAll(0,PFX);
      for(int k=InpHistoryRangeBars;k>=0;k--)
         Pass(k);
      last_bar=cur;
      return(rates_total);
     }

   if(cur!=last_bar)
     {
      last_bar=cur;
      Pass(1); // finalise the window that just ended
      Pass(0); // live candle 3
     }
   return(rates_total);
  }
