# Sentinel FX Engine — Backtest & Forward-Test Plan

## 1. Data Requirements

| Requirement | Specification |
|-------------|--------------|
| Data source | Real tick data (broker-provided or Tick Data Suite) |
| Minimum history | 5+ years (2019-01-01 to 2024-12-31 recommended) |
| Symbols | EURUSD, GBPUSD, USDJPY, AUDUSD |
| Timeframes needed | H1, H4 (internally referenced by EA) |
| Spread model | Variable spread (every-tick based) or fixed realistic spread |

---

## 2. Market Regime Coverage

Ensure backtests cover these distinct regime periods:

| Period | Regime | Notes |
|--------|--------|-------|
| 2019-01 to 2019-12 | Low vol / trending | Pre-COVID steady trends |
| 2020-01 to 2020-06 | Crisis / high vol | COVID crash and recovery |
| 2020-07 to 2021-06 | Recovery / trending | Strong USD moves |
| 2021-07 to 2022-06 | Mixed / ranging | Transition period |
| 2022-07 to 2023-06 | High vol / trending | Rate hike cycle |
| 2023-07 to 2024-12 | Normalizing / mixed | Post-hike environment |

---

## 3. Walk-Forward Testing Schedule

### Configuration
- **In-sample window**: 24 months
- **Out-of-sample window**: 6 months
- **Step**: 6 months (rolling)

### Windows

| Window | In-Sample | Out-of-Sample | Purpose |
|--------|-----------|---------------|---------|
| WF-1 | 2019-01 to 2020-12 | 2021-01 to 2021-06 | Base calibration |
| WF-2 | 2019-07 to 2021-06 | 2021-07 to 2021-12 | Includes COVID |
| WF-3 | 2020-01 to 2021-12 | 2022-01 to 2022-06 | Recovery validation |
| WF-4 | 2020-07 to 2022-06 | 2022-07 to 2022-12 | Rate hike onset |
| WF-5 | 2021-01 to 2022-12 | 2023-01 to 2023-06 | High vol period |
| WF-6 | 2021-07 to 2023-06 | 2023-07 to 2023-12 | Transition test |
| WF-7 | 2022-01 to 2023-12 | 2024-01 to 2024-06 | Normalizing |
| WF-8 | 2022-07 to 2024-06 | 2024-07 to 2024-12 | Most recent OOS |

### Pass/Fail Criteria for Each OOS Window
- Profit factor > 1.2
- Recovery factor > 1.0
- Max drawdown < 15%
- At least 20 trades per OOS window
- Sharpe ratio > 0.5 (annualized)

### Walk-Forward Efficiency
- WFE = (OOS profit factor) / (IS profit factor)
- **Target**: WFE > 0.5 across all windows
- If WFE < 0.3 in any window, flag parameter instability

---

## 4. Parameter Optimization Ranges

**CRITICAL**: Keep ranges tight to prevent overfitting. Optimize no more than 5-6 parameters at a time.

### Primary Optimization Set (most impactful)
| Parameter | Min | Max | Step |
|-----------|-----|-----|------|
| InpSlopeThreshold | 3.0 | 8.0 | 1.0 |
| InpAlpha2 | 0.95 | 1.20 | 0.05 |
| InpPullbackPct | 1.0 | 2.5 | 0.25 |
| InpTP_Multiplier | 2.0 | 3.5 | 0.25 |
| InpRiskPercent | 0.50 | 1.25 | 0.25 |

### Secondary Optimization Set (fine-tuning)
| Parameter | Min | Max | Step |
|-----------|-----|-----|------|
| InpStructLookback | 3 | 8 | 1 |
| InpWickThreshold | 0.3 | 0.8 | 0.1 |
| InpTimeLimitBars | 30 | 80 | 10 |
| InpRSI_BuyThreshold | 50 | 60 | 2 |
| InpConfirmWindow | 3 | 8 | 1 |

### Parameter Stability Check
For each optimized parameter, test ±20% of optimal value. If performance degrades >30%, the parameter is **cliff-sensitive** and the strategy relies too heavily on it. Widen the acceptable range or reduce the parameter's influence.

---

## 5. Monte Carlo / Robustness Tests

### 5a. Trade Sequence Randomization
1. Export the trade list from the optimized backtest
2. Randomize the order of trades (1000 permutations)
3. Plot equity curves and drawdown distribution
4. **Pass criteria**: 95th percentile max DD < 20%, median return > 0

### 5b. Parameter Perturbation
1. Take the optimized parameter set
2. Apply random jitter: each parameter ±10% uniform noise
3. Run 100 perturbation sets
4. **Pass criteria**: >80% of perturbed runs remain profitable with PF > 1.0

### 5c. Execution Simulation
1. Add random slippage: 0-5 points per trade
2. Widen spread by 30-50%
3. Add random execution delay: 0-500ms
4. **Pass criteria**: Strategy remains profitable under all stress conditions

---

## 6. Stress Tests

### Spread Stress
| Test | Spread Modification |
|------|-------------------|
| Normal | Broker default |
| Elevated | +50% above normal |
| Crisis | 3x normal spread |
| **Pass** | PF > 1.0 under Elevated, breakeven or mild loss under Crisis |

### Slippage Stress
| Test | Slippage |
|------|----------|
| Normal | 0-2 points |
| Elevated | 3-10 points |
| Severe | 10-30 points |
| **Pass** | PF > 1.0 under Elevated |

### Market Condition Stress
| Test | Description |
|------|-------------|
| Flash crash | Test on 2019-01-03 JPY flash crash, 2022 GBP crisis |
| Low liquidity | Holiday periods (Christmas, NYE, Japan Golden Week) |
| Central bank events | Fed rate decisions, ECB meetings |

---

## 7. Backtest Summary Template

### CSV Headers for Results Tracking
```
TestID,Symbol,Period_Start,Period_End,IS_or_OOS,
Trades,WinRate%,ProfitFactor,Sharpe,MaxDD%,MaxDD_Duration,
RecoveryFactor,NetProfit,GrossProfit,GrossLoss,
AvgWin,AvgLoss,AvgRR,MaxConsecWins,MaxConsecLosses,
SlopeThreshold,Alpha2,PullbackPct,TP_Mult,RiskPct,
Notes
```

### Example Row
```
WF1-OOS,ALL,2021-01-01,2021-06-30,OOS,
47,55.3,1.64,0.82,8.3,23d,
1.92,2847.50,7234.80,-4387.30,
275.40,-165.40,1.67,6,3,
5.0,1.10,1.5,2.5,0.75,
"Clean OOS pass"
```

---

## 8. Forward-Test Protocol

### Paper Trading (Demo)
1. Deploy on demo account with realistic conditions
2. Run for minimum 3 months (90+ trading days)
3. Compare results against last OOS window
4. **Correlation check**: demo results should be within 1 standard deviation of backtest OOS distribution

### Micro-Live
1. After successful demo, deploy with 0.25% risk (quarter of intended)
2. Run for 1 month minimum
3. Monitor execution quality: slippage, fill rates, spread behavior
4. Validate that live fills match backtest assumptions

### Full Deployment
1. Scale to target risk (0.50–0.75%)
2. Weekly equity review
3. Monthly performance report vs. backtest expectations
4. Quarterly parameter re-optimization (if walk-forward suggests drift)

---

## 9. Red Flags — When to Stop

| Condition | Action |
|-----------|--------|
| Max DD exceeds 1.5x backtest max DD | Halt, investigate |
| Profit factor drops below 1.0 for 3+ months | Re-optimize or retire |
| Win rate drops >15% from backtest | Check market regime shift |
| Execution slippage consistently >5x expected | Change broker or execution method |
| Daily DD limit hit 3x in a month | Reduce risk, investigate cause |
| Sharpe ratio negative for 2+ months | Halt, full review |

---

## 10. MT5 Strategy Tester Settings

```
Expert:           SentinelFXEngine
Symbol:           EURUSD (any — EA manages all internally)
Period:           H1
Dates:            Custom (per walk-forward window)
Forward:          Custom (per OOS window)
Delays:           Random delay (for stress testing)
Modelling:        Every tick based on real ticks
Deposit:          10000 USD
Leverage:         1:100
Optimization:     Slow complete (or Genetic for initial scan)
Optimization criterion: Custom max (Recovery Factor preferred)
```

For multi-symbol testing, ensure all 4 symbols have tick history downloaded before running.

---

## 11. Recommended Schedule

| Week | Activity |
|------|----------|
| 1 | Download tick data, run baseline backtest on full period |
| 2 | Walk-forward optimization (WF-1 through WF-8) |
| 3 | Monte Carlo + parameter perturbation tests |
| 4 | Stress tests (spread, slippage, flash crash) |
| 5 | Parameter stability analysis, document results |
| 6 | Deploy to demo, begin forward test |
| 6-18 | Demo monitoring (minimum 3 months) |
| 19 | Micro-live deployment decision |
