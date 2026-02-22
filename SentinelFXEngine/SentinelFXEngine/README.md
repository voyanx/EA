# Sentinel FX Engine — Institutional Multi-Pair Intraday EA

## Overview

Sentinel FX Engine is a fully automated, portfolio-grade **intraday** trading Expert Advisor for MetaTrader 5. It trades multiple forex pairs simultaneously during London and New York sessions using a layered confluence approach:

1. **H1 Trend** — EMA200/EMA50 macro direction with slope-based momentum filtering
2. **Volatility Regime** — ATR-based deterministic classification (Compression / Expansion / Exhaustion)
3. **Market Structure** — M15 pivot/fractal swing detection with HH/HL/LH/LL state machine
4. **Liquidity Sweeps** — Wick-beyond-structure detection with rejection/BOS confirmation
5. **Session Filter** — Trades only during London+NY sessions (07:00–21:00 UTC), flattens all positions at session end
6. **Risk-First Portfolio** — Dynamic sizing, correlation control, hard drawdown stops

**No martingale. No grid. No black-box ML. Fully deterministic and explainable.**

---

## File Structure

```
SentinelFXEngine/
├── SentinelFXEngine.mq5       # Main EA (orchestrator)
├── Include/
│   ├── Logging.mqh            # CSV trade log, equity snapshots, verbosity control
│   ├── VolatilityEngine.mqh   # ATR regime classification
│   ├── TrendEngine.mqh        # EMA200/50 trend + slope analysis
│   ├── StructureEngine.mqh    # Pivot/fractal swings, HH/HL/LH/LL state machine
│   ├── LiquidityEngine.mqh    # Sweep detection + confirmation
│   ├── RiskManager.mqh        # Position sizing, correlation, drawdown stops
│   ├── TradeManager.mqh       # Execution, partial close, trailing, time kill
│   └── PortfolioManager.mqh   # Multi-pair orchestration, signal aggregation
├── README.md
└── BacktestPlan.md
```

---

## Compilation Instructions

### Prerequisites
- MetaTrader 5 (build 3000+)
- MetaEditor 5

### Steps
1. Copy the entire `SentinelFXEngine/` folder into your MT5 `MQL5/Experts/` directory
   - Typical path: `C:\Users\<you>\AppData\Roaming\MetaQuotes\Terminal\<hash>\MQL5\Experts\SentinelFXEngine\`
2. Open MetaEditor 5
3. Navigate to `Experts/SentinelFXEngine/SentinelFXEngine.mq5`
4. Press **F7** (Compile)
5. All `.mqh` includes are resolved via relative paths — no additional library installation needed
6. Attach the compiled EA to **any** chart (the EA manages all symbols internally)

### Important Notes
- The EA uses `iTime`, `iMA`, `iATR`, `iRSI`, `CopyBuffer`, `CopyHigh`, `CopyLow`, `CopyClose`, `CopyOpen`, `CopyTime` — all standard MQL5 functions
- Required trade library: `<Trade/Trade.mqh>` (bundled with MT5)
- Enable **AutoTrading** in MT5 and allow the EA to trade

---

## Input Parameters

### General
| Parameter | Default | Description |
|-----------|---------|-------------|
| InpEATag | "SentinelFX" | EA identifier for logs |
| InpMagicBase | 100000 | Base magic number |
| InpMagicStep | 1000 | Magic increment per symbol |
| InpSymbols | "EURUSD,GBPUSD,USDJPY,AUDUSD" | Comma-separated pairs |

### Timeframes (Intraday)
| Parameter | Default | Description |
|-----------|---------|-------------|
| InpTF_Trend | PERIOD_H1 | Trend timeframe |
| InpTF_Entry | PERIOD_M15 | Entry timeframe |
| InpTF_StructH1 | PERIOD_M15 | Primary structure TF |
| InpTF_StructH4 | PERIOD_H1 | Confirmation structure TF |

### Session Filter (Intraday)
| Parameter | Default | Description |
|-----------|---------|-------------|
| InpSessionStartHour | 7 | Session start (UTC, London open) |
| InpSessionEndHour | 21 | Session end (UTC, NY close) |
| InpNoEntryMinsBefore | 30 | No new entries within N min of session end |

### Trend Engine (H1)
| Parameter | Default | Range | Description |
|-----------|---------|-------|-------------|
| InpEMA200_Period | 200 | 150–250 | Macro trend EMA |
| InpEMA50_Period | 50 | 40–60 | Momentum filter EMA |
| InpSlopeWindow | 8 | 6–12 | Bars for slope calculation |
| InpSlopeThreshold | 3.0 | 2.0–6.0 | Min slope for directional bias |
| InpFlatThreshold | 2.0 | 1.0–4.0 | Below this = FLAT |

### Volatility Engine
| Parameter | Default | Range | Description |
|-----------|---------|-------|-------------|
| InpATR_Period | 14 | 10–20 | ATR period |
| InpATR_MA_Period | 30 | 20–50 | ATR smoothing window (shorter for intraday) |
| InpAlpha1 | 0.75 | 0.60–0.85 | Compression threshold |
| InpAlpha2 | 1.05 | 0.95–1.20 | Expansion threshold |
| InpAlpha3 | 1.80 | 1.50–2.20 | Exhaustion threshold |
| InpRangeSpikeMultiplier | 2.0 | 1.5–3.0 | Range spike detection |

### Structure Engine
| Parameter | Default | Range | Description |
|-----------|---------|-------|-------------|
| InpStructLookback | 5 | 3–8 | Fractal lookback (bars each side) |

### Liquidity Engine
| Parameter | Default | Range | Description |
|-----------|---------|-------|-------------|
| InpWickThreshold | 0.5 | 0.3–0.8 | Min wick as fraction of ATR |
| InpLiqRangeMultiplier | 1.5 | 1.2–2.0 | Range spike multiplier |
| InpEqualLevelTolerance | 0.10 | 0.05–0.20 | Equal level tolerance (ATR fraction) |
| InpConfirmWindow | 5 | 3–8 | Bars to confirm sweep |

### Entry Engine
| Parameter | Default | Range | Description |
|-----------|---------|-------|-------------|
| InpPullbackPct | 1.5 | 1.0–2.5 | Pullback zone (ATR multiples) |
| InpRSI_BuyThreshold | 55.0 | 50–60 | RSI buy filter |
| InpRSI_SellThreshold | 45.0 | 40–50 | RSI sell filter |
| InpRequireSweep | true | true/false | Require liquidity sweep |

### Risk Management
| Parameter | Default | Range | Description |
|-----------|---------|-------|-------------|
| InpRiskPercent | 0.75 | 0.25–1.5 | Risk per trade (%) |
| InpSizingMode | EQUAL_WEIGHT | EQ/VOL | Sizing methodology |
| InpMaxTradesPerPair | 2 | 1–3 | Max trades per symbol |
| InpMaxTradesPortfolio | 4 | 2–6 | Max total open trades |
| InpDailyLossLimit | 3.0 | 2.0–5.0 | Daily DD stop (%) |
| InpOverallDDLimit | 12.0 | 8.0–15.0 | Overall DD stop (%) |
| InpCorrThreshold | 0.75 | 0.60–0.85 | Correlation scaling trigger |
| InpCorrScaleDown | 0.50 | 0.30–0.70 | Position scale when correlated |

### Trade Management
| Parameter | Default | Range | Description |
|-----------|---------|-------|-------------|
| InpMaxSpread | 25 | 15–40 | Max spread filter (points) |
| InpTimeLimitBars | 30 | 20–50 | Time kill (M15 bars, ~7.5 hours) |
| InpTP_Multiplier | 3.0 | 2.0–3.5 | TP as SL multiple (1:3 RR) |
| InpPartialCloseR | 1.2 | 1.0–2.0 | Partial close at this R |
| InpMoveToBE_R | 0.8 | 0.6–1.2 | Move SL to BE at this R |
| InpTrailingATRMult | 1.5 | 1.0–2.5 | Trailing stop ATR multiple |

### Safe Mode (Prop-Firm Compatible)
| Parameter | Default | Description |
|-----------|---------|-------------|
| InpSafeMode | false | Enable conservative overrides |
| InpSafe_DailyDD | 2.0% | Tighter daily drawdown |
| InpSafe_OverallDD | 6.0% | Tighter overall drawdown |
| InpSafe_RiskPercent | 0.50% | Reduced per-trade risk |
| InpSafe_MaxPortfolio | 3 | Fewer simultaneous trades |

---

## Recommended Broker Settings

| Setting | Requirement |
|---------|-------------|
| Account type | Hedging or Netting (hedging preferred for partial close) |
| Execution | Market execution (no requotes) |
| Spread | ECN/Raw < 1.5 pips on majors |
| Min lot | 0.01 |
| Leverage | 1:30 minimum (1:100 optimal for sizing flexibility) |
| Swap-free | Not critical for intraday (no overnight holds) |
| VPS | Recommended — low-latency connection to broker |

---

## Signal Logic Summary (Intraday)

```
ENTRY CONFLUENCE (all must align):
  1. H1 Trend = BUY/SELL (EMA200 + EMA50 slope)
  2. M15 Volatility = EXPANSION (ATR > alpha2 * ATR_MA)
  3. H1 Volatility != COMPRESSION
  4. M15 Structure = BULLISH/BEARISH (HH+HL or LH+LL)
  5. Pullback to EMA50 zone OR fresh Break of Structure
  6. RSI(14) > 55 for BUY / < 45 for SELL
  7. Momentum candle confirmation (body >= 25% of range)
  8. Liquidity sweep confirmed (optional)
  9. News filter clear (placeholder)
  10. Risk gate: drawdown/pause/correlation checks pass

SESSION FILTER:
  - Trade only during London+NY: 07:00-21:00 UTC
  - No new entries within 30 min of session end
  - All positions flattened at session end

MANAGEMENT:
  - SL = max(structure-based, ATR * regime_multiplier)
  - TP = SL_distance * 3.0 (1:3 RR)
  - Partial close 50% at 1.2R, SL→BE at 0.8R
  - ATR trailing after 1.5R
  - Time kill at 30 M15 bars (~7.5h) if < 0.5R
```

---

## CSV Log Format

### Trade Log (`SentinelFXEngine/<tag>_trades.csv`)
```
Time,Symbol,Direction,EntryPrice,SL,TP,Lots,Magic,Reason
```

### Equity Snapshots (`SentinelFXEngine/<tag>_equity.csv`)
```
Time,Balance,Equity,Margin,FreeMargin,OpenPositions,Drawdown%
```

Files are written to MT5 Common Files directory.

---

## Quick Start

1. Compile in MetaEditor
2. Attach to any M15 chart (symbol doesn't matter — EA manages all internally)
3. Ensure AutoTrading is ON
4. The EA trades only during 07:00–21:00 UTC (London + NY sessions) and flattens all positions at session end
5. For prop-firm challenges: enable **InpSafeMode = true**
6. Monitor the Experts tab for log output
7. Check CSV files in `MQL5/Files/SentinelFXEngine/` for analysis

---

## Limitations & Assumptions

- **No news integration** — the news filter is a placeholder hook. For live deployment, integrate a calendar CSV or broker API.
- **Correlation computation** uses Pearson on close returns. In fast markets, this can lag. Consider upgrading to rolling exponential correlation for live use.
- **Backtest realism** — use tick data (not OHLC-only) for accurate spread/slippage simulation. M1-based modelling in Strategy Tester is acceptable but real tick data is preferred.
- **Multi-pair backtesting** — MT5 Strategy Tester supports multi-currency only when each symbol has history loaded. Ensure all 4 pairs have data before testing.
- **Order filling** — defaults to FOK. Some brokers require IOC. Adjust `m_trade.SetTypeFilling()` in TradeManager if you get fill errors.

---

## Version History

- **v2.00** — Converted to intraday strategy: M15 entry, H1 trend, London+NY session filter with EOD position flattening, 1:3 RR.
- **v1.00** — Initial release. Full modular swing architecture with all engines.
