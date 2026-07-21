"use client";

import { useCallback, useEffect, useState } from "react";
import type { Address } from "viem";
import {
  riccatiOracleAbi,
  cashflowMarketAbi,
  erc20Abi,
  lendingMarketAbi,
  loopRouterAbi,
  pairVaultAbi,
  rfqSettlementAbi,
  safetyModuleAbi,
  termMarketAbi,
} from "./abis";
import {
  ARC_USDC_ADDRESS,
  protocolContracts,
  publicClient,
} from "./arc";

export type ProtocolSnapshot = {
  rpcOnline: boolean;
  blockNumber?: bigint;
  usdcBalance?: bigint;
  nativeGasBalance?: bigint;
  principalToken?: Address;
  yieldToken?: Address;
  ptBalance?: bigint;
  ytBalance?: bigint;
  marketMaturity?: bigint;
  yieldFeeBps?: bigint;
  totalPrincipal?: bigint;
  principalRate?: bigint;
  pendingYield?: bigint;
  splitsPaused?: boolean;
  marketSettled?: boolean;
  cashflowPrincipalAsset?: Address;
  cashflowRewardToken?: Address;
  cashflowPrincipalToken?: Address;
  cashflowYieldToken?: Address;
  cashflowPrincipalAssetDecimals?: number;
  cashflowRewardTokenDecimals?: number;
  cashflowPrincipalAssetSymbol?: string;
  cashflowRewardTokenSymbol?: string;
  cashflowPrincipalAssetBalance?: bigint;
  cashflowPtBalance?: bigint;
  cashflowYtBalance?: bigint;
  cashflowMaturity?: bigint;
  cashflowFeeBps?: bigint;
  cashflowTotalPrincipal?: bigint;
  cashflowPendingReward?: bigint;
  cashflowSplitsPaused?: boolean;
  cashflowSettled?: boolean;
  lendingTotalAssets?: bigint;
  availableLiquidity?: bigint;
  collateralPrice?: bigint;
  totalBorrowAssets?: bigint;
  utilization?: bigint;
  borrowRate?: bigint;
  maxLtvBps?: bigint;
  liquidationLtvBps?: bigint;
  originationFeeBps?: bigint;
  reserveFactorBps?: bigint;
  borrowCutoff?: bigint;
  supplyPaused?: boolean;
  borrowPaused?: boolean;
  collateralBalance?: bigint;
  debtBalance?: bigint;
  healthFactor?: bigint;
  lenderShares?: bigint;
  loopFeeBps?: bigint;
  loopPaused?: boolean;
  isLoopOperator?: boolean;
  reserveAssets?: bigint;
  reserveShares?: bigint;
  reserveUserShares?: bigint;
  reserveCooldown?: bigint;
  reserveWithdrawalWindow?: bigint;
  reserveFloor?: bigint;
  reservePaused?: boolean;
  withdrawalRequestShares?: bigint;
  withdrawalUnlockTime?: bigint;
  pairBalance?: bigint;
  pairPendingYield?: bigint;
  rfqFeeBps?: bigint;
  rfqPaused?: boolean;
  updatedAt?: number;
};

async function attempt<T>(promise: Promise<T>): Promise<T | undefined> {
  try {
    return await promise;
  } catch {
    return undefined;
  }
}

export function useProtocolSnapshot(account?: Address) {
  const [snapshot, setSnapshot] = useState<ProtocolSnapshot>({ rpcOnline: false });
  const [loading, setLoading] = useState(true);

  const refresh = useCallback(async () => {
    const next: ProtocolSnapshot = { rpcOnline: false };
    const blockNumber = await attempt(publicClient.getBlockNumber());
    next.rpcOnline = blockNumber !== undefined;
    next.blockNumber = blockNumber;

    if (account) {
      const [usdcBalance, nativeGasBalance] = await Promise.all([
        attempt(publicClient.readContract({
          address: ARC_USDC_ADDRESS,
          abi: erc20Abi,
          functionName: "balanceOf",
          args: [account],
        })),
        attempt(publicClient.getBalance({ address: account })),
      ]);
      next.usdcBalance = usdcBalance;
      next.nativeGasBalance = nativeGasBalance;
    }

    if (protocolContracts.termMarket) {
      const term = protocolContracts.termMarket;
      const [principalToken, yieldToken, maturity, yieldFeeBps, totalPrincipal, principalRate,
        splitsPaused, marketSettled] = await Promise.all([
        attempt(publicClient.readContract({ address: term, abi: termMarketAbi, functionName: "principalToken" })),
        attempt(publicClient.readContract({ address: term, abi: termMarketAbi, functionName: "yieldToken" })),
        attempt(publicClient.readContract({ address: term, abi: termMarketAbi, functionName: "maturity" })),
        attempt(publicClient.readContract({ address: term, abi: termMarketAbi, functionName: "yieldFeeBps" })),
        attempt(publicClient.readContract({ address: term, abi: termMarketAbi, functionName: "totalPrincipal" })),
        attempt(publicClient.readContract({ address: term, abi: termMarketAbi, functionName: "principalRate" })),
        attempt(publicClient.readContract({ address: term, abi: termMarketAbi, functionName: "newSplitsPaused" })),
        attempt(publicClient.readContract({ address: term, abi: termMarketAbi, functionName: "settled" })),
      ]);
      next.principalToken = principalToken;
      next.yieldToken = yieldToken;
      next.marketMaturity = maturity;
      next.yieldFeeBps = yieldFeeBps === undefined ? undefined : BigInt(yieldFeeBps);
      next.totalPrincipal = totalPrincipal;
      next.principalRate = principalRate;
      next.splitsPaused = splitsPaused;
      next.marketSettled = marketSettled;

      if (account) {
        const [pendingYield, ptBalance, ytBalance] = await Promise.all([
          attempt(publicClient.readContract({
            address: term,
            abi: termMarketAbi,
            functionName: "pendingYield",
            args: [account],
          })),
          principalToken ? attempt(publicClient.readContract({
            address: principalToken,
            abi: erc20Abi,
            functionName: "balanceOf",
            args: [account],
          })) : undefined,
          yieldToken ? attempt(publicClient.readContract({
            address: yieldToken,
            abi: erc20Abi,
            functionName: "balanceOf",
            args: [account],
          })) : undefined,
        ]);
        next.pendingYield = pendingYield;
        next.ptBalance = ptBalance;
        next.ytBalance = ytBalance;
      }
    }

    if (protocolContracts.cashflowMarket) {
      const cashflow = protocolContracts.cashflowMarket;
      const [principalAsset, rewardToken, principalToken, yieldToken, maturity, fee, totalPrincipal,
        splitsPaused, settled] = await Promise.all([
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "principalAsset" })),
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "rewardToken" })),
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "principalToken" })),
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "yieldToken" })),
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "maturity" })),
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "cashflowFeeBps" })),
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "totalPrincipal" })),
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "newSplitsPaused" })),
        attempt(publicClient.readContract({ address: cashflow, abi: cashflowMarketAbi, functionName: "settled" })),
      ]);
      next.cashflowPrincipalAsset = principalAsset;
      next.cashflowRewardToken = rewardToken;
      next.cashflowPrincipalToken = principalToken;
      next.cashflowYieldToken = yieldToken;
      next.cashflowMaturity = maturity;
      next.cashflowFeeBps = fee === undefined ? undefined : BigInt(fee);
      next.cashflowTotalPrincipal = totalPrincipal;
      next.cashflowSplitsPaused = splitsPaused;
      next.cashflowSettled = settled;

      const [principalDecimals, rewardDecimals, principalSymbol, rewardSymbol] = await Promise.all([
        principalAsset ? attempt(publicClient.readContract({ address: principalAsset, abi: erc20Abi, functionName: "decimals" })) : undefined,
        rewardToken ? attempt(publicClient.readContract({ address: rewardToken, abi: erc20Abi, functionName: "decimals" })) : undefined,
        principalAsset ? attempt(publicClient.readContract({ address: principalAsset, abi: erc20Abi, functionName: "symbol" })) : undefined,
        rewardToken ? attempt(publicClient.readContract({ address: rewardToken, abi: erc20Abi, functionName: "symbol" })) : undefined,
      ]);
      next.cashflowPrincipalAssetDecimals = principalDecimals;
      next.cashflowRewardTokenDecimals = rewardDecimals;
      next.cashflowPrincipalAssetSymbol = principalSymbol;
      next.cashflowRewardTokenSymbol = rewardSymbol;

      if (account) {
        const [principalAssetBalance, pendingReward, ptBalance, ytBalance] = await Promise.all([
          principalAsset ? attempt(publicClient.readContract({
            address: principalAsset,
            abi: erc20Abi,
            functionName: "balanceOf",
            args: [account],
          })) : undefined,
          attempt(publicClient.readContract({
            address: cashflow,
            abi: cashflowMarketAbi,
            functionName: "pendingReward",
            args: [account],
          })),
          principalToken ? attempt(publicClient.readContract({
            address: principalToken,
            abi: erc20Abi,
            functionName: "balanceOf",
            args: [account],
          })) : undefined,
          yieldToken ? attempt(publicClient.readContract({
            address: yieldToken,
            abi: erc20Abi,
            functionName: "balanceOf",
            args: [account],
          })) : undefined,
        ]);
        next.cashflowPrincipalAssetBalance = principalAssetBalance;
        next.cashflowPendingReward = pendingReward;
        next.cashflowPtBalance = ptBalance;
        next.cashflowYtBalance = ytBalance;
      }
    }

    if (protocolContracts.lendingMarket) {
      const lending = protocolContracts.lendingMarket;
      const [oracle, totalAssets, liquidity, borrowed, utilization, borrowRate, maxLtv, liquidationLtv,
        originationFee, reserveFactor, borrowCutoff, supplyPaused, borrowPaused] = await Promise.all([
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "oracle" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "totalAssets" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "availableLiquidity" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "totalBorrowAssets" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "utilizationWad" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "borrowRatePerYear" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "maxLtvBps" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "liquidationLtvBps" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "originationFeeBps" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "reserveFactorBps" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "borrowCutoff" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "supplyPaused" })),
        attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "borrowPaused" })),
      ]);
      next.lendingTotalAssets = totalAssets;
      next.availableLiquidity = liquidity;
      next.totalBorrowAssets = borrowed;
      next.utilization = utilization;
      next.borrowRate = borrowRate;
      next.maxLtvBps = maxLtv === undefined ? undefined : BigInt(maxLtv);
      next.liquidationLtvBps = liquidationLtv === undefined ? undefined : BigInt(liquidationLtv);
      next.originationFeeBps = originationFee === undefined ? undefined : BigInt(originationFee);
      next.reserveFactorBps = reserveFactor === undefined ? undefined : BigInt(reserveFactor);
      next.borrowCutoff = borrowCutoff === undefined ? undefined : BigInt(borrowCutoff);
      next.supplyPaused = supplyPaused;
      next.borrowPaused = borrowPaused;
      if (oracle) {
        const oracleReading = await attempt(publicClient.readContract({
          address: oracle,
          abi: riccatiOracleAbi,
          functionName: "latestPrice",
        }));
        next.collateralPrice = oracleReading?.[0];
      }

      if (account) {
        const [collateral, debt, health, lenderShares, operator] = await Promise.all([
          attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "collateral", args: [account] })),
          attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "debtAssetsOf", args: [account] })),
          attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "healthFactor", args: [account] })),
          attempt(publicClient.readContract({ address: lending, abi: lendingMarketAbi, functionName: "balanceOf", args: [account] })),
          protocolContracts.loopRouter ? attempt(publicClient.readContract({
            address: lending,
            abi: lendingMarketAbi,
            functionName: "isOperator",
            args: [account, protocolContracts.loopRouter],
          })) : undefined,
        ]);
        next.collateralBalance = collateral;
        next.debtBalance = debt;
        next.healthFactor = health;
        next.lenderShares = lenderShares;
        next.isLoopOperator = operator;
      }
    }

    if (protocolContracts.loopRouter) {
      const [fee, paused] = await Promise.all([
        attempt(publicClient.readContract({ address: protocolContracts.loopRouter, abi: loopRouterAbi, functionName: "loopFeeBps" })),
        attempt(publicClient.readContract({ address: protocolContracts.loopRouter, abi: loopRouterAbi, functionName: "paused" })),
      ]);
      next.loopFeeBps = fee === undefined ? undefined : BigInt(fee);
      next.loopPaused = paused;
    }

    if (protocolContracts.safetyModule) {
      const safety = protocolContracts.safetyModule;
      const [assets, shares, cooldown, withdrawalWindow, floor, paused] = await Promise.all([
        attempt(publicClient.readContract({ address: safety, abi: safetyModuleAbi, functionName: "totalAssets" })),
        attempt(publicClient.readContract({ address: safety, abi: safetyModuleAbi, functionName: "totalSupply" })),
        attempt(publicClient.readContract({ address: safety, abi: safetyModuleAbi, functionName: "cooldown" })),
        attempt(publicClient.readContract({ address: safety, abi: safetyModuleAbi, functionName: "WITHDRAWAL_WINDOW" })),
        attempt(publicClient.readContract({ address: safety, abi: safetyModuleAbi, functionName: "minimumReserveAssets" })),
        attempt(publicClient.readContract({ address: safety, abi: safetyModuleAbi, functionName: "depositsPaused" })),
      ]);
      next.reserveAssets = assets;
      next.reserveShares = shares;
      next.reserveCooldown = cooldown === undefined ? undefined : BigInt(cooldown);
      next.reserveWithdrawalWindow = withdrawalWindow === undefined ? undefined : BigInt(withdrawalWindow);
      next.reserveFloor = floor;
      next.reservePaused = paused;
      if (account) {
        const [userShares, request] = await Promise.all([
          attempt(publicClient.readContract({ address: safety, abi: safetyModuleAbi, functionName: "balanceOf", args: [account] })),
          attempt(publicClient.readContract({ address: safety, abi: safetyModuleAbi, functionName: "withdrawalRequests", args: [account] })),
        ]);
        next.reserveUserShares = userShares;
        next.withdrawalRequestShares = request?.[0];
        next.withdrawalUnlockTime = request?.[1] === undefined ? undefined : BigInt(request[1]);
      }
    }

    if (protocolContracts.pairVault && account) {
      const [balance, pending] = await Promise.all([
        attempt(publicClient.readContract({ address: protocolContracts.pairVault, abi: pairVaultAbi, functionName: "balanceOf", args: [account] })),
        attempt(publicClient.readContract({ address: protocolContracts.pairVault, abi: pairVaultAbi, functionName: "pendingYield", args: [account] })),
      ]);
      next.pairBalance = balance;
      next.pairPendingYield = pending;
    }

    if (protocolContracts.rfqSettlement) {
      const [fee, paused] = await Promise.all([
        attempt(publicClient.readContract({ address: protocolContracts.rfqSettlement, abi: rfqSettlementAbi, functionName: "feeBps" })),
        attempt(publicClient.readContract({ address: protocolContracts.rfqSettlement, abi: rfqSettlementAbi, functionName: "paused" })),
      ]);
      next.rfqFeeBps = fee === undefined ? undefined : BigInt(fee);
      next.rfqPaused = paused;
    }

    next.updatedAt = Date.now();
    setSnapshot(next);
    setLoading(false);
  }, [account]);

  useEffect(() => {
    const initial = window.setTimeout(() => void refresh(), 0);
    const interval = window.setInterval(() => void refresh(), 15_000);
    return () => {
      window.clearTimeout(initial);
      window.clearInterval(interval);
    };
  }, [refresh]);

  return { snapshot, loading, refresh };
}
