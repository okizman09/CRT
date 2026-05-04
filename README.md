# CIE Institutional Trading Engine 📈

The CIE Institutional Trading Engine is a comprehensive, institutional-grade automated trading system for MetaTrader 5 (MT5). The system abandons basic time-based filters in favor of pure price-action logic, leveraging a modular architecture of specialized indicators integrated into a highly robust Master Expert Advisor (EA). 

This engine is built on the **CRT (Candle Range Theory) Liquidity Expansion Model**, combining deep structural analysis, strict confluence filters, and algorithmic risk management for automated high-probability execution.

---

## 🏗 System Architecture

The trading engine is strictly modular, splitting responsibilities between custom indicators for signal generation/context and the EA for execution and trade management.

### 1. Master EA (`CIE_Master_EA.mq5`)
The brain of the operation. It acts as an orchestrator that pulls data from the component indicators, assesses the full context (CRT signal + Trend Score + Liquidity Sweep), calculates dynamic stop-losses and take-profits, and securely executes trades.
- **Entry Logic**: Requires perfect alignment of a pure CRT signal, an institutional trend score ($\ge$ 3 or $\le$ -3), and a confirmed liquidity sweep.
- **Risk Management**: Enforces strict RR minimums and performs dynamic lot sizing based on account balance and dynamic ATR-based Stop Loss.
- **Cooldown**: Prevents overtrading by enforcing a candle cooldown period after each trade.

### 2. CRT Engine (`CIE_CRT_Pro.mq5`)
A sniper-grade price action indicator that identifies the core CRT (Candle Range Theory) setup. 
- **Candle 1**: Range Reference.
- **Candle 2**: Liquidity Sweep.
- **Candle 3**: Rejection & Strong Momentum Confirmation.
- **Scoring System**: Adds confluence points based on Institutional HTF alignment (e.g., H4), Advanced PD Array filters (e.g., D1), and Inside Bar Context.

### 3. Liquidity Zones (`Liquidity_Zones_Pro.mq5`)
A dynamic structural mapper that tracks and evaluates unmitigated liquidity zones (equal highs/lows) using an ATR tolerance band.
- Automatically marks structural swing highs and lows as Buy/Sell Liquidity Zones.
- Detects and flags when price sweeps these zones, passing a signal to the EA.
- Invalidates zones after a predefined number of touches, ensuring only fresh, high-impact zones are tracked.

### 4. Trend Score (`TrendScore_Pro.mq5`)
A robust trend confluence engine that outputs a composite score from -5 (Strong Bearish) to +5 (Strong Bullish).
- **Linear Regression Slope**: Primary trend direction.
- **RSI Momentum**: Overbought/Oversold momentum confluence.
- **ADX Strength & Direction**: Validates strong trending environments.
- **ATR Expansion**: Confirms volatility expansion in the direction of the trend.

### 5. Core Includes (`TradeManager.mqh`, `RiskManager.mqh`, `Utils.mqh`)
Standardized library files managing precise trade execution logic (`CTrade`), dynamic lot size computations derived from tick values, and EA utilities (like buffer reading and cooldown tracking).

---

## 🛠 Installation & Setup

1. **Locate MT5 Data Folder:** Open MetaTrader 5, go to `File` -> `Open Data Folder`.
2. **Install Includes:** Place `TradeManager.mqh`, `RiskManager.mqh`, and `Utils.mqh` into the `MQL5/Include/` folder.
3. **Install Indicators:** Place `CIE_CRT_Pro.mq5`, `Liquidity_Zones_Pro.mq5`, and `TrendScore_Pro.mq5` into the `MQL5/Indicators/` folder. Compile them by opening them in MetaEditor and clicking `Compile` (F7).
4. **Install Master EA:** Place `CIE_Master_EA.mq5` into the `MQL5/Experts/` folder. Compile it.
5. **Run the EA:** Attach `CIE_Master_EA` to your desired chart. Ensure that **Algo Trading** is enabled in MT5.

### ⚙️ EA Configuration Guide

When attaching the `CIE_Master_EA` to a chart, you will be presented with an inputs tab. Here is how to configure them for optimal performance:

*   **`InpRiskPercent` (Default: 1.0)**
    *   *What it does:* Determines the percentage of your account balance to risk on a single trade.
    *   *Recommendation:* Keep between 0.5% and 2.0% for strict risk management.
*   **`InpCooldownCandles` (Default: 10)**
    *   *What it does:* Prevents overtrading by forcing the EA to wait for a specified number of candles after a trade is executed before looking for new setups.
    *   *Recommendation:* Set higher on lower timeframes (e.g., 10-15 on M15) and lower on higher timeframes (e.g., 3-5 on H4).
*   **`InpMinRR` (Default: 1.5)**
    *   *What it does:* The minimum Risk-to-Reward ratio required to execute a trade. If the nearest structural Take Profit doesn't offer at least this ratio against the Stop Loss, the trade is ignored.
    *   *Recommendation:* 1.5 to 2.0 ensures you are only taking high-asymmetry setups.
*   **`InpATRBufferMulti` (Default: 1.0)**
    *   *What it does:* Adds dynamic padding to your Stop Loss beyond the structural high/low. It calculates the current ATR and multiplies it by this value.
    *   *Recommendation:* 1.0 is standard. Increase to 1.5 for highly volatile pairs like Gold (XAUUSD) or Crypto to avoid liquidity hunts.
*   **`InpMagicNumber` (Default: 88888)**
    *   *What it does:* A unique identifier for the trades placed by this EA.
    *   *Recommendation:* Change this number if you are running the EA on multiple charts of the same pair, so it manages them independently.

---

## ⚙️ How It Works (The Execution Pipeline)

The system evaluates the market continuously, but only commits to decisions on the **close of a candle** to prevent repainting traps:

1. **The Setup**: `CIE_CRT_Pro` detects a potential structural shift (a 3-candle CRT formation). 
2. **The Sweep Check**: The Master EA checks `Liquidity_Zones_Pro` to ensure that Candle 2 of the CRT setup successfully swept a tracked liquidity zone.
3. **The Trend Check**: The EA queries `TrendScore_Pro` to ensure the overall market momentum aligns with the CRT signal (Score $\ge$ +3 for Buys, $\le$ -3 for Sells).
4. **Risk Calculation**: 
    - **Stop Loss**: Placed behind the sweep high/low (Candle 2) with added dynamic ATR padding.
    - **Take Profit**: Computes a hybrid target aiming for a standard 1:2 RR minimum, but actively targeting the nearest opposing structural liquidity zone if it offers a better payoff.
5. **Execution**: If the trade meets the `InpMinRR` (Risk-to-Reward) threshold, the `RiskManager` calculates the precise lot size for the `InpRiskPercent`, and the trade is fired.

---

## 🐛 Troubleshooting: Why isn't the EA taking trades?

We recently introduced advanced **Debug Logging** to the Master EA. If the EA receives a signal from the CRT indicator but does not execute a trade, it will print exactly *why* in the **Experts Journal**:

*   `CRT [Buy/Sell] Signal Ignored. Trend: X (Need Y), LiqSweep: X (Need Y)`
    *   This means the CRT signal was valid, but it was filtered out because the Trend Score was not strong enough, or the setup did not sweep a tracked Liquidity Zone.
*   `[Buy/Sell] Trade Ignored. RR Filter: X < Min Y`
    *   The setup was valid across all indicators, but the distance to the structural Take Profit target compared to the Stop Loss was too small to meet your Minimum Risk/Reward requirement. 
*   `[Buy/Sell] Trade Failed. Invalid Lot Size: 0.00`
    *   The Risk % allocated is too small for the account balance given the required Stop Loss distance. 

**Note on the recent update:** A buffer synchronization patch was applied to `CIE_Master_EA.mq5`. Previously, the EA was checking for a Liquidity Sweep on Candle 3 (the confirmation candle). It now correctly queries Candle 2 (`shift + 1`), which is the actual sweep candle in the CRT formation, ensuring confluence triggers align correctly.
