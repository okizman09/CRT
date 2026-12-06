//+------------------------------------------------------------------+
//|                                                CRT_Inputs.mqh    |
//|  Strategy inputs shared by the EA and the indicator so both      |
//|  always run identical settings.                                  |
//+------------------------------------------------------------------+
#ifndef CRT_INPUTS_MQH
#define CRT_INPUTS_MQH

#include <CRT/CRT_Engine.mqh>

input group "=== Timeframes (entry TF = the chart TF) ==="
input ENUM_TIMEFRAMES InpRangeTF   = PERIOD_H4;  // CRT range TF (candles 1-3). Pairs: D1>H1, H4>M15, H1>M5
input ENUM_TIMEFRAMES InpCurveTF   = PERIOD_D1;  // Premium/discount range TF
input ENUM_TIMEFRAMES InpZoneTF    = PERIOD_D1;  // Support/resistance zone TF
input ENUM_TIMEFRAMES InpTrendTF   = PERIOD_D1;  // Trend TF (price vs EMA)
input int    InpATRPeriod          = 14;         // ATR period (all timeframes)

input group "=== Candle 1 / 2 geometry ==="
input double InpMinRangeATR        = 0.6;        // Candle-1 range >= x * ATR(range TF)
input double InpMaxRangeATR        = 3.0;        // Candle-1 range <= x * ATR(range TF)
input bool   InpOneSided           = true;       // Candle 2 must sweep only one side

input group "=== Curve location (Lebin) ==="
input bool   InpRequireCurve       = true;       // Hard gate: buy in discount, sell in premium
input int    InpCurveBars          = 30;         // Completed curve-TF bars for the range
input double InpEqBand             = 0.10;       // No-trade band around 50% (0.10 = 40..60%)

input group "=== HTF zones (Nekritin) ==="
input bool   InpRequireZone        = true;       // Hard gate: sweep must tag a zone
input int    InpZoneLookback       = 120;        // Zone-TF bars scanned for swings
input int    InpSwingStrength      = 3;          // Bars each side for a swing point
input int    InpMinTouches         = 2;          // Swing points needed to form a zone
input double InpZoneTolATR         = 0.5;        // Max cluster width (x ATR zone TF)
input double InpZonePadATR         = 0.15;       // Padding each side (x ATR zone TF)
input double InpZonePenATR         = 0.5;        // Allowed sweep depth past the zone

input group "=== Score (Sham: stack protocols) ==="
input int    InpMinScore           = 2;          // Min points (max 6) on top of the hard gates
input int    InpRoomBars           = 20;         // Sweep must be an extreme of N range-TF bars
input double InpBulkyATR           = 1.0;        // Candle 1 "bulky" if range >= x ATR
input int    InpTrendEMA           = 50;         // Trend EMA period
input bool   InpUseTiming          = true;       // Timing point (unverified, test on/off)
input string InpFormHours          = "17,21,5";  // Candle-1 open hours (New York time)
input string InpPurgeHours         = "1,3,5,9,11"; // Sweep-extreme hours (New York time)
input int    InpServerToNY         = -7;         // NY hour = server hour + this (NY-close brokers: -7)

input group "=== LTF catalyst (Nekritin) ==="
input bool   InpUseKangaroo        = true;       // Kangaroo tail
input bool   InpUseBigShadow       = true;       // Big shadow
input double InpCatMinATR          = 0.8;        // Catalyst range >= x ATR(entry TF)
input double InpCatProximity       = 0.25;       // Catalyst must print in outer 25% of candle-1 range

input group "=== Trade plan ==="
input double InpEntryBufATR        = 0.05;       // Stop-entry buffer beyond catalyst (x ATR entry TF)
input double InpSLBufATR           = 0.15;       // Stop buffer beyond sweep extreme (x ATR entry TF)
input ENUM_CRT_TP_MODE InpTPMode   = CRT_TP_FIXED_R; // Target mode
input double InpFixedRR            = 3.0;        // Fixed R target (try 3 and 5)
input double InpMinRR              = 3.0;        // Skip trade if RR below this

void CRT_LoadConfig(SCRTConfig &c)
  {
   c.range_tf=InpRangeTF;
   c.curve_tf=InpCurveTF;
   c.zone_tf=InpZoneTF;
   c.trend_tf=InpTrendTF;
   c.atr_period=InpATRPeriod;
   c.min_range_atr=InpMinRangeATR;
   c.max_range_atr=InpMaxRangeATR;
   c.one_sided=InpOneSided;
   c.require_curve=InpRequireCurve;
   c.curve_bars=InpCurveBars;
   c.eq_band=InpEqBand;
   c.require_zone=InpRequireZone;
   c.zone_lookback=InpZoneLookback;
   c.swing_strength=InpSwingStrength;
   c.min_touches=InpMinTouches;
   c.zone_tol_atr=InpZoneTolATR;
   c.zone_pad_atr=InpZonePadATR;
   c.zone_pen_atr=InpZonePenATR;
   c.min_score=InpMinScore;
   c.room_bars=InpRoomBars;
   c.bulky_atr=InpBulkyATR;
   c.trend_ema=InpTrendEMA;
   c.use_timing=InpUseTiming;
   c.use_kangaroo=InpUseKangaroo;
   c.use_bigshadow=InpUseBigShadow;
   c.cat_min_atr=InpCatMinATR;
   c.cat_proximity=InpCatProximity;
   c.entry_buf_atr=InpEntryBufATR;
   c.sl_buf_atr=InpSLBufATR;
   c.tp_mode=InpTPMode;
   c.fixed_rr=InpFixedRR;
   c.min_rr=InpMinRR;
  }

#endif
