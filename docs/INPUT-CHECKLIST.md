# Inputs required from the operator

This checklist describes the reviewed configuration required before activation or mainnet. The
current Testnet V1 role Safes are explicitly temporary `1-of-1` proxies sharing one signer; see the
fresh-state warning and deployed addresses in the repository README.

Only send **public addresses and public configuration** to the implementation team. Never send a seed phrase, private key, Safe signer key, hardware-wallet recovery phrase, RPC credential, DNS account password, or API secret in chat.

## Required before the first testnet broadcast

- `DEPLOYER_ADDRESS`: a fresh deployment address funded from the Circle Arc faucet. Import its key locally into an encrypted Foundry keystore; the key itself is not an input to the team.
- `PROTOCOL_ADMIN`: final Arc-compatible admin multisig, recommended 3-of-5.
- `GUARDIAN`: separate incident-response multisig, recommended 2-of-3.
- `TREASURY`: operations multisig, recommended 2-of-3.
- `SECURITY_FUND`: independent audit/bug-bounty/incident multisig, recommended 2-of-3.
- Confirmed multisig signer list, threshold, backup signer procedure, and one successful test transaction on chain. Share only the Safe addresses and transaction hash.
- A named release approver and an independent person who verifies chain ID, bytecode, constructor inputs, and Safe calls before signatures are collected.
- At least 100 real testnet USDC in the admin Safe for the safety-module bootstrap. This seed is minted as permanently locked jFLOW shares; budget gas separately.

The deployer must be different from every role address. Prefer distinct role contracts even when some testnet signers overlap. The core constructors assign the final admin directly, so there is no post-deploy ownership handoff to forget.

## Required before creating the first market

- Reviewed ERC-4626 `YIELD_SOURCE_ADDRESS`. For v0 testnet this is the test-only `MockYieldVault`; it is forbidden in mainnet config.
- UTC maturity Unix timestamp, more than 7 days away and no more than 730 days away.
- Borrow cutoff Unix timestamp before maturity.
- Supply and borrow caps in raw 6-decimal USDC units.
- Maximum LTV, liquidation LTV, liquidation bonus, oracle max delay, initial PT discount, interest curve, origination fee, and reserve factor.
- Safety cover limit in raw 6-decimal USDC units, or an explicit decision to start at zero.
- Seed liquidity and test accounts for lender, borrower, liquidator, RFQ maker/taker, keeper, and negative-path testing.

For a standalone cashflow PT/YT market also provide distinct principal/reward token addresses, notifier address, maturity, label, and cashflow fee. No asset is assumed by default, and this market must not be enabled as lending collateral or in the LoopRouter. Its public frontend address stays blank until the admin Safe has assigned the guardian and the deployment has been verified.

Recommended canary defaults are intentionally conservative: 60% max LTV, 70% liquidation threshold, 5% liquidation bonus, 5 bps origination fee, 10% reserve factor, and small caps. These are engineering defaults, not a risk certification; an independent economic/risk review must approve the actual values.

## Required for riccati.finance

- Registrar/DNS owner confirmation and who can approve DNS changes.
- Hosting account/project, production and preview environment ownership, and deploy access.
- Public production URL (`https://riccati.finance`) and whether `www.riccati.finance` redirects to the apex.
- The browser-facing `NEXT_PUBLIC_ARC_RPC_URL` must be an unauthenticated public or rate-limited URL with no credential; every `NEXT_PUBLIC_*` value is shipped to users. Managed RPC credentials belong only in a future server-side proxy, keepers, or other non-browser services and must be injected directly through their secret stores.
- Wallet/connectivity project IDs entered directly in the hosting secret store, if the selected wallet stack requires them.
- Public support, status, terms, privacy, risk-disclosure, and security-contact URLs.
- Error monitoring and uptime monitoring destinations; invitation or secret tokens must be entered by the owner, not pasted into chat.

## Mainnet-only inputs

Do not provide guessed Arc mainnet values. The implementation resumes only after Arc publishes chain ID, RPC, explorer, USDC, CCTP domain/contracts, finality guidance, and mainnet availability. The security audit, bug bounty, legal review, production yield source, oracle review, incident drill, and launch cap decision are separate required gates in `MAINNET-CHECKLIST.md`.
