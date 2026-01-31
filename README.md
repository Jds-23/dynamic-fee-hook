# Dynamic Fee Hook for Uniswap V4

A directional fee hook that discounts trades moving the pool toward price efficiency and penalizes trades that push it further into an inefficient state.

## The Problem: Impermanent Loss

Impermanent loss is the difference in value between holding tokens versus providing them as liquidity in an AMM. It occurs when token prices diverge from the initial ratio at which liquidity was provided, causing LPs to end up with more of the depreciated token and less of the appreciated one. In effect, LPs "sell low" as arbitrageurs exploit price differences between the AMM and external markets. While some impermanent loss is inherent to constant-function AMMs, excessive arbitrage activity amplifies these losses significantly. The goal of this hook is to reduce losses from informed traders (arbitrageurs) while keeping pools competitive for regular users.

## AMM Price Inefficiency & Competitiveness

AMM liquidity can be visualized as an implicit order book: concentrated liquidity positions at different price ranges act like limit orders, with denser liquidity near the current price. Unlike traditional order books where large orders can be split into smaller pieces executed over time, large AMM trades execute atomically against the full liquidity curve, causing significant price impact.

Swap fees create a bid-ask spread around the pool's price. For example, a 30 bps fee means buyers pay at `P + f` and sellers receive at `P - f`, where `P` is the pool price and `f` is the fee. After an arbitrageur corrects a price discrepancy, the pool gets "stuck" at the new price with this spread around it. The arbitrageur only profits when the external price deviation exceeds the swap fee—otherwise the trade isn't worth executing.

A key difference from centralized exchanges is that order books can shift the spot price through limit orders, allowing passive price discovery. AMMs have no such mechanism; they rely exclusively on traders to move the price. This creates a fundamental asymmetry: the pool cannot update its price until someone pays the fee to trade against it.

The result is that uninformed traders systematically get worse prices. Small retail trades occur at prices that may already be stale, while large trades are dominated by arbitrageurs who have better information about the true market price. This "toxic order flow" problem means LPs disproportionately trade against well-informed counterparties who extract value from the pool, rather than against uninformed traders where the LP earns the spread.

## Building a Low-Toxicity AMM

Toxic order flow refers to trades where the counterparty has superior information—typically arbitrageurs exploiting price discrepancies. These trades cause higher LP losses because the arbitrageur's profit comes directly from the LP's position. The goal is to incentivize trades that restore pool efficiency while discouraging trades that push it further from equilibrium.

This hook implements Alex Nezlobin's Directional Fee concept. The key insight is that after a price move, the pool is in a "stuck" state—its price has shifted but it cannot passively correct itself. Trades that **reverse** this recent price movement help restore the pool toward efficiency. Trades that **continue** the recent price movement push the pool further into an inefficient state.

The mechanism is simple: track the price movement since the last block, then adjust fees asymmetrically based on trade direction. Trades that continue the recent price trend pay a higher fee (penalty): `BASE_FEE + c * Δ`. Trades that reverse the trend pay a lower fee (discount): `BASE_FEE - c * Δ`. Here, `Δ` is the price change magnitude and `c` is a sensitivity coefficient.

In Nezlobin's simulations, this approach achieved 13.1% reduced LP losses while simultaneously increasing fee revenue by 9.2%. The hook incentivizes efficiency-restoring trades while penalizing trades that compound price inefficiency.

## Implementation Details

The hook (`src/TheHook.sol`) addresses three key challenges:

### 1. Block Detection

The hook needs to know when a new block starts to recalculate the fee delta. It uses `block.number` compared against a `poolToLastUpdatedBN` mapping. On the first swap of each new block, it updates the fee parameters based on price changes from the previous block.

### 2. Price Tracking

Each pool's `sqrtPriceX96` is stored in `poolToPrvSqrtPriceX96`. At the start of each block, the hook calculates the absolute difference between the current and previous price, storing the magnitude in `poolToCurrentFeeDelta` and the direction (+1 for price increase, -1 for decrease) in `poolToCurrentFeeDeltaSign`.

### 3. Fee Calculation

The fee adjustment is calculated as:

```
feeDelta = (MULTIPLIER * sqrtPriceDelta) / MULTIPLIER_DIVISOR
```

With default values, `c = 7500 / 1000000 = 0.75%`. The delta is capped at `BASE_FEE` to prevent underflow when subtracting from the base fee.

For each swap:
- If the trade continues the recent price direction → `fee = BASE_FEE + feeDelta` (penalty: pushes toward inefficiency)
- If the trade reverses the recent price direction → `fee = BASE_FEE - feeDelta` (discount: restores efficiency)

## Configuration

| Parameter | Value | Description |
|-----------|-------|-------------|
| `BASE_FEE` | 3000 | Base fee of 0.3% |
| `MULTIPLIER` | 7500 | Fee adjustment coefficient |
| `MULTIPLIER_DIVISOR` | 1000000 | Divisor for coefficient (effective c = 0.75%) |

**Required**: Pools using this hook must be initialized with `LPFeeLibrary.DYNAMIC_FEE_FLAG` set in the fee parameter.

## Usage

### Build

```shell
forge build
```

### Test

```shell
forge test
```

### Deploy

See `script/DeployTheHook.s.sol` for deployment configuration.

## References

- [Nezlobin, A. - Directional Fees](https://twitter.com/0x94305/status/1674857993740111872)
- [Uniswap V4 Hooks Documentation](https://docs.uniswap.org/contracts/v4/concepts/hooks)
