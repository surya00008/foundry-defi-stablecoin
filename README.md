## Decentralized Stablecoin (DSC)

Foundry-powered implementation of an over-collateralized, USD-pegged stablecoin inspired by MakerDAO. The core goals:

- Exogenous collateral only (WETH, WBTC) with health-factor based borrowing limits.
- Algorithmic mint/burn logic with liquidation incentives.
- Deterministic testing (unit, fuzz, invariants) to keep the protocol solvent at all times.

## Project Layout

| Path                              | Description                                                                        |
| --------------------------------- | ---------------------------------------------------------------------------------- |
| `src/DecentralizedStableCoin.sol` | ERC20-compatible DSC token with owner-only mint/burn hooks (owned by `DSCEngine`). |
| `src/DSCEngine.sol`               | Core risk engine: deposit, mint, redeem, liquidate, and view helpers.              |
| `src/libraries/OracleLib.sol`     | Chainlink oracle helper that halts the system if prices turn stale.                |
| `script/DeployDSC.s.sol`          | Forge script that deploys DSC, DSCEngine, and helper config per network.           |
| `test/unit`                       | Deterministic unit tests covering edge cases (health factor, mint limits, etc.).   |
| `test/Fuzz`                       | Stateful fuzz + invariant suites using a custom handler.                           |
| `test/mocks`                      | Lightweight ERC20 + Chainlink mocks for local testing.                             |

## Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation) (forge ≥ 0.2.0 recommended).
- `just`/`make` not required, all commands below use Forge directly.
- `foundryup` to stay current.

After cloning:

```bash
forge install
forge build
```

## Scripts

```bash
# Deploy using the helper config (defaults to Anvil settings)
forge script script/DeployDSC.s.sol:DeployDSC \
	--rpc-url $RPC_URL \
	--private-key $PRIVATE_KEY \
	--broadcast
```

## Testing & Quality Gates

```bash
# Unit + fuzz + invariant suites
forge test

# Focused invariant selection
forge test --mc Invariants

# Stateful handler invariant details
forge test --mt invariant_protocolMustHaveMoreValueThanTotalSupply -vv

# Coverage (requires lcov installed)
forge coverage

# Static format check
forge fmt
```

## Useful Addresses & Parameters

- `HelperConfig.s.sol` exposes per-network feeds + collateral addresses.
- `DSCEngine` constants (liquidation threshold, bonus, precision factors) live inline for transparency.
- Chainlink price feeds are resolved via the remapping `@chainlink/contracts=lib/chainlink-brownie-contracts/contracts`.

## Contributing

1. Run `forge fmt` before committing.
2. Ensure `forge test --mc Invariants` passes; fuzz regressions often show up there first.
3. Add/extend tests alongside any protocol modifications (especially around liquidation or mint limits).

## Troubleshooting

- **Missing Chainlink imports**: run `forge install` to fetch submodules or confirm `remappings.txt` is present.
- **Invariant failures**: inspect `out/test/Fuzz/.../invariant_failed.json` for the minimized sequence, then reproduce using the handler and seed emitted by Forge.
- **Price feed staleness**: `OracleLib` intentionally reverts after 3 hours without an update; update mocks in `Handler.updateCollateralPrice()` during tests if needed.

## References

- [Foundry Book](https://book.getfoundry.sh/)
- [MakerDAO Whitepaper](https://makerdao.com/en/whitepaper/)
- [Chainlink Data Feeds](https://docs.chain.link/data-feeds/price-feeds)
