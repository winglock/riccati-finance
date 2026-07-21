# Mainnet readiness gate

Changing an RPC URL is intentionally insufficient today. Arc Public Testnet is live, but Arc Private/Public Mainnet metadata and contract addresses are not published. `config/arc-mainnet.json` stays null and deployment scripts reject unpublished networks by default.

## Network gate

- Arc publishes the mainnet chain ID, HTTP/WebSocket endpoints, explorer, USDC ERC-20 address/decimals, CCTP V2 domain/contracts, Gateway contracts, finality guidance, EVM differences, gas model, and public deployment status.
- Two maintainers independently verify every value against Arc's official documentation and live RPC.
- A dedicated mainnet config and chain constant replace placeholders; `ALLOW_UNPUBLISHED_NETWORK` remains false.
- Mainnet and testnet artifacts, server-side RPC credentials, DNS environment, indexers, and monitoring are isolated. Credentials never enter a `NEXT_PUBLIC_*` browser variable.
- Managed primary and secondary RPCs pass load, outage, and disagreement tests.

## Contract and economic gate

- At least two independent smart-contract audits cover the frozen commit and all deployed dependencies/adapters.
- Critical/high findings are fixed and re-audited; bytecode is reproduced from the tagged source.
- Unit, fuzz, invariant, fork, integration, liquidation, maturity, loss, and pause/exit tests are green.
- Independent risk review approves source quality, oracle model/staleness, LTV, liquidation bonus, interest curve, caps, loop depth, safety cover, and concentration limits.
- The production yield source/adaptor is permissionless enough for expected users, withdrawable under stress, USDC-denominated, and explicitly ERC-4626-compatible. Test-only `MockYieldVault` and permissioned USYC Teller are excluded.
- Economic simulations cover yield-source loss, PT depeg, no liquidators, 100% utilization, maturity congestion, fee-share illiquidity, oracle failure, and recursive-loop unwind.
- Canary caps and a documented, metrics-based cap-raising schedule are approved.

## Operational gate

- Admin/guardian/treasury/security multisigs are deployed on Arc mainnet, signer devices are geographically/organizationally diverse, thresholds are tested, and recovery is rehearsed.
- The admin Safe holds the approved real-USDC bootstrap seed; approve, bootstrap, permanent locked shares, guardian configuration, and deposit unpause are simulated and independently reviewed as one ordered batch.
- Monitoring covers every item in `OPERATIONS.md`; alerts reach at least two on-call operators.
- Keepers have rate limits, transaction simulation, failover RPC, gas runway, and no privileged keys.
- A public bug bounty, security contact, disclosure policy, status page, incident templates, and 24/7 escalation tree are live.
- Every contract is source-verified; constructor arguments, bytecode hashes, roles, caps, and Safe batches receive independent sign-off.
- The frontend clearly displays chain, contract addresses, maturity, oracle/staleness, liquidation terms, leverage path, fees, and test/production status.

## Legal and launch gate

- Qualified counsel reviews lending, leverage, yield products, RFQ operation, sanctions/compliance, consumer disclosures, geographic restrictions, privacy, and treasury/security-fund controls.
- Terms, privacy notice, risk disclosures, prohibited jurisdictions, support path, and entity/operator identity are published.
- No APY, safety, peg, principal protection, or insurance claim exceeds what the contracts and reviewed dependencies actually guarantee.
- Launch decision, accountable approvers, rollback/containment plan, and incident communications owner are recorded.

Mainnet can proceed only when every applicable item has an owner, evidence link, reviewer, and signed completion date. Testnet uptime or a successful RPC switch is not evidence for these gates.
