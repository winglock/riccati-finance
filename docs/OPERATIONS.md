# Operations and incident response

Riccati has non-upgradeable core contracts, isolated markets, explicit allowlists, bounded loop steps, and separate admin/guardian roles. Operations must preserve those boundaries rather than treating the frontend as the security perimeter.

## Routine monitoring

Monitor from at least two RPC providers and alert on:

- Arc status, latest block age, receipt latency, RPC disagreement, and deployer/keeper gas runway;
- changes to owners, pending ownership, guardians, recipients, fees, allowlists, caps, cover limits, bootstrap state, locked jFLOW seed, or pause flags;
- yield-source asset, share price, deposits/withdrawals, loss events, and exchange-rate discontinuities;
- PT oracle value and update age, time to borrow cutoff/maturity, settlement status, and redemption reserve;
- lending utilization, available liquidity, borrow rate, unhealthy accounts, liquidation completion, and cumulative bad debt;
- LoopRouter failures, average loop depth, user-selected target LTV, `maximumAddedDebtAssets` reverts, and concentration by market;
- fee-controller balances by token, lending fee-share balances, distribution transactions, and actual 50/30/20 receipts;
- unexpected bytecode changes, unverified contracts, failed Safe transactions, and signer/threshold changes.

Use raw USDC 6-decimal accounting everywhere. Native balance checks are only for wallet gas runway and must never be added to ERC-20 balances.

## Keeper actions

The keeper is unprivileged. It may call term harvest/settlement, liquidations, fee distribution, and lending-share realization when economically safe. It must simulate every call first, enforce a maximum gas/USDC cost, use idempotent jobs, and persist transaction/receipt identifiers.

Only call `realizeLendingShares` when the market has sufficient available liquidity; reserve-factor revenue exists first as lending shares and becomes distributable USDC only after redemption. `distribute(token)` is permissionless and processes the controller's full current balance. For the immutable USDC `accountingAsset`, reconcile the 50/30/20 safety, treasury, and security receipts. For every other token, reconcile one 100% transfer to the treasury conversion Safe and no transfer to the safety module.

## Revenue policy

Revenue sources are the term yield fee, RFQ settlement fee, LoopRouter execution fee, loan origination fee, lending reserve-factor shares, and expired unclaimed yield when swept after the fixed claim window. They route to `RiccatiFeeController` and are realized before distribution:

- 50% to `RiccatiSafetyModule` as first-loss/safety reserve capital;
- 30% to the treasury for operations and sustainable development;
- 20% to the independent security fund for audits, bug bounty, monitoring, and incident response.

The split can be changed only by the admin contract, but launch policy fixes it at 50/30/20. Any proposed change needs public notice, a Safe-delayed review window, tests, and an updated release artifact. Revenue is based on realized fees, never on minting an unbacked protocol token.

Non-USDC revenue must never be sent directly to `RiccatiSafetyModule`: ERC-4626 NAV recognizes only USDC. The treasury conversion Safe records the source token and amount, obtains a bounded onchain quote, applies an approved slippage and deadline, converts the complete received balance to USDC, and returns the resulting USDC to `RiccatiFeeController`. A keeper then calls `distribute(USDC)` to apply 50/30/20. Reconciliation must link both transactions and treat the conversion as the same revenue event, not new revenue. Until conversion completes, no safety or security allocation is considered realized.

## Incident sequence

1. Confirm the signal through a second RPC and preserve block/transaction/log evidence.
2. Guardian pauses lending supply and/or borrowing on affected isolated markets. It may reduce caps but cannot increase them.
3. Admin Safe pauses new term splits, loops, and/or RFQ settlement as applicable. Do not block safe repayment or matured redemption paths without a specific reason.
4. Frontend disables new-risk actions and shows an incident banner with affected contracts and timestamps. Onchain controls are authoritative.
5. Check yield-source solvency, PT price assumptions, liquidation path, fee balances, Safe changes, Arc/CCTP status, and upstream dependencies.
6. Publish a factual status update and an immutable list of affected addresses. Avoid promising recovery before reconciliation.
7. Re-enable in phases: reads, repayments/exits, then new supply, then borrowing/loops, followed by small caps and observation.

The safety module covers a market only through an explicit per-market limit. Coverage is a governance incident action, not an automatic promise of full user reimbursement.

## Access and release hygiene

- Admin: 3-of-5 multisig; guardian: independent 2-of-3; treasury/security: distinct multisigs.
- Safety deposits remain paused until the admin Safe transfers at least 100 actual USDC through `bootstrap`; initial shares stay permanently locked at the dead holder.
- No single person should both prepare and approve a production Safe batch.
- Rotate a compromised signer immediately; test the replacement and threshold before removing the old signer.
- Archive the release commit, compiler, standard JSON input, artifacts, deployment receipts, verified-source links, Safe batch JSON, approvals, and post-deploy verification output.
- Never bypass `ALLOW_UNPUBLISHED_NETWORK=false` for a public deployment.
- Contract changes require a new reviewed deployment and explicit market migration because the core is not upgradeable.

Run incident drills on testnet before any real-value launch: compromised guardian, stale/wrong oracle, yield-source loss, illiquid fee shares, mass liquidation, Arc RPC outage, Safe signer loss, and frontend/RPC compromise.
