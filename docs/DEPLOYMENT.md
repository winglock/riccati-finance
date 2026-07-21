# Arc Public Testnet deployment runbook

This runbook separates deployment from activation. Deployments create code owned by the final admin multisig; later Safe batches approve a test yield source and activate individual markets. Every command without `:broadcast` is a read/simulation command.

## 1. Freeze and verify the release

Create a tagged commit and record its hash. From a clean checkout:

```bash
npm ci
npm run contracts:config:check
npm run contracts:safe-batch:test
forge fmt --check contracts script
forge build
forge test -vv
npm run build
npm run contracts:config:check:rpc
```

Stop if the RPC reports a chain other than `5042002`, the ERC-20 interface is not 6 decimals, tests are not green, or the Arc status page reports an incident.

Copy `.env.example` to `.env` and fill only public addresses/parameters. Keep `EXPECTED_CHAIN_ID=5042002`, the official USDC address, `ENFORCE_ROLE_SEPARATION=true`, `ENFORCE_ROLE_CONTRACTS=true`, `ALLOW_UNPUBLISHED_NETWORK=false`, and `WRITE_DEPLOYMENT=false` during simulations. The broadcast script rejects role addresses without deployed multisig bytecode.

## 2. Configure the signer safely

Do not put a private key in `.env`, a command line, shell history, or chat. Import it into Foundry's encrypted keystore on the deployment workstation:

```bash
cast wallet import riccati-deployer --interactive
cast wallet address --account riccati-deployer
```

The scripts retain `DEPLOYER_PRIVATE_KEY` only for a locked CI job that injects it directly as a process secret. It must never be written to `.env` or a repository/CI configuration file. Local simulations and broadcasts use `DEPLOYER_ADDRESS` plus the encrypted keystore or a hardware-backed signer.

Confirm the second command exactly matches `DEPLOYER_ADDRESS`. Fund that public address from the [Circle faucet](https://faucet.circle.com) and keep enough USDC for all deployment gas. Hardware/remote signers may be substituted if the local Foundry version supports the full scripted broadcast flow.

## 3. Deploy the four role Safes

Use a separate `SAFE_OWNER_ADDRESS`; it must not equal `DEPLOYER_ADDRESS`. The script uses the
Safe v1.4.1 contracts officially registered for Arc Testnet and creates four distinct 1/1 SafeL2
proxies for `PROTOCOL_ADMIN`, `GUARDIAN`, `TREASURY`, and `SECURITY_FUND`:

```bash
npm run contracts:deploy:role-safes
npm run contracts:deploy:role-safes:broadcast
```

Verify all four transaction receipts, then independently check each proxy has bytecode,
`masterCopy() == 0x29fcB43b46531BcA003ddC8FCB67FFE91900C762`, `VERSION() == "1.4.1"`,
`getOwners() == [SAFE_OWNER_ADDRESS]`, threshold `1`, and the canonical fallback handler. Put the
four resulting addresses into the role variables before simulating the core. A partial four-call
broadcast must be resumed from its Foundry broadcast record; do not restart deterministic CREATE2
deployment from transaction one. The 1/1 setup is for testnet operations only. Use independently
controlled, multi-owner, multi-signature Safes for mainnet.

## 4. Simulate the core

```bash
npm run contracts:deploy:arc
```

Review the simulated addresses and constructor settings. The expected graph is:

- every core `owner()` equals `PROTOCOL_ADMIN`;
- the safety module asset is official Arc USDC;
- all revenue-producing modules point to `RiccatiFeeController`;
- the fee controller points to the safety module, treasury, and security fund, and its immutable `accountingAsset` equals the safety module's USDC asset;
- shares are exactly 50% / 30% / 20%;
- the deployer is not an owner or fee recipient.

Have the independent release verifier repeat the simulation from the frozen commit.

## 5. Broadcast the core

Keep `WRITE_DEPLOYMENT=false` until the broadcast record has been checked. Run:

```bash
npm run contracts:deploy:arc:broadcast
```

The encrypted keystore prompts locally. Do not copy its password into a shell history or CI log.
The Solidity script executes against a fork before Foundry sends the transactions, so a JSON file
written during that execution is provisional, not proof of a successful broadcast. Treat
`broadcast/DeployRiccati.s.sol/5042002/run-latest.json` plus independent RPC receipts as the source
of truth. Only after all five receipts have status `1` and every runtime invariant passes should an
operator finalize `deployments/5042002.latest.json` with the real blocks, hashes, compiler settings,
and runtime code hashes.

Verify runtime state against a separate RPC:

```bash
npm run contracts:deployment:verify -- deployments/5042002.latest.json
```

Do not continue if any owner, bytecode, fee route, fee cap, split, asset, or chain invariant differs.

The fresh-state verifier also requires the safety module to be unbootstrapped with deposits paused and the RFQ/Loop guardians to equal the admin temporarily. This is a safe deployment state, not an activated protocol.

## 6. Initialize guardians and real-USDC safety capital

Fund the admin Safe with at least the reviewed bootstrap amount. The contract minimum is 100 USDC (`100000000` raw units). Set `INCLUDE_CORE_INITIALIZATION=true`, `SAFE_ADDRESS=PROTOCOL_ADMIN`, `GUARDIAN`, and `SAFETY_BOOTSTRAP_ASSETS`, then generate the batch:

```bash
npm run contracts:safe-batch
```

The batch must contain exactly five ordered calls:

1. `LoopRouter.setGuardian(GUARDIAN)`
2. `RFQSettlement.setGuardian(GUARDIAN)`
3. `USDC.approve(SafetyModule, seedAssets)`
4. `SafetyModule.bootstrap(seedAssets)`
5. `SafetyModule.setDepositsPaused(false)`

Bootstrap transfers actual USDC from the Safe and mints the initial jFLOW shares permanently to the dead holder. Verify Safe balance, raw 6-decimal amount, every target, and calldata before execution. After execution, set `INCLUDE_CORE_INITIALIZATION=false` and run:

```bash
npm run contracts:deployment:verify:initialized -- deployments/5042002.latest.json
```

This second phase requires the independent guardian on RFQ/Loop, successful bootstrap, at least 100 locked shares in 6-decimal units, and open safety deposits. Never unpause before bootstrap.

## 7. Deploy and approve the test yield source

`MockYieldVault` is a test harness that can receive donated yield and simulate owner-controlled loss. It is not a production vault.

```bash
npm run contracts:deploy:test-yield
npm run contracts:deploy:test-yield:broadcast
```

Record its public address as `YIELD_SOURCE_ADDRESS`. Generate a Safe transaction-builder batch:

```bash
npm run contracts:safe-batch
```

At this stage the batch should contain only `SeriesFactory.setYieldSourceAllowed(source, true)`. Import the JSON into the admin Safe, decode the calldata independently, confirm the target factory from the core artifact, and collect the configured threshold. After execution, read `isYieldSourceAllowed(source)` through a second RPC.

## 8. Simulate and deploy one canary market

Fill every market field in `.env`. Maturity and borrow cutoff are UTC Unix seconds. Supply, borrow, and safety caps are raw 6-decimal USDC units. Example: `100,000 USDC = 100000000000`.

```bash
npm run contracts:deploy:market
npm run contracts:deploy:market:broadcast
```

The script refuses an unapproved or non-USDC source and creates the term market, PT/YT, paired PT+YT vault, PT oracle, and isolated lending market. Save `deployments/5042002.market.latest.json` and verify every emitted address has bytecode.

Verify the complete fresh market graph and every risk parameter:

```bash
node --env-file-if-exists=.env scripts/verify-market.mjs deployments/5042002.market.latest.json
```

Set `TERM_MARKET_ADDRESS` and `LENDING_MARKET_ADDRESS` from that artifact. Generate the second Safe batch:

```bash
npm run contracts:safe-batch
```

It should contain exactly:

1. `TermMarket.setGuardian(GUARDIAN)`
2. `LoopRouter.setMarketAllowed(termMarket, true, true)`
3. `LoopRouter.setMarketAllowed(lendingMarket, false, true)`
4. optionally `SafetyModule.setMarketCoverLimit(lendingMarket, limit)` when the reviewed limit is non-zero

The Safe signers must compare targets, decoded arguments, and raw calldata to the release artifact. Run a zero/very-small-cap canary before raising limits.

After Safe execution, the activated phase additionally verifies the final guardian and both LoopRouter allowlists:

```bash
node --env-file-if-exists=.env scripts/verify-market.mjs deployments/5042002.market.latest.json --activated
```

## 9. Optional standalone cashflow market

Set distinct `CASHFLOW_PRINCIPAL_ASSET` and `CASHFLOW_REWARD_TOKEN`, plus notifier, fee-controller recipient, maturity, label, and reviewed fee. Neither asset has a default. Simulate and broadcast:

```bash
npm run contracts:deploy:cashflow
npm run contracts:deploy:cashflow:broadcast
```

Set `CASHFLOW_MARKET_ADDRESS` to the result and generate a Safe batch containing only `CashflowMarket.setGuardian(GUARDIAN)`. After that batch is executed and verified, set the frontend's `NEXT_PUBLIC_RICCATI_CASHFLOW_MARKET_ADDRESS` to the same address and rebuild/redeploy the app. Leave the public value blank before activation so the UI shows the deployment-state notice rather than exposing an incomplete market. The notifier must transfer a reward token before calling `notifyReward`; an offchain or forecast cash flow is not onchain yield. Never add this market to the lending/loop allowlist.

## 10. Verify source and run smoke tests

Verify all deployed contracts at [ArcScan contract verification](https://testnet.arcscan.app/contract-verification). ArcScan's Blockscout verifier supports Solidity `0.8.28`, Cancun EVM settings, standard JSON input, multipart, flattened source, and Sourcify. Use the exact frozen sources and `foundry.toml` settings (`optimizer=500`, `via_ir=true`, `evm_version=cancun`) plus exact constructor arguments from the broadcast artifact.

Smoke-test with separate wallets and small amounts:

- deposit into the mock source, split, merge, transfer PT/YT, donate yield, harvest, and claim;
- settle maturity on a short dedicated test series and redeem PT;
- lend USDC, supply PT, borrow, repay, withdraw, and liquidate an intentionally unhealthy account;
- open a one-step loop, then multiple bounded steps, prove `maximumAddedDebtAssets` protection, and repay;
- fill and cancel RFQ orders, including one-use maker nonce, signed `maxFeeBps`, replay, expiry, slippage, and wrong-chain signatures;
- realize lending fee shares, call `distribute`, and reconcile either exact USDC 50/30/20 transfers or the single treasury-conversion transfer for a non-USDC token;
- pause every independently pausable path and prove the intended exit/repay paths still work.

Only after smoke tests and monitoring are green should the Safe raise canary caps. Testnet deployment is not an audit or authorization for mainnet.
