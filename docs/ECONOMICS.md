# Protocol economics

Riccati revenue comes from usage and realized cash flow. It does not depend on minting an unbacked token, circularly marking protocol-owned assets at a target price, or promising a fixed return.

## Onchain fee schedule

| Revenue source | Launch default | Contract hard cap | Charged on |
| --- | ---: | ---: | --- |
| Term yield fee | 3% | 5% | Yield actually realized by a term market, not deposited principal |
| Loan origination | 5 bps | 20 bps | USDC borrowed |
| Loop execution | 3 bps | 20 bps | USDC borrow volume routed through each loop execution |
| RFQ settlement | 10 bps | 100 bps | Buy-token amount settled through the RFQ contract, also bounded by each maker-signed `maxFeeBps` |
| Lending reserve factor | 10% | 20% | Interest accrued to lenders; initially minted as lending shares |

Split, merge, principal redemption, yield claim, loan repayment, collateral withdrawal, paired-vault deposit/withdrawal, and safety-module withdrawal have no additional Riccati action fee in v0. Users still pay Arc gas and may bear borrowing interest, liquidation loss/bonus, external vault loss, slippage, or third-party fees. An expired-yield sweep after the fixed claim window is safety revenue, not a fee charged at user action time.

The cashflow-market contract can take a separately configured percentage of an actual reward stream; its recommended starting value is 3% and its independent contract cap is 10%. That market transfers deposited principal and separately notified reward tokens and must never describe an offchain forecast as already-realized onchain yield.

## Revenue realization and distribution

Every core fee recipient is `RiccatiFeeController`. Liquid fees arrive as tokens; the lending reserve factor arrives as lending shares and is redeemable only when the isolated market has sufficient liquidity. Anyone can trigger realization/distribution, but an operator reconciles balances and receipts.

Realized revenue is distributed:

- 50% to `RiccatiSafetyModule` for first-loss/safety capital;
- 30% to the operations treasury;
- 20% to the independent security fund for audits, bug bounty, monitoring, and incident response.

`RiccatiSafetyModule` accounts only for USDC, so the controller applies 50/30/20 directly only when the distributed token equals its immutable `accountingAsset`, which is read from the safety module at deployment. Any RFQ or cashflow fee received in another token is routed 100% to the treasury conversion Safe. The Safe must convert the full balance to USDC, return that USDC to `RiccatiFeeController`, and then trigger the normal 50/30/20 distribution. This prevents foreign tokens from becoming invisible, permanently stranded balances inside the USDC safety vault. Conversion receipts are a change of denomination, not additional protocol revenue, and must not be counted twice.

The contract permits an admin-approved split that totals 100%, but launch policy and deployment verification pin it to 50/30/20. Safety capital is not insurance and does not promise full reimbursement.

## Illustrative $25M TVL unit economics

The following scenario is a planning example, not an APY forecast or guaranteed revenue. It assumes stable average balances for one year, no incentives/rebates, and gross figures before payroll, audits, infrastructure, taxes, bad debt, liquidity constraints, and partner share:

| Line | Assumption | Illustrative gross |
| --- | --- | ---: |
| Realized term yield | $25M average productive TVL × 8% external gross yield × 3% fee | $60,000 |
| Lending interest | $25M lending liquidity × 60% utilization × 10% borrow APR × 10% reserve factor | $150,000 |
| Origination | $30M annual borrow originations × 5 bps | $15,000 |
| Loop execution | $20M annual looped borrow volume × 3 bps | $6,000 |
| RFQ settlement | $90M annual settled volume × 10 bps | $90,000 |
| **Total** | Sum of the independent illustrative lines | **$321,000** |

At the 50/30/20 policy split, that hypothetical gross amount would send about $160,500 to safety, $96,300 to treasury, and $64,200 to security. The scenario deliberately exposes its assumptions: lower yields, utilization, rates, or volume lower revenue, while losses and illiquidity can delay or eliminate realizable revenue. TVL cannot be counted twice in audited reporting; real dashboards must separate term-market assets, lending liquidity, borrowed assets, and routed volume.

## jFLOW accounting rules

`jFLOW` is a non-transferable share of the USDC safety module:

- it is minted only against USDC actually transferred into the vault;
- deposits and queued redemptions use the vault's current ERC-4626 NAV, not a promised `1 jFLOW = 1 USDC` price;
- market coverage or loss can reduce NAV for every holder, including users already in cooldown;
- it has no peg, redemption guarantee, deposit insurance, or protocol-token price support;
- it is never accepted as Riccati lending collateral and is not eligible for recursive looping;
- withdrawal waits through the configured cooldown and must preserve the onchain minimum reserve.

Frontend copy and metrics must say “share,” “NAV,” and “USDC reserve,” not “stablecoin,” “insured deposit,” “fixed $1,” or “guaranteed yield.”

## Revenue outside v0 contracts

Two potential business lines remain explicitly outside the deployed v0 fee system:

- B2B fees for designing, deploying, or operating partner-specific term/cashflow markets;
- a future CCTP/Gateway convenience fee for crosschain onboarding or rebalancing.

These require separate commercial terms, legal/compliance review, transparent user quoting, and new audited contracts or offchain billing. The current CCTP addresses in network config create no Riccati bridge surcharge, and projections must not count either business line as existing onchain revenue.
