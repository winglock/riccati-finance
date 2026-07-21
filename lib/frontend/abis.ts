import { parseAbi } from "viem";

export const erc20Abi = parseAbi([
  "function balanceOf(address account) view returns (uint256)",
  "function allowance(address owner, address spender) view returns (uint256)",
  "function approve(address spender, uint256 amount) returns (bool)",
  "function decimals() view returns (uint8)",
  "function symbol() view returns (string)",
]);

export const termMarketAbi = parseAbi([
  "function asset() view returns (address)",
  "function principalToken() view returns (address)",
  "function yieldToken() view returns (address)",
  "function maturity() view returns (uint256)",
  "function yieldFeeBps() view returns (uint16)",
  "function totalPrincipal() view returns (uint256)",
  "function principalRate() view returns (uint256)",
  "function pendingYield(address account) view returns (uint256)",
  "function newSplitsPaused() view returns (bool)",
  "function settled() view returns (bool)",
  "function split(uint256 assets, address receiver) returns (uint256 units)",
  "function merge(uint256 units, address receiver) returns (uint256 assetsOut)",
  "function claimYield(address receiver) returns (uint256 assetsOut)",
  "function redeemPrincipal(uint256 units, address receiver) returns (uint256 assetsOut)",
]);

export const cashflowMarketAbi = parseAbi([
  "function principalAsset() view returns (address)",
  "function rewardToken() view returns (address)",
  "function principalToken() view returns (address)",
  "function yieldToken() view returns (address)",
  "function maturity() view returns (uint256)",
  "function cashflowFeeBps() view returns (uint16)",
  "function totalPrincipal() view returns (uint256)",
  "function pendingReward(address account) view returns (uint256)",
  "function newSplitsPaused() view returns (bool)",
  "function settled() view returns (bool)",
  "function split(uint256 principal, address receiver) returns (uint256 units)",
  "function merge(uint256 units, address receiver) returns (uint256 principalOut)",
  "function claimReward(address receiver) returns (uint256 rewardOut)",
  "function redeemPrincipal(uint256 units, address receiver) returns (uint256 principalOut)",
]);

export const lendingMarketAbi = parseAbi([
  "function loanAsset() view returns (address)",
  "function collateralToken() view returns (address)",
  "function oracle() view returns (address)",
  "function maturity() view returns (uint64)",
  "function totalAssets() view returns (uint256)",
  "function availableLiquidity() view returns (uint256)",
  "function totalBorrowAssets() view returns (uint256)",
  "function utilizationWad() view returns (uint256)",
  "function borrowRatePerYear() view returns (uint256)",
  "function maxLtvBps() view returns (uint16)",
  "function liquidationLtvBps() view returns (uint16)",
  "function originationFeeBps() view returns (uint16)",
  "function reserveFactorBps() view returns (uint16)",
  "function borrowCutoff() view returns (uint64)",
  "function supplyPaused() view returns (bool)",
  "function borrowPaused() view returns (bool)",
  "function collateral(address account) view returns (uint256)",
  "function debtAssetsOf(address borrower) view returns (uint256)",
  "function healthFactor(address borrower) view returns (uint256)",
  "function balanceOf(address account) view returns (uint256)",
  "function isOperator(address account, address operator) view returns (bool)",
  "function deposit(uint256 assets, address receiver) returns (uint256 shares)",
  "function withdraw(uint256 assets, address receiver, address account) returns (uint256 shares)",
  "function redeem(uint256 shares, address receiver, address account) returns (uint256 assets)",
  "function supplyCollateral(uint256 amount, address borrower)",
  "function withdrawCollateral(uint256 amount, address receiver)",
  "function borrow(uint256 assets, address receiver, address borrower) returns (uint256 debtShares)",
  "function repay(uint256 maxAssets, address borrower) returns (uint256 assets, uint256 shares)",
  "function setOperator(address operator, bool approved)",
  "function settleMaturedPosition(address borrower) returns (uint256 repaid, uint256 surplus)",
]);

export const loopRouterAbi = parseAbi([
  "function loopFeeBps() view returns (uint16)",
  "function paused() view returns (bool)",
  "function openLoop(address termMarket, address lendingMarket, uint256 initialAssets, uint8 requestedSteps, uint16 targetLtvBps, uint256 minimumYT, uint256 maximumAddedDebtAssets, uint256 deadline) returns (uint256 totalYT, uint256 addedDebtAssets)",
  "function repayWithAsset(address lendingMarket, uint256 maxAssets) returns (uint256 assets, uint256 shares)",
]);

export const safetyModuleAbi = parseAbi([
  "function asset() view returns (address)",
  "function totalAssets() view returns (uint256)",
  "function totalSupply() view returns (uint256)",
  "function balanceOf(address account) view returns (uint256)",
  "function cooldown() view returns (uint64)",
  "function WITHDRAWAL_WINDOW() view returns (uint256)",
  "function minimumReserveAssets() view returns (uint256)",
  "function depositsPaused() view returns (bool)",
  "function previewRedeem(uint256 shares) view returns (uint256 assets)",
  "function withdrawalRequests(address account) view returns (uint128 shares, uint64 unlockTime)",
  "function deposit(uint256 assets, address receiver) returns (uint256 shares)",
  "function requestRedeem(uint128 shares)",
  "function cancelRedeem()",
  "function executeRedeem(address receiver) returns (uint256 assets)",
]);

export const pairVaultAbi = parseAbi([
  "function balanceOf(address account) view returns (uint256)",
  "function pendingYield(address account) view returns (uint256)",
  "function depositPair(uint256 units, address receiver) returns (uint256 shares)",
  "function withdrawPair(uint256 units, address receiver, address account)",
  "function mergeToAsset(uint256 units, address receiver) returns (uint256 assetsOut)",
  "function claimYield(address receiver) returns (uint256 assets)",
]);

export const rfqSettlementAbi = parseAbi([
  "function feeBps() view returns (uint16)",
  "function paused() view returns (bool)",
  "function fill((address maker,address taker,address sellToken,address buyToken,uint256 sellAmount,uint256 buyAmount,uint16 maxFeeBps,uint256 expiry,uint256 nonce) order, bytes signature) returns (bytes32 digest)",
]);

export const riccatiOracleAbi = parseAbi([
  "function latestPrice() view returns (uint256 price, uint256 updatedAt)",
]);
