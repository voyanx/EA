# Sentinel FX Engine — Features Documentation

**Version:** 2.00  
**Platform:** MetaTrader 5 (MQL5)  
**Type:** Fully Automated Multi-Pair Intraday Trading Expert Advisor

---

## Table of Contents

1. [Executive Summary](#1-executive-summary)
2. [Core Philosophy](#2-core-philosophy)
3. [Multi-Pair Portfolio Engine](#3-multi-pair-portfolio-engine)
4. [Trend Engine (H1 Directional Bias)](#4-trend-engine-h1-directional-bias)
5. [Volatility Regime Engine](#5-volatility-regime-engine)
6. [Market Structure Engine](#6-market-structure-engine)
7. [Liquidity Sweep Engine](#7-liquidity-sweep-engine)
8. [Session Filter (Intraday)](#8-session-filter-intraday)
9. [Confluence-Based Entry System](#9-confluence-based-entry-system)
10. [Institutional Risk Management](#10-institutional-risk-management)
11. [Advanced Trade Management](#11-advanced-trade-management)
12. [Correlation-Aware Exposure Control](#12-correlation-aware-exposure-control)
13. [Safe Mode (Prop-Firm Compatibility)](#13-safe-mode-prop-firm-compatibility)
14. [Logging and Analytics](#14-logging-and-analytics)
15. [News Filter Integration (Placeholder)](#15-news-filter-integration-placeholder)
16. [Performance and Efficiency](#16-performance-and-efficiency)
17. [Modular Architecture](#17-modular-architecture)
18. [Configuration and Customization](#18-configuration-and-customization)
19. [Feature Summary Matrix](#19-feature-summary-matrix)

---

## 1. Executive Summary

Sentinel FX Engine is an institutional-grade, fully automated **intraday** trading system designed for the forex market. It simultaneously manages a portfolio of up to 8 currency pairs during London and New York trading sessions, applying a multi-layered confluence approach that combines H1 trend analysis, M15 volatility regime filtering, M15 market structure mapping, and liquidity sweep detection — all governed by a rigorous risk-first portfolio management framework with session-based position flattening.

The EA is built for **survivability over peak returns**, emphasizing robustness, explainability, and compatibility with prop-firm evaluation rules. All positions are closed at session end — no overnight exposure.

---

## 2. Core Philosophy

### What It Does

- Trades only when **multiple independent confirmations align** — trend, structure, volatility, momentum, and optionally liquidity sweeps must all agree before any position is opened.
- Manages risk at the **portfolio level**, not just per-trade, with real-time correlation monitoring, daily loss limits, and hard drawdown circuit breakers.
- Adapts dynamically to market conditions through **volatility-based regime classification** — it knows when to trade and when to stay flat.

### What It Does NOT Do

| Anti-Pattern | Status |
|--------------|--------|
| Martingale / averaging down | Never used |
| Grid trading | Never used |
| Black-box machine learning | Not present |
| Indicator-only signals (no structure) | Not used — structure is mandatory |
| Fixed lot sizes ignoring volatility | Not used — always volatility-scaled |
| Trading in all market conditions | No — only trades during EXPANSION regime |

---

## 3. Multi-Pair Portfolio Engine

### Simultaneous Multi-Symbol Trading

The EA operates as a **portfolio engine**, not a single-chart EA. From a single chart attachment, it independently monitors and trades multiple currency pairs.

- **Default pairs:** EURUSD, GBPUSD, USDJPY, AUDUSD
- **Configurable:** Any combination of up to 8 forex pairs via comma-separated input
- **Independent engines:** Each symbol gets its own complete set of analysis engines (Trend, Volatility, Structure, Liquidity, RSI)
- **Unique magic numbers:** Each symbol is assigned a distinct magic number range (base + step * index) to prevent cross-symbol interference

### Per-Symbol Engine Isolation

Every pair runs its own:
- EMA200 + EMA50 trend handles (H1)
- ATR handles for M15 and H1
- Structure detection with independent swing point history (M15 primary + H1 confirmation)
- Liquidity sweep state machine
- Cached RSI indicator handle
- Independent new-bar detection (M15)

This means a signal on EURUSD has zero dependency on the state of GBPUSD's engines — complete analytical isolation per pair.

---

## 4. Trend Engine (H1 Directional Bias)

**Timeframe:** H1 (configurable)  
**Purpose:** Establish the macro directional bias before any lower-timeframe analysis

### How It Works

The Trend Engine uses a two-layer EMA system to determine whether the market is in a bullish, bearish, or flat regime:

1. **EMA200 (Macro Direction)**
   - Price above EMA200 + EMA50 above EMA200 = bullish structure
   - Price below EMA200 + EMA50 below EMA200 = bearish structure

2. **EMA50 Slope (Momentum Quality)**
   - The slope of EMA50 is measured over a configurable window (default: 8 bars)
   - Slope is normalized to points-per-bar for cross-pair comparability
   - **Slope > threshold:** Strong directional momentum confirmed
   - **Slope < flat threshold:** Market is flat — no trades taken

### Trend States

| State | Condition |
|-------|-----------|
| **BUY** | Price > EMA200 AND EMA50 > EMA200 AND EMA50 slope > slope_threshold |
| **SELL** | Price < EMA200 AND EMA50 < EMA200 AND EMA50 slope < -slope_threshold |
| **FLAT** | Slope magnitude below flat_threshold, or conditions mixed |

### Why It Matters

By requiring a clear H1 trend with measurable momentum, the EA avoids the most common intraday trading failure mode: getting caught in choppy, directionless markets.

---

## 5. Volatility Regime Engine

**Timeframes:** M15 (primary) and H1 (confirmation)  
**Purpose:** Only trade during healthy volatility — avoid low-vol chop and blow-off exhaustion

### Deterministic Regime Classification

The engine computes ATR(14) and compares it against a smoothed baseline SMA(ATR, 30). Three regimes are classified using threshold multipliers:

| Regime | Condition | Trading Impact |
|--------|-----------|----------------|
| **COMPRESSION** | ATR < alpha1 x ATR_MA (default: 0.75x) | No entries — market is too quiet, breakouts are unreliable |
| **EXPANSION** | ATR >= alpha2 x ATR_MA (default: 1.05x) | Entries allowed — healthy directional movement |
| **EXHAUSTION** | ATR > alpha3 x ATR_MA (default: 1.80x) + range spike detected | No new entries — blow-off conditions, risk of reversal |

### Range Spike Detection

In addition to the ratio check, the engine detects abnormal single-bar range expansions (current bar range > multiplier x ATR). This helps identify exhaustion candles during volatile events.

### Adaptive Stop-Loss Multiplier

The volatility regime directly influences stop-loss placement:

| Regime | SL Multiplier |
|--------|---------------|
| Compression | 2.0x ATR (wider buffer in quiet markets) |
| Expansion | 1.5x ATR (standard) |
| Exhaustion | 2.5x ATR (extra room during blow-offs) |

### Dual Timeframe Monitoring

Both M15 and H1 ATR regimes are tracked. The M15 regime is the primary gate for entry decisions, while H1 provides contextual awareness and must not be in COMPRESSION.

---

## 6. Market Structure Engine

**Timeframes:** M15 (primary entry structure) and H1 (confirmation structure)  
**Purpose:** Map market structure via swing points and determine directional bias from price action itself

### Pivot/Fractal Swing Detection

The engine uses a configurable fractal lookback (default: 5 bars each side) to identify swing highs and swing lows:

- A **swing high** is confirmed when the high of a bar is greater than the highs of all N bars on either side
- A **swing low** is confirmed when the low of a bar is lower than the lows of all N bars on either side
- Only completed bars are evaluated (bar 0 is excluded to prevent repainting)

### HH/HL/LH/LL State Machine

From the sequence of detected swing points, the engine maintains a running structural state:

| State | Meaning |
|-------|---------|
| **HH** (Higher High) | New swing high exceeds previous swing high |
| **HL** (Higher Low) | New swing low is above previous swing low |
| **LH** (Lower High) | New swing high is below previous swing high |
| **LL** (Lower Low) | New swing low is below previous swing low |

### Structural Bias

| Bias | Condition |
|------|-----------|
| **BULLISH** | Both HH and HL present (uptrend structure) |
| **BEARISH** | Both LH and LL present (downtrend structure) |
| **NEUTRAL** | Mixed structure — no clear direction |

### Break of Structure (BOS) Detection

The engine identifies key structural transitions that signal potential trend changes:

- **Bullish BOS:** Transition from LH to HH state (price broke above the last significant swing high)
- **Bearish BOS:** Transition from HL to LL state (price broke below the last significant swing low)

BOS events serve dual purposes:
1. They can override the pullback requirement for entry (fresh structural shift)
2. They are used by the Liquidity Engine as sweep confirmation signals

### Swing Level Storage

Up to 50 swing highs and 50 swing lows are maintained per symbol per timeframe, providing historical structural context for SL placement and sweep detection.

---

## 7. Liquidity Sweep Engine

**Timeframe:** M15  
**Purpose:** Detect institutional liquidity grabs — wicks beyond structure that trap retail traders before the real move

### What is a Liquidity Sweep?

When price temporarily pushes beyond a known structural level (swing high or swing low), triggers stop-losses clustered at those levels, and then reverses — that is a liquidity sweep. Institutional traders often engineer these moves to fill large orders at better prices.

### Sweep Detection (Two Triggers)

**Trigger 1 — Wick Beyond Structure:**
- A candle's wick extends beyond the last swing high (bearish sweep) or swing low (bullish sweep)
- The wick length must be significant: >= wick_threshold x ATR (default: 0.5x)

**Trigger 2 — Equal Highs/Lows Pattern:**
- Two consecutive swing highs (or lows) form at nearly the same price level (within tolerance)
- This creates a "liquidity pool" — clustered stop orders that attract a sweep

**Additional Validation:**
- Range spike: the bar's total range must exceed range_multiplier x ATR (confirms unusual activity)

### Sweep Confirmation (State Machine)

A detected sweep moves through a state machine before being declared valid:

| State | Description |
|-------|-------------|
| **NONE** | No active sweep pattern |
| **CANDIDATE** | Wick detected — waiting for confirmation within N bars |
| **CONFIRMED** | Rejection candle (body > 50% of range, closing in sweep direction) OR bullish/bearish BOS via Structure Engine |
| **EXPIRED** | Confirmation window elapsed without validation |

### Configurable Behavior

The liquidity sweep requirement is **configurable** (`InpRequireSweep`):
- **true (default):** A confirmed sweep is mandatory for entry — highest-quality signals only
- **false:** Entry allowed without sweep if all other confluence factors align — more signals, slightly lower hit rate

---

## 8. Session Filter (Intraday)

**Purpose:** Restrict trading to the most liquid market hours and eliminate overnight risk

### Trading Sessions

The EA only trades during the combined London and New York sessions, which offer the highest forex liquidity and tightest spreads:

| Setting | Default | Description |
|---------|---------|-------------|
| Session Start | 07:00 UTC | London market open |
| Session End | 21:00 UTC | New York market close |
| No-Entry Buffer | 30 minutes | Block new entries before session end |

### Session Behavior

1. **Before session (00:00–07:00 UTC):** No trading, no signals evaluated
2. **During session (07:00–20:30 UTC):** Full signal evaluation and trade execution
3. **Near session end (20:30–21:00 UTC):** Existing trades managed, but no new entries opened
4. **At session end (21:00 UTC):** All open positions are flattened regardless of P&L
5. **After session (21:00–00:00 UTC):** No trading until next session

### Why Session Filtering?

- **Eliminates overnight gap risk** — no exposure to Asian session surprises or weekend gaps
- **Concentrates trading in peak liquidity** — tighter spreads, better fills, more predictable price action
- **The 30-minute no-entry buffer** prevents opening trades too late that would be force-closed at a loss
- **Prop-firm friendly** — many prop firms track overnight exposure; intraday-only avoids that concern

---

## 9. Confluence-Based Entry System

**Timeframe:** M15  
**Purpose:** Only enter trades when multiple independent analytical dimensions agree

### Entry Checklist (All Must Pass)

For a BUY entry (SELL is mirrored):

| # | Check | Engine |
|---|-------|--------|
| 1 | H1 Trend = BUY (Price > EMA200, EMA50 > EMA200, slope positive) | Trend Engine |
| 2 | M15 Volatility Regime = EXPANSION | Volatility Engine |
| 3 | H1 Volatility != COMPRESSION | Volatility Engine |
| 4 | M15 Structure Bias = BULLISH (HH + HL confirmed) | Structure Engine |
| 5 | Price in pullback zone near EMA50 (within pullbackPct x ATR) **OR** fresh BOS detected | Trend + Structure Engines |
| 6 | RSI(14) > 55 (momentum confirmation) | RSI Indicator |
| 7 | Momentum candle (body >= 25% of range in trend direction) | Price Action |
| 8 | Liquidity sweep confirmed in bullish direction (optional) | Liquidity Engine |
| 9 | News filter clear | News Placeholder |
| 10 | Risk gates pass (drawdown, pause, position limits, correlation) | Risk Manager |

### Why This Many Filters?

Each filter independently reduces the probability of entering a bad trade:
- **Trend filter** eliminates counter-trend entries
- **Volatility filter** eliminates entries in dead markets or blow-offs
- **Structure filter** ensures price action confirms the trend
- **Pullback/BOS filter** ensures favorable entry timing (not chasing)
- **RSI filter** confirms momentum is present
- **Sweep filter** targets institutional-grade entry zones
- **Risk gates** prevent portfolio-level overexposure

The result is fewer but higher-quality trades with a stronger statistical edge.

### Stop-Loss Calculation

SL uses the **more conservative** of two methods:
1. **Structure-based:** Below the last swing low (BUY) or above the last swing high (SELL), plus a small buffer
2. **ATR-based:** Entry price ± (ATR x regime-adaptive multiplier)

The wider of the two is selected, prioritizing survivability over tight stops.

### Take-Profit Calculation

TP = SL distance x TP multiplier (default: 3.0R)

This targets an asymmetric reward-to-risk profile: with a 35%+ win rate, a 3:1 R:R ratio produces a positive expected value.

---

## 10. Institutional Risk Management

### Dynamic Position Sizing

Every trade is sized based on the specific risk parameters of that trade, never a fixed lot:

```
RiskAmount = AccountBalance x (RiskPercent / 100)
SL_Points  = |Entry - StopLoss| / Point
LotSize    = RiskAmount / (SL_Points x TickValue / TickSize)
```

The result is normalized to the symbol's volume step and clamped between SYMBOL_VOLUME_MIN and SYMBOL_VOLUME_MAX.

### Two Sizing Modes

| Mode | Description |
|------|-------------|
| **Equal Weight** | Each trade risks the same percentage regardless of symbol volatility |
| **Volatility Weighted** | Lower-volatility symbols receive proportionally larger allocations (risk parity concept). Weight = portfolio_avg_ATR / symbol_ATR, capped at [0.25x, 2.0x] |

### Hard Drawdown Circuit Breakers

| Protection | Default | Behavior |
|------------|---------|----------|
| **Daily Loss Limit** | 3.0% | Pauses all trading until the next UTC calendar day |
| **Overall Drawdown Limit** | 12.0% | Completely disables the EA until manual reset by operator |
| **Consecutive Loss Limiter** | 5 losses | Pauses trading for N hours (default: 3) to break tilt cycles |

### Portfolio Position Caps

| Limit | Default |
|-------|---------|
| Max trades per symbol | 2 |
| Max trades across entire portfolio | 4 |

These are hard limits enforced before any trade execution attempt.

---

## 11. Advanced Trade Management

### Multi-Phase Exit Strategy

Once a trade is open, it goes through a structured management lifecycle:

**Phase 1 — Initial Hold (0 to 1.0R)**
- Trade runs with original SL and TP
- No modifications

**Phase 2 — Breakeven Protection (at 0.8R)**
- Stop-loss is moved to entry price + 2 points buffer
- Eliminates risk on the remaining position
- Prevents breakeven whipsaws with the small buffer

**Phase 3 — Partial Profit Taking (at 1.2R)**
- 50% of the position is closed at 1.2x the risk distance
- Locks in profit on half the trade
- Remaining 50% continues to run for the full TP target

**Phase 4 — ATR Trailing Stop (after 1.5R)**
- A trailing stop activated at ATR x multiplier distance from current price
- Only moves in the favorable direction (never widens)
- Allows winning trades to capture extended moves while protecting profit

**Phase 5 — Time-Based Kill Switch**
- If a trade has been open for N bars (default: 30 M15 bars = ~7.5 hours) and is below 0.5R profit, it is closed
- Prevents capital being tied up in stagnant trades
- Only kills underperformers — trades in meaningful profit are left to run

### Spread Filter

Before any order execution, the current spread is checked against the maximum allowed spread. Orders are rejected if the spread is too wide, protecting against poor execution during low-liquidity periods.

### Configurable Slippage

Maximum acceptable slippage is set at order level (default: 30 points), providing execution quality control.

---

## 12. Correlation-Aware Exposure Control

### Real-Time Pearson Correlation

Before opening a new position, the EA computes the **rolling Pearson correlation** between the candidate symbol and all symbols with existing open positions:

- Uses close-return data over a configurable window (default: 30 bars on M15)
- Computes standard financial correlation (returns-based, not price-based)

### Position Scaling

| Correlation Level | Action |
|-------------------|--------|
| Below threshold (default: 0.75) | Full position size — no scaling |
| Above threshold | Position scaled down by factor (default: 0.50x) |

### Why This Matters

Without correlation control, a portfolio trading EURUSD and GBPUSD simultaneously is effectively doubling its exposure to a single risk factor (USD weakness/strength). The correlation engine ensures that highly correlated positions don't multiply portfolio risk beyond intended limits.

---

## 13. Safe Mode (Prop-Firm Compatibility)

A single toggle (`InpSafeMode = true`) activates a conservative parameter override profile designed for prop-firm evaluation challenges:

| Parameter | Normal Mode | Safe Mode |
|-----------|-------------|-----------|
| Risk per trade | 0.75% | 0.50% |
| Daily drawdown limit | 3.0% | 2.0% |
| Overall drawdown limit | 12.0% | 6.0% |
| Max portfolio trades | 4 | 3 |

### Designed For

- FTMO, MyFundedFX, The Funded Trader, and similar prop-firm challenge/verification phases
- Accounts where a hard daily or total drawdown threshold results in failure
- Conservative deployment where capital preservation is the primary objective

Safe Mode values are independently configurable — operators can fine-tune them to match the specific rules of their prop-firm provider.

---

## 14. Logging and Analytics

### Six-Level Verbosity System

| Level | Content |
|-------|---------|
| **NONE** | No output |
| **ERROR** | Critical failures only (handle creation failures, execution errors) |
| **WARN** | Warnings (drawdown limits, spread rejections, loss streak pauses) |
| **INFO** | Trade entries, closes, daily resets, initialization summaries |
| **DEBUG** | Engine state changes, sweep candidates, structure transitions |
| **TRACE** | Per-bar engine values (EMA, ATR, regime, slope, structure state) |

### CSV Trade Log

Every trade entry and exit is recorded to a CSV file with the following fields:

```
Time, Symbol, Direction, EntryPrice, SL, TP, Lots, Magic, Reason
```

The "Reason" field contains the full confluence description (e.g., `BUY Trend=BUY Vol=EXPANSION Struct=BULLISH RSI=57.3 +SWEEP +PULLBACK`), providing complete trade explainability for post-analysis.

### Equity Snapshot Log

At configurable intervals (default: every 15 minutes for intraday), the EA records:

```
Time, Balance, Equity, Margin, FreeMargin, OpenPositions, Drawdown%
```

This creates a time-series of account health for drawdown analysis, equity curve reconstruction, and performance monitoring.

### File Locations

All log files are written to MT5's Common Files directory under `SentinelFXEngine/<tag>_trades.csv` and `SentinelFXEngine/<tag>_equity.csv`, where `<tag>` is the configurable EA identifier.

---

## 15. News Filter Integration (Placeholder)

The architecture includes a modular news filter hook in the entry evaluation pipeline. Currently implemented as a pass-through (always returns "OK to trade"), it is designed for integration with:

- **Static CSV calendar files** — preloaded schedule of high-impact economic events
- **Broker-provided news APIs** — real-time event feeds
- **MQL5 Economic Calendar** — native MT5 calendar integration

The hook accepts a symbol and returns whether trading should be allowed, enabling ±N minute blackout windows around high-impact events when implemented.

---

## 16. Performance and Efficiency

### Bar-Based Processing

All engine updates occur on **new M15 bar events only**, not on every tick. This is critical for:
- Backtest speed (thousands of ticks reduced to one evaluation per bar)
- Reduced CPU load during live operation
- Prevention of over-trading on intrabar noise

### Cached Indicator Handles

All indicator handles (EMA200, EMA50, ATR M15, ATR H1, RSI) are created once during initialization and reused throughout the EA's lifetime. This avoids the common MQL5 performance pitfall of creating/destroying handles per-tick.

### Efficient Structure Scanning

The Structure Engine only scans for new fractals since the last recorded swing point, not the entire history buffer. This keeps per-bar processing time constant regardless of how long the EA has been running.

### Memory Management

- Swing point arrays are capped at 50 entries per type, with oldest entries trimmed automatically
- Managed trade arrays resize dynamically based on open positions
- All heap-allocated engine instances are properly cleaned up in Deinit

---

## 17. Modular Architecture

The EA is decomposed into 8 independent modules, each with a single responsibility:

```
SentinelFXEngine.mq5          (Orchestrator)
    │
    ├── PortfolioManager.mqh   (Multi-pair signal loop & entry gating)
    │       │
    │       ├── TrendEngine.mqh        (H1 EMA200/50 direction + slope)
    │       ├── VolatilityEngine.mqh   (ATR regime classification M15/H1)
    │       ├── StructureEngine.mqh    (Fractal swings, HH/HL/LH/LL, BOS)
    │       ├── LiquidityEngine.mqh    (Sweep detection + confirmation)
    │       └── RSI (cached handles)
    │
    ├── RiskManager.mqh        (Sizing, correlation, drawdown stops)
    ├── TradeManager.mqh       (Execution, partials, trailing, time kill)
    └── Logging.mqh            (CSV logs, equity snapshots, verbosity)
```

### Benefits of Modularity

- **Testable in isolation:** Each engine can be validated independently
- **Replaceable:** Swap out the Trend Engine for a different approach without touching other modules
- **Readable:** Each file is focused on one concern, making audits and code reviews straightforward
- **Maintainable:** Bug fixes are localized to the affected module

---

## 18. Configuration and Customization

### Total Configurable Parameters: 40+

Every threshold, period, multiplier, and limit in the EA is exposed as a configurable input with a recommended default value. Parameters are organized into logical groups:

| Group | Parameters | Purpose |
|-------|------------|---------|
| General | 4 | EA tag, magic numbers, symbol list |
| Timeframes | 4 | Trend, entry, structure TFs |
| Trend Engine | 5 | EMA periods, slope thresholds |
| Volatility Engine | 6 | ATR settings, regime thresholds |
| Structure Engine | 1 | Fractal lookback depth |
| Liquidity Engine | 4 | Wick threshold, range spike, confirmation window |
| Entry Engine | 4 | Pullback, RSI thresholds, sweep requirement |
| Risk Management | 10 | Sizing, limits, correlation, pauses |
| Trade Management | 10 | Spread, slippage, partials, trailing, time kill |
| Logging | 4 | Verbosity, CSV toggle, snapshot interval |
| News Filter | 1 | Enable/disable |
| Safe Mode | 5 | Override toggle + conservative parameters |

### Parameter Stability

All defaults are tuned conservatively. The BacktestPlan document provides recommended optimization ranges with tight bounds to prevent overfitting. Parameters with high sensitivity to exact values are flagged for stability testing.

---

## 19. Feature Summary Matrix

| Feature | Status | Details |
|---------|--------|---------|
| Multi-pair portfolio trading | Active | Up to 8 pairs simultaneously |
| **Intraday session filter** | **Active** | **London+NY sessions (07:00-21:00 UTC)** |
| **End-of-day position flatten** | **Active** | **All positions closed at session end** |
| **No-entry buffer** | **Active** | **Blocks new entries 30 min before session end** |
| H1 trend analysis | Active | EMA200 + EMA50 with slope gating |
| Volatility regime filtering (M15/H1) | Active | 3-state ATR-based classification |
| Market structure mapping (M15/H1) | Active | Fractal swings, HH/HL/LH/LL state machine |
| Break of Structure detection | Active | Automatic BOS identification on state transitions |
| Liquidity sweep detection | Active | Wick-beyond-structure + confirmation pipeline |
| Equal highs/lows pattern | Active | Identifies clustered liquidity pools |
| RSI momentum confirmation | Active | Per-bar RSI gate with configurable thresholds |
| Momentum candle confirmation | Active | Body >= 25% of range in trend direction |
| Dynamic position sizing | Active | Volatility-adjusted, risk-percentage-based |
| Volatility-weighted sizing | Active | Risk parity option for portfolio allocation |
| Correlation-aware exposure | Active | Real-time Pearson correlation with position scaling |
| Partial profit taking | Active | 50% close at 1.2R |
| Breakeven protection | Active | SL to entry at 0.8R |
| ATR trailing stop | Active | Volatility-adaptive trail after 1.5R |
| Time-based trade kill | Active | Close stagnant trades after 30 M15 bars (~7.5h) |
| Daily loss limit | Active | Auto-pause until next trading day |
| Overall drawdown breaker | Active | Disables EA until manual reset |
| Consecutive loss pause | Active | 3-hour cooldown after loss streak |
| Spread filter | Active | Rejects orders during wide spreads |
| Slippage control | Active | Maximum deviation set per order |
| Safe mode (prop-firm) | Active | Single-toggle conservative overrides |
| CSV trade logging | Active | Full trade entry/exit with reasons |
| Equity snapshot logging | Active | Every 15 minutes (intraday frequency) |
| 6-level verbosity | Active | NONE through TRACE diagnostic output |
| News filter | Placeholder | Modular hook ready for integration |
| Per-bar processing (M15) | Active | No per-tick overhead |
| Cached indicator handles | Active | Performance-optimized handle management |
| Modular code architecture | Active | 8 independent .mqh modules |
| Magic number isolation | Active | Unique magic per symbol per strategy |
| **1:3 Risk-to-Reward ratio** | **Active** | **TP = SL x 3.0** |

---

*Sentinel FX Engine v2.00 — Intraday. Built for robustness, not peak returns.*
