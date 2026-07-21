# Arc network integration

Last reviewed: 2026-07-19. Arc Public Testnet is the only currently live public Arc network. Private Mainnet and Public Mainnet remain upcoming, so every Arc mainnet field in this repository is deliberately `null`.

## Canonical testnet values

| Field | Value |
| --- | --- |
| Chain ID | `5042002` / `0x4cef52` |
| HTTP RPC | `https://rpc.testnet.arc.network` |
| WebSocket RPC | `wss://rpc.testnet.arc.network` |
| Explorer | `https://testnet.arcscan.app` |
| Gas tracker | `https://testnet.arcscan.app/gas-tracker` |
| Status | `https://status.arc.io` |
| Faucet | `https://faucet.circle.com` |
| USDC ERC-20 | `0x3600000000000000000000000000000000000000` |
| CCTP V2 domain | `26` |

`config/arc-testnet.json` is the repository source of truth. Run `npm run contracts:config:check:rpc` before every deployment window; it checks the RPC chain ID, USDC bytecode, symbol, and ERC-20 decimals.

## USDC representation

Arc exposes one USDC balance through two interfaces:

- native balance and gas use 18-decimal native precision;
- the optional ERC-20 interface uses 6 decimals and supplies `approve`, `allowance`, and `transferFrom`;
- both interfaces change the same underlying balance.

Riccati uses the ERC-20 address for every contract interaction and treats all raw USDC amounts as 6 decimals. For example, `1,000 USDC = 1_000_000_000` raw units. Do not rescale an ERC-20 value to 18 decimals, add native and ERC-20 balances, or index both native movements and the corresponding USDC `Transfer` events as separate economic transfers.

Gas estimation must leave a native USDC runway in the deployer and operational wallets. A max deposit button must reserve enough balance for the user's next transaction.

## Official contracts

The full checked list is in `config/arc-testnet.json`. Core integrations are:

- CCTP V2 TokenMessenger: `0x8FE6B999Dc680CcFDD5Bf7EB0974218be2542DAA`
- CCTP V2 MessageTransmitter: `0xE737e5cEBEEBa77EFE34D4aa090756590b1CE275`
- CCTP V2 TokenMinter: `0xb43db544E2c27092c107639Ad201b3dEfAbcF192`
- Gateway Wallet: `0x0077777d7EBA4688BDeF3E311b846F25870A19B9`
- Gateway Minter: `0x0022222ABE238Cc2C7Bb1f21003F0a260052475B`
- Permit2: `0x000000000022D473030F116dDEE9F6B43aC78BA3`

Optional testnet assets are EURC at `0x89B50855Aa3bE2F677cD6303Cec089B5F319D72a` and USYC at `0xe9185F0c5F296Ed1797AaE4238D26CCaBEadb86C`. USYC is permissioned and its Teller (`0x9fdF14c5B14173D74C08Af27AebFf39240dC105A`) is an issuance/redemption path, not an automatically approved ERC-4626 Riccati yield source. v0 uses `MockYieldVault` on testnet until a production ERC-4626 adapter has been reviewed.

## Arc-specific engineering rules

- `PREVRANDAO` returns zero. Never use it for pricing, ordering, lotteries, salt generation, or security randomness.
- Blob transactions are not supported. Keep deployment and user flows on ordinary EVM transactions.
- Consecutive blocks can share a timestamp. Treat time as non-decreasing, not strictly increasing.
- Arc native USDC movement has network-specific event behavior. Reconcile state from the ERC-20 interface and deduplicate indexed transfers.
- Local Anvil tests do not reproduce Arc's stablecoin-native behavior. Always run an Arc fork or public-testnet smoke suite before a release.
- The browser-facing `NEXT_PUBLIC_ARC_RPC_URL` must remain an unauthenticated public or rate-limited endpoint because every `NEXT_PUBLIC_*` value is public. Production backends and keepers should use authenticated primary/secondary providers through server-side secret stores, circuit breaking, and health checks; a credentialed browser RPC requires a server-side proxy and must never be embedded in the client bundle.
- One committed block is deterministically final on Arc, but indexers should still wait for the receipt and one confirmation before reflecting irreversible state.

Official references: [RPC endpoints](https://docs.arc.io/arc/references/rpc-endpoints), [contract addresses](https://docs.arc.io/arc/references/contract-addresses), [stablecoin-native model](https://docs.arc.io/arc/concepts/stablecoin-native-model), [EVM differences](https://docs.arc.io/arc/references/evm-differences), [gas and fees](https://docs.arc.io/arc/references/gas-and-fees), and [deployment model](https://docs.arc.io/arc/concepts/deployment-model).
