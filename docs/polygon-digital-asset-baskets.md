# Polygon digital-asset basket integration

This branch starts Polygon PoS integration for the Reserve Protocol fork.

## Scope and preserved Reserve mechanics

The integration is intended to preserve the existing Reserve components and their responsibilities:

- `AssetRegistry`: allowlisted token and price plugins
- `BasketHandler`: basket composition and collateral selection
- `BackingManager`: custody of backing ERC-20 balances and rebalancing
- `Broker`: execution of trades through configured trading plugins
- `RToken`: issuance and redemption against the configured basket

The BackingManager remains the custody location for basket backing. This work does not replace Reserve issuance, redemption, basket management, or governance with a separate vault design.

## Existing token and pricing abstractions

The existing `Asset` plugin already wraps an `IERC20Metadata`, reads its decimals and balance, and obtains a USD-of-account (UoA) price from a Chainlink AggregatorV3 feed. This is the natural base for ERC-20 assets.

The existing `SelfReferentialCollateral` is documented for unpegged assets such as WETH. It is not automatically a safe generic collateral adapter for every volatile token: collateral status, drawdown/default policy, oracle quality, and recovery behavior must be explicitly reviewed for each asset class before it is eligible for a basket.

## Polygon network

- Network: Polygon PoS
- Chain ID: 137
- RPC environment variable: `POLYGON_RPC_URL`
- Mainnet RPC env: `POLYGON_RPC_URL`
- Testnet: Polygon Amoy, chain ID 80002, env `POLYGON_AMOY_RPC_URL`
- Amoy example endpoint: `https://rpc-amoy.polygon.technology`
- Mainnet example endpoint: `https://polygon-bor-rpc.publicnode.com`

Set `POLYGON_RPC_URL` to an RPC endpoint you operate or trust before running deployment or fork tests. The public endpoint in `.env.example` is a convenience default, not a production reliability guarantee.

## Oracle-backed asset universe (production acceptance criteria)

The initial target universe requested for Polygon PoS is:

| Asset label | Intended exposure | Oracle/configuration requirement | Status |
| --- | --- | --- | --- |
| WXRP | Wrapped XRP representation on Polygon | Verify the exact canonical Polygon token contract and a suitable XRP/USD source or independently validated composite | Pending verification |
| WBTC | Bitcoin-backed wrapped ERC-20 | Verify canonical Polygon contract and BTC/USD pricing path | Pending verification |
| WETH | Wrapped Ether | Verify canonical Polygon contract and ETH/USD feed | Pending verification |
| DAI | DAI stablecoin | Verify canonical Polygon contract and DAI/USD pricing; do not hardcode $1 | Pending verification |
| USDC | USDC representation on Polygon | Distinguish native USDC from bridged USDC.e; verify contract and USDC/USD pricing | Pending verification |
| POL | Polygon ecosystem token | Verify canonical POL contract and POL/USD pricing; do not silently substitute legacy MATIC | Pending verification |
| XAUt0 | User-requested tokenized-gold representation | Confirm exact token identity/contract and an appropriate gold-linked price methodology; do not assume an XAUt0/USD feed exists | Pending verification |

This list is the starting allowlist, not a claim that every named token currently has a direct Chainlink feed on Polygon. Feed availability must be checked against the official network-specific feed directory at implementation time. Where a direct feed is unavailable, an asset must remain disabled until an alternative oracle path is justified, independently checked, and covered by explicit risk limits. A market-price feed, an exchange-rate feed, and a token redemption-rate feed are not interchangeable.

### Rules for admitting additional Polygon assets

“Other reputable Polygon assets” means a governed, curated allowlist, not automatic acceptance of every ERC-20 or every token with a market price. Each candidate must pass all of these checks before it can enter a basket:

- Exact chain ID and canonical token contract verified; bridged/wrapped variants are treated as distinct assets.
- Oracle source, quote denomination, decimals, heartbeat, maximum staleness, and round validity verified on-chain.
- Positive price and bounded deviation checks; stale, incomplete, or invalid oracle data must fail closed for issuance and basket changes.
- Polygon PoS sequencer/chain-health protections and appropriate recovery/grace behavior.
- Sufficient on-chain liquidity and executable trading routes for the BackingManager, with slippage and concentration limits.
- Asset-specific collateral status, default thresholds, and governance approval.
- Tests covering price changes, stale feeds, feed failure, depeg events, issuance, redemption, and rebalancing.

A token is not production-eligible merely because a feed exists. Chainlink's own guidance distinguishes market-pricing risk categories and warns that custom or single-source feeds have different risk profiles. Feed decimals must be read from each proxy rather than assumed. See the [official Polygon feed directory](https://docs.chain.link/data-feeds/price-feeds/addresses?network=polygon), [feed selection guidance](https://docs.chain.link/data-feeds/selecting-data-feeds), and [feed consumption guidance](https://docs.chain.link/docs/consuming-data-feeds).

## Required work before production

1. Use Reserve's existing `SelfReferentialCollateral` for unpegged ERC-20s with a direct UoA/token Chainlink feed. Do not fork its collateral-status implementation without a specific, audited need.
2. Add Polygon oracle-feed configuration with feed decimals, heartbeat/timeout, stale-price behavior, and asset-specific error bounds.
3. Configure and test Polygon-compatible trading plugins and liquidity routes used by BackingManager rebalancing.
4. Add deployment scripts and integration tests on Polygon Amoy (chain ID 80002) before any mainnet deployment.
5. Verify basket valuation, issuance, redemption, and rebalancing against actual token balances and oracle prices.
6. Run the full Solidity test suite, static analysis, and independent security review.

## NAV definition

For a basket-backed RToken, a useful reporting NAV is:

`NAV per RToken = marked-to-market value of backing assets / RToken total supply`

The implementation must define the unit of account, price freshness rules, treatment of liabilities/RSR and pending trades, and rounding. This reporting metric must not silently replace Reserve's existing basket-unit and redemption accounting.

## Status

Implemented in this branch:
- Polygon PoS Hardhat network (chain ID 137)
- Polygon Amoy Hardhat network (chain ID 80002)
- Polygon RPC environment variables for mainnet and Amoy
- Polygon included in the repository's fork-network configuration
- Existing `SelfReferentialCollateral` test extended to exercise realistic volatile-token price levels ($2,000 to $2,200) without peg-default assumptions (not yet executed)
- Read-only `RTokenNAV` lens for low/high basket backing value per RToken, including open-trade sell amounts
- NAV unit tests for initial basket valuation and oracle repricing (not yet executed)

Not yet implemented or verified:
- Polygon-specific oracle deployments/configuration
- Polygon trading-plugin deployments and liquidity configuration
- Token-specific oracle, liquidity, concentration, and risk parameterization
- NAV lens compilation and test execution
- Successful compilation and execution of the expanded collateral tests
- Polygon deployment scripts, feed addresses, trading-plugin deployments and liquidity configuration
- Deployed contracts

No production deployment has been performed.
