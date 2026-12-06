# CRT Foundation: logic specification

Entry timeframe = the chart you attach to (default M15). Range timeframe = `InpRangeTF` (default H4).
Pairs from Sham's thread: D1>H1, H4>M15, H1>M5.

All rules live in `Include/CRT/CRT_Engine.mqh`. The EA and the indicator both call it, so the chart shows exactly what the tester trades.

## Candle roles (range TF)

- Candle 1: closed bar, the "range" (high h1, low l1).
- Candle 2: closed bar, the sweep (h2, l2, close c2).
- Candle 3: the live bar. Trades happen during candle 3 only, after candle 2 has closed.

Only closed bars are ever read. The old indicator compared against the final close of a still-forming H4 candle, which does not happen here.

## Stage 1: CRT geometry (hard gate)

Buy CRT: `l2 < l1`, `l1 <= c2 <= h1`, and (if one-sided) `h2 <= h1`.
Sell CRT: mirror image. If both sides were swept (outside bar), the setup is rejected.

Candle 1 range must be between `InpMinRangeATR` and `InpMaxRangeATR` times ATR(range TF).

## Stage 2: location (Lebin, hard gates)

- **Curve:** high/low of the last `InpCurveBars` completed bars on `InpCurveTF`. The position of the sweep extreme in that range must be below `0.5 - InpEqBand` for buys (discount) or above `0.5 + InpEqBand` for sells (premium). The middle band is a no-trade zone.
- **Zone (Nekritin):** swing highs and lows on `InpZoneTF` (fractal strength `InpSwingStrength`) are clustered. A cluster with at least `InpMinTouches` points becomes a zone, padded by `InpZonePadATR`. The sweep extreme must be inside the zone, or no further past it than `InpZonePenATR`.

## Stage 3: score (Sham, "stack 3-4 protocols")

The two hard gates above count as two protocols. Each item below adds one point, and the setup needs `InpMinScore` points (default 2, maximum 6):

| Point | Rule |
|---|---|
| ROOM | Sweep extreme is the extreme of the last `InpRoomBars` range-TF bars (Nekritin: room to the left) |
| TIME | Candle-1 open hour is in `InpFormHours` and the sweep-extreme hour is in `InpPurgeHours` (New York time) |
| TREND | Trend-TF close is above its EMA for buys, below for sells |
| INSIDE | Candle 1 is an inside bar of the bar before it |
| BULKY | Candle 1 range is at least `InpBulkyATR` times ATR |
| ZONE3 | Zone has 3 or more touches |

## Stage 4: catalyst on the entry TF (Nekritin)

Checked on each closed entry bar inside candle 3.

Invalidation (setup dies for this candle 3):
- An entry-TF bar closed beyond the sweep extreme (the sweep failed).
- Price already reached the 50% level of candle 1 (move already happened).

Catalyst candidates (range at least `InpCatMinATR` times ATR) at the swept level, meaning the catalyst extreme is within the outer `InpCatProximity` of the candle-1 range:
- **Kangaroo tail (buy):** open and close in the top third, both inside the previous bar's range, and the low is below the previous low. Sell is the mirror.
- **Big shadow (buy):** high above the previous high, low below the previous low, close in the top 25%. Sell is the mirror.

## Stage 5: trade plan

- Entry: stop order beyond the catalyst extreme, plus `InpEntryBufATR` times ATR. Price has to prove direction first.
- Stop: beyond `min(l2, catalyst low)` for buys (mirror for sells), plus `InpSLBufATR` times ATR.
- Target:
  - Fixed R (`InpFixedRR`): TP = entry + R x stop distance. Room check: TP must fit inside candle 1's range, otherwise the trade is skipped.
  - Range extreme: TP = opposite side of candle 1.
- Gate: RR must be at least `InpMinRR`, otherwise the trade is skipped.

## EA risk controls

- Risk `InpRiskPercent` per trade, sized with `OrderCalcProfit`. If the minimum lot would exceed the risk budget, the trade is skipped (never rounded up).
- Risk is halved after `InpLossesToHalve` consecutive losses. Trading stops when the weekly loss reaches `InpMaxWeeklyDD`.
- Skipped when spread is more than `InpMaxSpreadToStop` of the stop distance, or when price has already passed the entry.
- One order or position at a time, and one order per setup. The pending order is deleted if candle 3 ends, it expires, or price closes beyond the sweep.
- Optional breakeven at `InpBreakEvenAtR` (default off).

## What it logs (MQL5/Files/Common, not during optimisation)

- `CRT_setups_*.csv`: every range-TF candle with valid/rejected status and the reason.
- `CRT_orders_*.csv`: every order with entry, SL, TP, RR, lot and score.
- `CRT_trades_*.csv`: every closed trade with its R multiple.

The Experts log prints a summary at the end: trades, win%, average R, sum R and profit factor in R.

## Assumptions that are NOT confirmed by the books

1. Timing windows: Sham's thread gives hours but no timezone. This build assumes New York time and a broker on server time = NY + 7. Check `InpServerToNY` for your broker. Test with `InpUseTiming` on and off.
2. Target: Sham's thread has no entry/stop/target rules. The opposite side of candle 1 as the CRT target is the common convention, not something in the thread.
3. Lebin says untouched zones are best; Nekritin builds zones from multiple touches. This build uses multi-touch zones.
4. Not implemented: Lebin's drop-base-rally / rally-base-drop zones, Naked Forex last kiss / wammie / big belt, partial exits.

## Suggested validation order

1. Compile in MetaEditor, fix any errors, and run the indicator on M15 to check that boxes and arrows look right.
2. Backtest EURUSD M15 (H4 range), every tick based on real ticks, at least 2 years, spreads on.
3. Read the setups CSV to see which gates reject the most.
4. Run variants one change at a time: timing on/off, `InpMinScore` 1 to 4, fixed R 3 vs 5, kangaroo only vs big shadow only.
5. Pass mark after costs: at least 100 trades, expectancy about +0.3R or better, profit factor about 1.4 or better, similar out-of-sample and on at least 3 pairs.
