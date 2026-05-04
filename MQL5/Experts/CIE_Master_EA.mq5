//+------------------------------------------------------------------+
//|                                           CIE_Master_EA.mq5      |
//|                                        Copyright 2026, Okizman   |
//|                                                                  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Okizman"
#property link      ""
#property version   "1.00"

#include <TradeManager.mqh>
#include <RiskManager.mqh>
#include <Utils.mqh>

//--- Input Parameters
input double InpRiskPercent      = 1.0;   // Risk per trade (%)
input int    InpCooldownCandles  = 10;    // Cooldown after trade (candles)
input double InpMinRR            = 1.5;   // Minimum Risk/Reward Ratio
input double InpATRBufferMulti   = 1.0;   // ATR Multiplier for Stop Loss padding
input ulong  InpMagicNumber      = 88888; // EA Magic Number

//--- Indicator Handles
int crt_handle;
int liq_handle;
int trend_handle;
int atr_handle;

//--- Global Variables
datetime last_trade_time = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   crt_handle = iCustom(_Symbol, PERIOD_CURRENT, "CIE_CRT_Pro");
   liq_handle = iCustom(_Symbol, PERIOD_CURRENT, "Liquidity_Zones_Pro");
   trend_handle = iCustom(_Symbol, PERIOD_CURRENT, "TrendScore_Pro");
   atr_handle = iATR(_Symbol, PERIOD_CURRENT, 14);
   
   if(crt_handle == INVALID_HANDLE || liq_handle == INVALID_HANDLE || trend_handle == INVALID_HANDLE || atr_handle == INVALID_HANDLE)
     {
      Print("Error loading indicator handles. Make sure they are compiled in MQL5\\Indicators.");
      return(INIT_FAILED);
     }
     
   Print("CIE Master EA Initialized successfully.");
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   IndicatorRelease(crt_handle);
   IndicatorRelease(liq_handle);
   IndicatorRelease(trend_handle);
   IndicatorRelease(atr_handle);
  }

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   // Execute only on bar open
   static datetime last_bar = 0;
   datetime current_bar = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(current_bar == last_bar) return;
   
   // Ensure last_bar is updated so we only evaluate once per bar
   // Done at the end or upon early exit
   
   // One trade at a time
   if(CountOpenPositions(InpMagicNumber) > 0) 
     {
      last_bar = current_bar;
      return;
     }
   
   // Cooldown check
   if(IsCooldownActive(last_trade_time, InpCooldownCandles, PERIOD_CURRENT)) 
     {
      last_bar = current_bar;
      return;
     }
   
   // We read values from shift 1 (last closed candle)
   int shift = 1;
   
   // CRT Pro Buffers
   double crt_buy  = GetBufferValue(crt_handle, 0, shift);
   double crt_sell = GetBufferValue(crt_handle, 1, shift);
   
   // Trend Score Buffers
   double trend_score = GetBufferValue(trend_handle, 0, shift);
   
   // Liquidity Zones Buffers (Sweep happens on c2, which is shift + 1)
   double liq_sweep   = GetBufferValue(liq_handle, 2, shift + 1); // 1 = buy sweep, -1 = sell sweep
   double target_zone = GetBufferValue(liq_handle, 4, shift); // Nearest opposite target
   
   // ATR for padding
   double current_atr = GetBufferValue(atr_handle, 0, shift);
   if(current_atr == EMPTY_VALUE || current_atr <= 0) 
     {
      last_bar = current_bar;
      return;
     }
   
   //----------------------------------------------------------------
   // ENTRY CONDITIONS
   //----------------------------------------------------------------
   bool isBuySignal  = (crt_buy == 1.0 && trend_score >= 3 && liq_sweep == 1.0);
   bool isSellSignal = (crt_sell == -1.0 && trend_score <= -3 && liq_sweep == -1.0);
   
   // Debug Logging for missed signals
   if (crt_buy == 1.0 && !isBuySignal) {
      PrintFormat("CRT Buy Signal Ignored. Trend: %.1f (Need >= 3), LiqSweep: %.1f (Need 1.0)", trend_score, liq_sweep);
   }
   if (crt_sell == -1.0 && !isSellSignal) {
      PrintFormat("CRT Sell Signal Ignored. Trend: %.1f (Need <= -3), LiqSweep: %.1f (Need -1.0)", trend_score, liq_sweep);
   }
   
   //----------------------------------------------------------------
   // BUY EXECUTION
   //----------------------------------------------------------------
   if(isBuySignal)
     {
      double sweep_low = GetBufferValue(crt_handle, 4, shift);
      if(sweep_low == EMPTY_VALUE) sweep_low = iLow(_Symbol, PERIOD_CURRENT, shift); // Fallback
      
      double entry_price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      
      // Stop Loss calculation
      double sl = sweep_low - (current_atr * InpATRBufferMulti);
      double sl_dist_points = (entry_price - sl) / Point();
      
      // Take Profit calculation (Hybrid)
      double rr_tp_price = entry_price + (entry_price - sl) * 2.0; // Standard 1:2 RR
      double structure_tp = (target_zone != EMPTY_VALUE) ? target_zone : 0.0;
      
      double final_tp = rr_tp_price;
      if(structure_tp > entry_price) final_tp = MathMax(structure_tp, rr_tp_price); // Max for Buy
      
      // Check RR filter
      double tp_dist_points = (final_tp - entry_price) / Point();
      double rr = tp_dist_points / sl_dist_points;
      
      if(rr >= InpMinRR)
        {
         double lot = CalculateLotSize(InpRiskPercent, sl_dist_points);
         if(lot > 0)
           {
            if(ExecuteTrade(ORDER_TYPE_BUY, lot, entry_price, sl, final_tp, "CIE MASTER BUY", InpMagicNumber))
              {
               PrintFormat("BUY Executed: Lot %.2f, Entry %.5f, SL %.5f, TP %.5f (RR: %.2f)", lot, entry_price, sl, final_tp, rr);
               last_trade_time = TimeCurrent();
              }
            else
              {
               Print("BUY Trade Failed. Error: ", GetLastError());
              }
           }
         else
           {
            Print("BUY Trade Failed. Invalid Lot Size: ", lot);
           }
        }
      else
        {
         PrintFormat("BUY Trade Ignored. RR Filter: %.2f < Min %.2f", rr, InpMinRR);
        }
     }
     
   //----------------------------------------------------------------
   // SELL EXECUTION
   //----------------------------------------------------------------
   else if(isSellSignal)
     {
      double sweep_high = GetBufferValue(crt_handle, 3, shift);
      if(sweep_high == EMPTY_VALUE) sweep_high = iHigh(_Symbol, PERIOD_CURRENT, shift); // Fallback
      
      double entry_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      
      // Stop Loss calculation
      double sl = sweep_high + (current_atr * InpATRBufferMulti);
      double sl_dist_points = (sl - entry_price) / Point();
      
      // Take Profit calculation (Hybrid)
      double rr_tp_price = entry_price - (sl - entry_price) * 2.0; // Standard 1:2 RR
      double structure_tp = (target_zone != EMPTY_VALUE) ? target_zone : 0.0;
      
      double final_tp = rr_tp_price;
      if(structure_tp > 0.0 && structure_tp < entry_price) final_tp = MathMin(structure_tp, rr_tp_price); // Min for Sell
      
      // Check RR filter
      double tp_dist_points = (entry_price - final_tp) / Point();
      double rr = tp_dist_points / sl_dist_points;
      
      if(rr >= InpMinRR)
        {
         double lot = CalculateLotSize(InpRiskPercent, sl_dist_points);
         if(lot > 0)
           {
            if(ExecuteTrade(ORDER_TYPE_SELL, lot, entry_price, sl, final_tp, "CIE MASTER SELL", InpMagicNumber))
              {
               PrintFormat("SELL Executed: Lot %.2f, Entry %.5f, SL %.5f, TP %.5f (RR: %.2f)", lot, entry_price, sl, final_tp, rr);
               last_trade_time = TimeCurrent();
              }
            else
              {
               Print("SELL Trade Failed. Error: ", GetLastError());
              }
           }
         else
           {
            Print("SELL Trade Failed. Invalid Lot Size: ", lot);
           }
        }
      else
        {
         PrintFormat("SELL Trade Ignored. RR Filter: %.2f < Min %.2f", rr, InpMinRR);
        }
     }
     
   // Ensure last_bar is updated
   last_bar = current_bar;
  }
//+------------------------------------------------------------------+
