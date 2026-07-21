# Riccati Finance

[![Contracts](https://github.com/winglock/riccati-finance/actions/workflows/contracts.yml/badge.svg)](https://github.com/winglock/riccati-finance/actions/workflows/contracts.yml)
[![Web](https://github.com/winglock/riccati-finance/actions/workflows/web.yml/badge.svg)](https://github.com/winglock/riccati-finance/actions/workflows/web.yml)

Riccati is an Arc-native fixed-yield and isolated-leverage protocol. An approved ERC-4626 yield
source is wrapped as a term market, each deposited position is split into principal token (PT) and
yield token (YT), PT can secure isolated USDC loans, and a bounded loop router can atomically repeat
the split-and-borrow path. YT is deliberately excluded from lending collateral in V1.

The name comes from the Riccati equation, a classical equation used in affine term-structure models
and modern work on risk-aware lending rates. It is the design reference for a protocol that joins
dated yield, credit, and explicitly bounded leverage; the contracts do not claim to implement a
Riccati interest-rate model.

> **Testnet V1 status:** the core contracts are deployed and source-verified on Arc Public Testnet,
> but remain in the deliberately safe `fresh-uninitialized` state. The safety module is paused and
> unbootstrapped, the Guardian Safe handoff is pending, and no term or lending market is active.
> This code has not been audited and must not be used with real funds or represented as mainnet-ready.

## Protocol shape

| Module | Purpose |
| --- | --- |
| `RiccatiSeriesFactory` | Allows reviewed ERC-4626 sources and creates fixed-maturity PT/YT markets. |
| `RiccatiTermMarket` | Splits yield-bearing USDC into PT and YT, harvests yield, and settles at maturity. |
| `RiccatiPairVault` | Wraps exactly one PT plus one YT without allowing unmatched YT into the pair. |
| `RiccatiCashflowMarket` | Splits deposited principal from a separately notified token cashflow; never lending collateral. |
| `RiccatiIsolatedLending` | Lends USDC against one PT market with isolated caps, oracle, LTV, and liquidation rules. |
| `RiccatiLoopRouter` | Executes a bounded leverage loop only for Safe-approved term and lending markets. |
| `RiccatiRFQSettlement` | Settles signed PT/YT orders without requiring a protocol-funded order book. |
| `RiccatiFeeController` | Applies 50/30/20 to USDC revenue and routes foreign-token revenue to the treasury conversion Safe. |
| `RiccatiSafetyModule` | Holds real USDC safety capital as non-transferable jFLOW shares with NAV-based cooldown exits. |

The contracts are non-upgradeable. Administrative actions are limited to explicit allowlists, fee
configuration within code caps, pauses, and risk limits. Core deployment assigns ownership directly
to the final admin Safe rather than the deployer.

## Arc Testnet V1 deployment

Network: Arc Public Testnet, chain ID `5042002`. Every core address below has deployed bytecode and
verified Solidity source on ArcScan.

| Core contract | Address |
| --- | --- |
| Safety Module | [`0xeD537bFa8d059894fd53f619ADBe236a423E4343`](https://testnet.arcscan.app/address/0xed537bfa8d059894fd53f619adbe236a423e4343) |
| Fee Controller | [`0x665a72C5EeEe2D3Ab6c5AD7dc4CF7d754f90cD57`](https://testnet.arcscan.app/address/0x665a72c5eeee2d3ab6c5ad7dc4cf7d754f90cd57) |
| Series Factory | [`0xf48250Bb09c1188884C78d76930D077476F1D439`](https://testnet.arcscan.app/address/0xf48250bb09c1188884c78d76930d077476f1d439) |
| RFQ Settlement | [`0xE3932f379502C137744284d56355DE14cF7EF009`](https://testnet.arcscan.app/address/0xe3932f379502c137744284d56355de14cf7ef009) |
| Loop Router | [`0x7954338369a2E91b48b372E50560C55FC4453497`](https://testnet.arcscan.app/address/0x7954338369a2e91b48b372e50560c55fc4453497) |
| Canonical USDC interface | [`0x3600000000000000000000000000000000000000`](https://testnet.arcscan.app/address/0x3600000000000000000000000000000000000000) |

| Provisioned governance role | Safe address |
| --- | --- |
| Protocol Admin | [`0x941b32e45029b2F9Fd481a3747618f71109FDa86`](https://testnet.arcscan.app/address/0x941b32e45029b2f9fd481a3747618f71109fda86) |
| Guardian | [`0xeb18E37E6722d38cf343715B0d7A2F4FB2555306`](https://testnet.arcscan.app/address/0xeb18e37e6722d38cf343715b0d7a2f4fb2555306) |
| Treasury | [`0xCd2775a59241bE4116999DB95808dD06139E782b`](https://testnet.arcscan.app/address/0xcd2775a59241be4116999db95808dd06139e782b) |
| Security Fund | [`0x03cafC16B4Aa7ef172Ff372c0e9285e51ab80e32`](https://testnet.arcscan.app/address/0x03cafc16b4aa7ef172ff372c0e9285e51ab80e32) |

These four testnet Safe v1.4.1 proxies currently share one signer and use a `1-of-1` threshold. They
are separate role addresses, not independent multisignature governance. In the fresh state, the RFQ
Settlement and Loop Router guardian still point to the Protocol Admin Safe; the provisioned Guardian
Safe has not been wired in. Distinct multi-owner signer sets and an executed guardian handoff are
required before any production or mainnet use.

The immutable public records include blocks, transaction hashes, runtime code hashes, constructor
configuration, and verification results:

- [Core deployment record](deployments/5042002-v1-core.json)
- [Role Safe deployment record](deployments/5042002-v1-role-safes.json)
- [SHA-256 checksums](deployments/SHA256SUMS)
- [Release provenance note](deployments/5042002-v1-PROVENANCE.md)

No term market, PT, YT, pair vault, oracle, isolated lending market, or cashflow market address is
listed because none has been activated for V1 yet.

## Run the app locally

Requirements: Node.js 22.13+, npm, and a browser wallet such as MetaMask.

```bash
git clone https://github.com/winglock/riccati-finance.git
cd riccati-finance
npm ci
cp .env.example .env
npm run dev
```

On Windows PowerShell, replace the `cp` command with:

```powershell
Copy-Item .env.example .env
```

Open [http://localhost:3000](http://localhost:3000) for the homepage,
[http://localhost:3000/app](http://localhost:3000/app) for the app, or
[http://localhost:3000/docs](http://localhost:3000/docs) for the protocol guide. Connecting a wallet
requests Arc Public Testnet automatically. Test USDC is available from the
[Circle faucet](https://faucet.circle.com); never use a mainnet key funded with material assets for
testnet work.

The checked-in example environment points the frontend only to the deployed V1 core. Market-specific
addresses are blank by design, so the app shows the honest pre-activation state rather than inventing
market data.

## Verify locally

Requirements: Node.js 22.13+, npm, and [Foundry](https://book.getfoundry.sh/getting-started/installation).

Run the complete offline release check:

```bash
npm ci
npm run verify:local
```

This validates configuration, formats and compiles Solidity, runs unit/fuzz/invariant and Safe-batch
tests, regenerates frontend contract artifacts, type-checks and lints the app, builds the production
bundle, and tests the rendered pages.

Verify the live Arc RPC and the deployed core independently:

```bash
cp .env.example .env
npm run verify:live
```

Deployment simulations require an explicit deployer address and all four role Safe addresses; the
public `.env.example` intentionally leaves those operator-specific fields blank. Read
[the deployment runbook](docs/DEPLOYMENT.md) before configuring a simulation or using any broadcast
command. Never put a private key, keystore password, or seed phrase in `.env`, a command line, shell
history, this repository, an issue, a pull request, or chat.

## Network

- Chain ID: `5042002` (`0x4cef52`)
- RPC: `https://rpc.testnet.arc.network`
- Explorer: [testnet.arcscan.app](https://testnet.arcscan.app)
- USDC ERC-20 interface: `0x3600000000000000000000000000000000000000`
- CCTP V2 domain: `26`

Arc native USDC uses 18-decimal native precision, while the ERC-20 interface uses 6 decimals over
the same underlying balance. Riccati contract amounts, caps, balances, and UI values use only the
**6-decimal ERC-20 interface**.

## Documentation

- [Arc network integration](docs/ARC-NETWORK.md)
- [Protocol economics and revenue](docs/ECONOMICS.md)
- [Required public inputs](docs/INPUT-CHECKLIST.md)
- [Testnet deployment runbook](docs/DEPLOYMENT.md)
- [Operations and incident response](docs/OPERATIONS.md)
- [Mainnet readiness gate](docs/MAINNET-CHECKLIST.md)
- [Deployment artifact policy](deployments/README.md)
- [Security policy](SECURITY.md)

Protocol defaults live in `config/protocol.json`; network metadata is split between
`config/arc-testnet.json` and an intentionally empty `config/arc-mainnet.json`.
