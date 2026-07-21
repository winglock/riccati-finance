"use client";

import { useEffect, useMemo, useState } from "react";
import {
  formatUnits,
  maxUint256,
  parseUnits,
  type Address,
  type Hash,
  type Hex,
} from "viem";
import {
  cashflowMarketAbi,
  erc20Abi,
  lendingMarketAbi,
  loopRouterAbi,
  pairVaultAbi,
  rfqSettlementAbi,
  safetyModuleAbi,
  termMarketAbi,
} from "@/lib/frontend/abis";
import {
  ARC_TESTNET_EXPLORER,
  ARC_USDC_ADDRESS,
  arcTestnet,
  explorerAddress,
  explorerTransaction,
  isCoreDeploymentConfigured,
  missingContractKeys,
  protocolContracts,
  publicClient,
  requiredEnvironmentVariables,
} from "@/lib/frontend/arc";
import {
  compactAddress,
  errorMessage,
  formatBps,
  formatDate,
  formatHealthFactor,
  formatPercentFromWad,
  formatToken,
  formatUsd,
  parsePositiveInteger,
  parseUsdc,
  timeRemaining,
} from "@/lib/frontend/format";
import { useArcWallet } from "@/lib/frontend/use-arc-wallet";
import { useProtocolSnapshot } from "@/lib/frontend/use-protocol";

type TabId = "earn" | "split" | "trade" | "borrow" | "loop" | "reserve";
type TxState = {
  status: "idle" | "pending" | "success" | "error";
  label?: string;
  hash?: Hash;
  message?: string;
};
type FaucetFeedback = {
  walletKey: string;
  tone: "neutral" | "success" | "error";
  message: string;
};

const CIRCLE_FAUCET_URL = "https://faucet.circle.com/";

const tabs: Array<{ id: TabId; label: string; kicker: string; description: string }> = [
  { id: "earn", label: "Earn", kicker: "Put USDC to work", description: "Supply USDC to one isolated lending market and earn interest from borrowers." },
  { id: "split", label: "Split", kicker: "Choose what you own", description: "Separate principal at maturity from the cash flow earned before then." },
  { id: "trade", label: "Trade", kicker: "Exchange term tokens", description: "Complete a signed PT or YT trade directly from your wallet." },
  { id: "borrow", label: "Borrow", kicker: "Unlock USDC", description: "Borrow USDC against term principal without selling your position." },
  { id: "loop", label: "Loop", kicker: "Increase exposure", description: "Increase cash-flow exposure in one bounded transaction." },
  { id: "reserve", label: "Reserve", kicker: "Protect the market", description: "Supply the USDC buffer that absorbs a market's first losses." },
];

const launchFees = {
  yield: BigInt(300),
  borrow: BigInt(5),
  reserve: BigInt(1_000),
  loop: BigInt(3),
  rfq: BigInt(10),
};
const BPS = BigInt(10_000);
const WAD = BigInt("1000000000000000000");

const emptyQuote = `{
  "order": {
    "maker": "0x...",
    "taker": "0x0000000000000000000000000000000000000000",
    "sellToken": "0x...",
    "buyToken": "0x...",
    "sellAmount": "1000000000",
    "buyAmount": "950000000",
    "maxFeeBps": 10,
    "expiry": "1780000000",
    "nonce": "1"
  },
  "signature": "0x..."
}`;

function parseAssetAmount(value: string, decimals: number, symbol: string) {
  const normalized = value.trim();
  const safeDecimals = Math.min(36, Math.max(0, decimals));
  const pattern = new RegExp(`^\\d*(\\.\\d{0,${safeDecimals}})?$`);
  if (!normalized || !pattern.test(normalized)) {
    throw new Error(`Enter a valid ${symbol} amount with up to ${safeDecimals} decimals.`);
  }
  return parseUnits(normalized, safeDecimals);
}

function shortError(error: unknown) {
  const message = errorMessage(error);
  return message.length > 180 ? `${message.slice(0, 177)}…` : message;
}

async function copyText(value: string) {
  if (navigator.clipboard?.writeText) {
    await navigator.clipboard.writeText(value);
    return;
  }

  const field = document.createElement("textarea");
  field.value = value;
  field.setAttribute("readonly", "");
  field.style.position = "fixed";
  field.style.opacity = "0";
  document.body.appendChild(field);
  field.select();
  const copied = document.execCommand("copy");
  field.remove();
  if (!copied) throw new Error("Copy was not available in this browser.");
}

export function RiccatiApp() {
  const wallet = useArcWallet();
  const { snapshot, loading, refresh } = useProtocolSnapshot(wallet.address);
  const [activeTab, setActiveTab] = useState<TabId>("earn");
  const [tx, setTx] = useState<TxState>({ status: "idle" });
  const [mobileNavOpen, setMobileNavOpen] = useState(false);
  const [faucetOpen, setFaucetOpen] = useState(false);
  const [faucetFeedback, setFaucetFeedback] = useState<FaucetFeedback>();
  const [faucetRefreshing, setFaucetRefreshing] = useState(false);

  useEffect(() => {
    if (!faucetOpen || !wallet.address || !wallet.isArcChain) return;
    const refreshAfterFaucet = () => void refresh();
    window.addEventListener("focus", refreshAfterFaucet);
    return () => window.removeEventListener("focus", refreshAfterFaucet);
  }, [faucetOpen, refresh, wallet.address, wallet.isArcChain]);

  const [earnMode, setEarnMode] = useState<"deposit" | "withdraw">("deposit");
  const [earnAmount, setEarnAmount] = useState("");
  const [splitMarket, setSplitMarket] = useState<"term" | "cashflow">("term");
  const [splitMode, setSplitMode] = useState<"split" | "merge" | "pair">("split");
  const [splitAmount, setSplitAmount] = useState("");
  const [borrowMode, setBorrowMode] = useState<"borrow" | "repay">("borrow");
  const [collateralAmount, setCollateralAmount] = useState("");
  const [borrowAmount, setBorrowAmount] = useState("");
  const [loopAmount, setLoopAmount] = useState("");
  const [loopSteps, setLoopSteps] = useState("3");
  const [loopLtv, setLoopLtv] = useState("55");
  const [loopDebtBuffer, setLoopDebtBuffer] = useState("2");
  const [loopDebtCap, setLoopDebtCap] = useState("");
  const [reserveMode, setReserveMode] = useState<"deposit" | "withdraw">("deposit");
  const [reserveAmount, setReserveAmount] = useState("");
  const [quote, setQuote] = useState(emptyQuote);

  const connected = Boolean(wallet.address);
  const transactionReady = connected && wallet.isArcChain && Boolean(wallet.walletClient);
  const marketLive = Boolean(
    protocolContracts.termMarket &&
    snapshot.marketMaturity !== undefined &&
    snapshot.rpcOnline,
  );
  const observedNow = snapshot.updatedAt ?? 0;
  const cashflowConfigured = Boolean(protocolContracts.cashflowMarket);
  const cashflowPrincipalDecimals = snapshot.cashflowPrincipalAssetDecimals ?? 6;
  const cashflowRewardDecimals = snapshot.cashflowRewardTokenDecimals ?? 6;
  const cashflowPrincipalSymbol = snapshot.cashflowPrincipalAssetSymbol ?? "principal asset";
  const cashflowRewardSymbol = snapshot.cashflowRewardTokenSymbol ?? "reward token";
  const reserveWithdrawalWindow = snapshot.reserveWithdrawalWindow ?? BigInt(2 * 86_400);
  const withdrawalUnlockMs = snapshot.withdrawalUnlockTime === undefined
    ? undefined
    : Number(snapshot.withdrawalUnlockTime) * 1_000;
  const withdrawalDeadline = snapshot.withdrawalUnlockTime === undefined
    ? undefined
    : snapshot.withdrawalUnlockTime + reserveWithdrawalWindow;
  const withdrawalDeadlineMs = withdrawalDeadline === undefined
    ? undefined
    : Number(withdrawalDeadline) * 1_000;
  const withdrawalWindowExpired = Boolean(
    withdrawalDeadlineMs !== undefined && observedNow > withdrawalDeadlineMs,
  );
  const withdrawalExecutable = Boolean(
    transactionReady &&
    withdrawalUnlockMs !== undefined &&
    withdrawalDeadlineMs !== undefined &&
    observedNow >= withdrawalUnlockMs &&
    observedNow <= withdrawalDeadlineMs,
  );

  const loopProjection = useMemo(() => {
    let initialAssets: bigint;
    try {
      initialAssets = parseUsdc(loopAmount);
    } catch {
      initialAssets = BigInt(0);
    }
    const steps = Math.min(5, Math.max(1, parsePositiveInteger(loopSteps, 3)));
    const targetLtvBps = BigInt(Math.round(Math.min(80, Math.max(1, Number(loopLtv) || 55)) * 100));
    const bufferBps = BigInt(Math.round(Math.min(20, Math.max(0, Number(loopDebtBuffer) || 0)) * 100));
    const price = snapshot.collateralPrice ?? snapshot.principalRate ?? WAD;
    const originationBps = snapshot.originationFeeBps ?? launchFees.borrow;
    const executionBps = snapshot.loopFeeBps ?? launchFees.loop;
    let collateralValue = ((snapshot.collateralBalance ?? BigInt(0)) * price) / WAD;
    let totalDebt = snapshot.debtBalance ?? BigInt(0);
    const startingDebt = totalDebt;
    let currentAssets = initialAssets;
    let totalYT = BigInt(0);

    for (let index = 0; index < steps; index += 1) {
      if (currentAssets === BigInt(0)) break;
      totalYT += currentAssets;
      collateralValue += (currentAssets * price) / WAD;
      if (index + 1 === steps) break;
      const targetDebt = (collateralValue * targetLtvBps) / BPS;
      const capacity = targetDebt > totalDebt ? targetDebt - totalDebt : BigInt(0);
      if (capacity === BigInt(0)) break;
      const borrowAssets = (capacity * BPS) / (BPS + originationBps);
      if (borrowAssets === BigInt(0)) break;
      const debtAdded = (borrowAssets * (BPS + originationBps) + BPS - BigInt(1)) / BPS;
      totalDebt += debtAdded;
      currentAssets = (borrowAssets * (BPS - executionBps)) / BPS;
    }

    const expectedAddedDebt = totalDebt - startingDebt;
    const recommendedDebtCap = expectedAddedDebt === BigInt(0)
      ? BigInt(0)
      : (expectedAddedDebt * (BPS + bufferBps) + BPS - BigInt(1)) / BPS;
    const exposure = initialAssets === BigInt(0)
      ? 0
      : Number(totalYT) / Number(initialAssets);
    return { exposure, expectedAddedDebt, recommendedDebtCap, bufferBps, price };
  }, [
    loopAmount,
    loopDebtBuffer,
    loopLtv,
    loopSteps,
    snapshot.collateralBalance,
    snapshot.collateralPrice,
    snapshot.debtBalance,
    snapshot.loopFeeBps,
    snapshot.originationFeeBps,
    snapshot.principalRate,
  ]);

  const recommendedDebtCapInput = loopProjection.recommendedDebtCap === BigInt(0)
    ? ""
    : formatUnits(loopProjection.recommendedDebtCap, 6);
  const quoteFeeLimit = useMemo(() => {
    try {
      const value = Number((JSON.parse(quote) as { order?: { maxFeeBps?: number | string } }).order?.maxFeeBps);
      return Number.isInteger(value) && value >= 0 && value <= 100 ? `${value} bp` : "Invalid";
    } catch {
      return "Invalid";
    }
  }, [quote]);

  async function waitFor(hash: Hash, label: string) {
    setTx({ status: "pending", hash, label, message: "Waiting for Arc finality…" });
    const receipt = await publicClient.waitForTransactionReceipt({ hash, confirmations: 1 });
    if (receipt.status !== "success") throw new Error(`${label} reverted onchain.`);
  }

  async function requireWriteContext() {
    if (!wallet.address || !wallet.walletClient) {
      throw new Error("Connect an EIP-1193 wallet before submitting a transaction.");
    }
    if (!wallet.isArcChain) {
      await wallet.switchToArc();
    }
    return { account: wallet.address, client: wallet.walletClient };
  }

  async function ensureAllowance(token: Address, spender: Address, amount: bigint, symbol: string) {
    const { account, client } = await requireWriteContext();
    const allowance = await publicClient.readContract({
      address: token,
      abi: erc20Abi,
      functionName: "allowance",
      args: [account, spender],
    });
    if (allowance >= amount) return;
    setTx({ status: "pending", label: `Approve ${symbol}`, message: "Confirm approval in your wallet." });
    const hash = await client.writeContract({
      account,
      chain: arcTestnet,
      address: token,
      abi: erc20Abi,
      functionName: "approve",
      args: [spender, maxUint256],
    });
    await waitFor(hash, `Approve ${symbol}`);
  }

  async function runAction(label: string, action: () => Promise<Hash | undefined>) {
    setTx({ status: "pending", label, message: "Preparing transaction…" });
    try {
      const hash = await action();
      if (hash) await waitFor(hash, label);
      await refresh();
      setTx({ status: "success", hash, label, message: `${label} completed on Arc Testnet.` });
    } catch (error) {
      setTx({ status: "error", label, message: shortError(error) });
    }
  }

  async function submitEarn() {
    const lending = protocolContracts.lendingMarket;
    if (!lending) throw new Error("The lending market address is not configured.");
    const amount = parseUsdc(earnAmount);
    if (amount === BigInt(0)) throw new Error("Enter an amount greater than zero.");
    const { account, client } = await requireWriteContext();
    if (earnMode === "deposit") {
      await ensureAllowance(ARC_USDC_ADDRESS, lending, amount, "USDC");
      return client.writeContract({
        account,
        chain: arcTestnet,
        address: lending,
        abi: lendingMarketAbi,
        functionName: "deposit",
        args: [amount, account],
      });
    }
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: lending,
      abi: lendingMarketAbi,
      functionName: "withdraw",
      args: [amount, account, account],
    });
  }

  async function submitSplit() {
    if (splitMarket === "cashflow") {
      const cashflow = protocolContracts.cashflowMarket;
      if (!cashflow || !snapshot.cashflowPrincipalAsset) {
        throw new Error("The project cashflow market and principal asset are not configured.");
      }
      if (splitMode === "pair") throw new Error("Project cashflow tokens cannot enter the Pair Vault.");
      const amount = parseAssetAmount(
        splitAmount,
        cashflowPrincipalDecimals,
        cashflowPrincipalSymbol,
      );
      if (amount === BigInt(0)) throw new Error("Enter an amount greater than zero.");
      const { account, client } = await requireWriteContext();

      if (splitMode === "split") {
        await ensureAllowance(
          snapshot.cashflowPrincipalAsset,
          cashflow,
          amount,
          cashflowPrincipalSymbol,
        );
        return client.writeContract({
          account,
          chain: arcTestnet,
          address: cashflow,
          abi: cashflowMarketAbi,
          functionName: "split",
          args: [amount, account],
        });
      }

      return client.writeContract({
        account,
        chain: arcTestnet,
        address: cashflow,
        abi: cashflowMarketAbi,
        functionName: "merge",
        args: [amount, account],
      });
    }

    const term = protocolContracts.termMarket;
    if (!term) throw new Error("The term market address is not configured.");
    const amount = parseUsdc(splitAmount);
    if (amount === BigInt(0)) throw new Error("Enter an amount greater than zero.");
    const { account, client } = await requireWriteContext();

    if (splitMode === "split") {
      await ensureAllowance(ARC_USDC_ADDRESS, term, amount, "USDC");
      return client.writeContract({
        account,
        chain: arcTestnet,
        address: term,
        abi: termMarketAbi,
        functionName: "split",
        args: [amount, account],
      });
    }

    if (splitMode === "merge") {
      return client.writeContract({
        account,
        chain: arcTestnet,
        address: term,
        abi: termMarketAbi,
        functionName: "merge",
        args: [amount, account],
      });
    }

    if (!protocolContracts.pairVault || !snapshot.principalToken || !snapshot.yieldToken) {
      throw new Error("Pair Vault and term token addresses must be configured.");
    }
    await ensureAllowance(snapshot.principalToken, protocolContracts.pairVault, amount, "PT");
    await ensureAllowance(snapshot.yieldToken, protocolContracts.pairVault, amount, "YT");
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: protocolContracts.pairVault,
      abi: pairVaultAbi,
      functionName: "depositPair",
      args: [amount, account],
    });
  }

  async function claimYield() {
    const term = protocolContracts.termMarket;
    if (!term) throw new Error("The term market address is not configured.");
    const { account, client } = await requireWriteContext();
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: term,
      abi: termMarketAbi,
      functionName: "claimYield",
      args: [account],
    });
  }

  async function redeemPrincipal() {
    const term = protocolContracts.termMarket;
    if (!term || !snapshot.ptBalance) throw new Error("No redeemable PT position was found.");
    const { account, client } = await requireWriteContext();
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: term,
      abi: termMarketAbi,
      functionName: "redeemPrincipal",
      args: [snapshot.ptBalance, account],
    });
  }

  async function claimCashflowReward() {
    const cashflow = protocolContracts.cashflowMarket;
    if (!cashflow) throw new Error("The project cashflow market is not configured.");
    const { account, client } = await requireWriteContext();
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: cashflow,
      abi: cashflowMarketAbi,
      functionName: "claimReward",
      args: [account],
    });
  }

  async function redeemCashflowPrincipal() {
    const cashflow = protocolContracts.cashflowMarket;
    if (!cashflow || !snapshot.cashflowPtBalance) {
      throw new Error("No redeemable project cashflow PT position was found.");
    }
    const { account, client } = await requireWriteContext();
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: cashflow,
      abi: cashflowMarketAbi,
      functionName: "redeemPrincipal",
      args: [snapshot.cashflowPtBalance, account],
    });
  }

  async function submitBorrow() {
    const lending = protocolContracts.lendingMarket;
    if (!lending) throw new Error("The lending market address is not configured.");
    const amount = parseUsdc(borrowAmount);
    if (amount === BigInt(0)) throw new Error("Enter an amount greater than zero.");
    const { account, client } = await requireWriteContext();

    if (borrowMode === "repay") {
      await ensureAllowance(ARC_USDC_ADDRESS, lending, amount, "USDC");
      return client.writeContract({
        account,
        chain: arcTestnet,
        address: lending,
        abi: lendingMarketAbi,
        functionName: "repay",
        args: [amount, account],
      });
    }

    const collateral = parseUsdc(collateralAmount || "0");
    if (collateral > BigInt(0)) {
      if (!snapshot.principalToken) throw new Error("The PT token address is unavailable.");
      await ensureAllowance(snapshot.principalToken, lending, collateral, "PT");
      setTx({ status: "pending", label: "Supply PT collateral", message: "Confirm collateral supply." });
      const collateralHash = await client.writeContract({
        account,
        chain: arcTestnet,
        address: lending,
        abi: lendingMarketAbi,
        functionName: "supplyCollateral",
        args: [collateral, account],
      });
      await waitFor(collateralHash, "Supply PT collateral");
    }

    return client.writeContract({
      account,
      chain: arcTestnet,
      address: lending,
      abi: lendingMarketAbi,
      functionName: "borrow",
      args: [amount, account, account],
    });
  }

  async function submitLoop() {
    const { termMarket, lendingMarket, loopRouter } = protocolContracts;
    if (!termMarket || !lendingMarket || !loopRouter) {
      throw new Error("Term, lending, and loop contract addresses are required.");
    }
    const initialAssets = parseUsdc(loopAmount);
    if (initialAssets === BigInt(0)) throw new Error("Enter an amount greater than zero.");
    const steps = Math.min(5, parsePositiveInteger(loopSteps, 3));
    const targetLtvBps = Math.round(Math.min(80, Math.max(1, Number(loopLtv) || 55)) * 100);
    const maximumAddedDebtAssets = parseUsdc(loopDebtCap.trim() || recommendedDebtCapInput || "0");
    if (snapshot.maxLtvBps !== undefined && BigInt(targetLtvBps) > snapshot.maxLtvBps) {
      throw new Error(`Target LTV exceeds this market's ${formatBps(snapshot.maxLtvBps)} maximum.`);
    }
    const { account, client } = await requireWriteContext();
    await ensureAllowance(ARC_USDC_ADDRESS, loopRouter, initialAssets, "USDC");

    if (!snapshot.isLoopOperator) {
      setTx({ status: "pending", label: "Authorize Loop Router", message: "Confirm one-time operator access." });
      const operatorHash = await client.writeContract({
        account,
        chain: arcTestnet,
        address: lendingMarket,
        abi: lendingMarketAbi,
        functionName: "setOperator",
        args: [loopRouter, true],
      });
      await waitFor(operatorHash, "Authorize Loop Router");
    }

    const deadline = BigInt(Math.floor(Date.now() / 1_000) + 15 * 60);
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: loopRouter,
      abi: loopRouterAbi,
      functionName: "openLoop",
      args: [
        termMarket,
        lendingMarket,
        initialAssets,
        steps,
        targetLtvBps,
        initialAssets,
        maximumAddedDebtAssets,
        deadline,
      ],
    });
  }

  async function submitReserve() {
    const safety = protocolContracts.safetyModule;
    if (!safety) throw new Error("The Safety Module address is not configured.");
    const amount = parseUsdc(reserveAmount);
    if (amount === BigInt(0)) throw new Error("Enter an amount greater than zero.");
    const { account, client } = await requireWriteContext();

    if (reserveMode === "deposit") {
      await ensureAllowance(ARC_USDC_ADDRESS, safety, amount, "USDC");
      return client.writeContract({
        account,
        chain: arcTestnet,
        address: safety,
        abi: safetyModuleAbi,
        functionName: "deposit",
        args: [amount, account],
      });
    }

    return client.writeContract({
      account,
      chain: arcTestnet,
      address: safety,
      abi: safetyModuleAbi,
      functionName: "requestRedeem",
      args: [amount],
    });
  }

  async function executeReserveWithdrawal() {
    const safety = protocolContracts.safetyModule;
    if (!safety) throw new Error("The Safety Module address is not configured.");
    const { account, client } = await requireWriteContext();
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: safety,
      abi: safetyModuleAbi,
      functionName: "executeRedeem",
      args: [account],
    });
  }

  async function fillQuote() {
    const settlement = protocolContracts.rfqSettlement;
    if (!settlement) throw new Error("The RFQ Settlement address is not configured.");
    const parsed = JSON.parse(quote) as {
      order: {
        maker: Address;
        taker: Address;
        sellToken: Address;
        buyToken: Address;
        sellAmount: string;
        buyAmount: string;
        maxFeeBps: string | number;
        expiry: string;
        nonce: string;
      };
      signature: Hex;
    };
    if (!parsed.order || !parsed.signature) throw new Error("Paste a complete signed Riccati RFQ quote.");
    const maxFeeBps = Number(parsed.order.maxFeeBps);
    if (!Number.isInteger(maxFeeBps) || maxFeeBps < 0 || maxFeeBps > 100) {
      throw new Error("The signed maxFeeBps must be an integer from 0 to 100.");
    }
    if (snapshot.rfqFeeBps !== undefined && BigInt(maxFeeBps) < snapshot.rfqFeeBps) {
      throw new Error(`This quote caps fees at ${maxFeeBps} bp, below the live ${snapshot.rfqFeeBps.toString()} bp fee.`);
    }
    const { account, client } = await requireWriteContext();
    const buyAmount = BigInt(parsed.order.buyAmount);
    await ensureAllowance(parsed.order.buyToken, settlement, buyAmount, "quote token");
    return client.writeContract({
      account,
      chain: arcTestnet,
      address: settlement,
      abi: rfqSettlementAbi,
      functionName: "fill",
      args: [{
        maker: parsed.order.maker,
        taker: parsed.order.taker,
        sellToken: parsed.order.sellToken,
        buyToken: parsed.order.buyToken,
        sellAmount: BigInt(parsed.order.sellAmount),
        buyAmount,
        maxFeeBps,
        expiry: BigInt(parsed.order.expiry),
        nonce: BigInt(parsed.order.nonce),
      }, parsed.signature],
    });
  }

  function selectTab(tab: TabId) {
    setActiveTab(tab);
    setMobileNavOpen(false);
  }

  async function launchCircleFaucet(address: Address) {
    const faucetWindow = window.open(CIRCLE_FAUCET_URL, "_blank", "noopener,noreferrer");
    const walletKey = address.toLowerCase();
    try {
      await copyText(address);
      setFaucetFeedback({
        walletKey,
        tone: faucetWindow ? "success" : "neutral",
        message: faucetWindow
          ? "Address copied. Paste it in Circle, complete reCAPTCHA, then request USDC."
          : "Address copied. Your browser blocked the new tab, so use Open Circle faucet below.",
      });
    } catch {
      setFaucetFeedback({
        walletKey,
        tone: "neutral",
        message: "Circle is open. Copy your recipient address below, then paste it into the faucet.",
      });
    }
  }

  async function prepareArcFaucet() {
    setFaucetOpen(true);

    if (!wallet.address) {
      setFaucetFeedback({
        walletKey: "disconnected",
        tone: "neutral",
        message: "Approve the wallet connection. Riccati will select Arc Testnet next.",
      });
      const address = await wallet.connect();
      if (!address) {
        setFaucetFeedback({
          walletKey: "disconnected",
          tone: "error",
          message: "Wallet setup was not completed. Try again and approve both wallet prompts.",
        });
        return;
      }
      await launchCircleFaucet(address);
      return;
    }

    if (!wallet.isArcChain) {
      setFaucetFeedback({
        walletKey: wallet.address.toLowerCase(),
        tone: "neutral",
        message: "Approve the network request to continue on Arc Testnet.",
      });
      const switched = await wallet.switchToArc();
      if (!switched) {
        setFaucetFeedback({
          walletKey: wallet.address.toLowerCase(),
          tone: "error",
          message: "Arc Testnet was not selected. Approve the network prompt, then try again.",
        });
        return;
      }
    }

    await launchCircleFaucet(wallet.address);
  }

  async function copyFaucetAddress() {
    if (!wallet.address) return;
    try {
      await copyText(wallet.address);
      setFaucetFeedback({
        walletKey: wallet.address.toLowerCase(),
        tone: "success",
        message: "Recipient address copied.",
      });
    } catch {
      setFaucetFeedback({
        walletKey: wallet.address.toLowerCase(),
        tone: "error",
        message: "Copy was blocked. Select the address and copy it manually.",
      });
    }
  }

  async function refreshFaucetBalance() {
    if (!wallet.address || !wallet.isArcChain) return;
    const walletKey = wallet.address.toLowerCase();
    setFaucetRefreshing(true);
    try {
      await refresh();
      setFaucetFeedback({
        walletKey,
        tone: "success",
        message: "Balance checked. Circle transfers can take a moment to appear.",
      });
    } catch (error) {
      setFaucetFeedback({
        walletKey,
        tone: "error",
        message: shortError(error),
      });
    } finally {
      setFaucetRefreshing(false);
    }
  }

  const yieldFee = snapshot.yieldFeeBps ?? launchFees.yield;
  const originationFee = snapshot.originationFeeBps ?? launchFees.borrow;
  const reserveFactor = snapshot.reserveFactorBps ?? launchFees.reserve;
  const loopFee = snapshot.loopFeeBps ?? launchFees.loop;
  const rfqFee = snapshot.rfqFeeBps ?? launchFees.rfq;
  const activeProduct = tabs.find((tab) => tab.id === activeTab) ?? tabs[0];
  const faucetWalletKey = wallet.address?.toLowerCase() ?? "disconnected";
  const visibleFaucetFeedback = faucetFeedback?.walletKey === faucetWalletKey
    ? faucetFeedback
    : undefined;
  const faucetMessage = visibleFaucetFeedback?.message ?? (
    !connected
      ? "Connect once. Riccati will add or select Arc Testnet before opening Circle."
      : !wallet.isArcChain
        ? "Switch this wallet to Arc Testnet before requesting test funds."
        : "Ready. Your Arc address will be copied before the official faucet opens."
  );
  const faucetActionLabel = wallet.connecting
    ? "Connecting…"
    : !connected
      ? "Connect & continue"
      : !wallet.isArcChain
        ? "Switch & continue"
        : "Copy address & open faucet";
  const writeStatus = !isCoreDeploymentConfigured
    ? "Contracts locked"
    : !connected
      ? "Wallet required"
      : wallet.isArcChain
        ? "Ready"
        : "Wrong network";

  return (
    <div className="app-shell riccati-product">
      <aside className={`sidebar ${mobileNavOpen ? "sidebar-open" : ""}`} aria-label="Riccati product navigation">
        {/* eslint-disable-next-line @next/next/no-html-link-for-pages -- Full navigation avoids vinext's next/link hydration issue. */}
        <a className="brand-lockup" href="/" aria-label="Back to Riccati overview">
          <span className="brand-mark" aria-hidden="true"><span /></span>
          <div>
            <strong>RICCATI</strong>
            <span>TERM CAPITAL</span>
          </div>
        </a>

        <nav className="product-nav" role="tablist" aria-label="Protocol products">
          {tabs.map((tab) => (
            <button
              key={tab.id}
              type="button"
              role="tab"
              id={`tab-${tab.id}`}
              aria-selected={activeTab === tab.id}
              aria-controls={`panel-${tab.id}`}
              className={activeTab === tab.id ? "nav-item active" : "nav-item"}
              onClick={() => selectTab(tab.id)}
            >
              <span className={`nav-symbol nav-symbol-${tab.id}`} aria-hidden="true"><i /></span>
              <span className="nav-copy"><strong>{tab.label}</strong><small>{tab.kicker}</small></span>
              <span className="nav-arrow" aria-hidden="true">›</span>
            </button>
          ))}
        </nav>

        <div className="sidebar-foot">
          <div className="chain-chip"><span className={snapshot.rpcOnline ? "pulse online" : "pulse"} /> Arc Testnet</div>
          <div className="sidebar-links">
            <a href="/docs">Read the docs</a>
            {/* eslint-disable-next-line @next/next/no-html-link-for-pages -- Full navigation avoids vinext's next/link hydration issue. */}
            <a href="/">About Riccati</a>
            <a href={ARC_TESTNET_EXPLORER} target="_blank" rel="noreferrer">Arcscan <span aria-hidden="true">↗</span></a>
          </div>
        </div>
      </aside>

      <div className="main-frame">
        <header className="topbar">
          <button
            type="button"
            className="mobile-menu"
            aria-expanded={mobileNavOpen}
            aria-label="Toggle product navigation"
            onClick={() => setMobileNavOpen((value) => !value)}
          >
            <span /><span />
          </button>
          <div className="topbar-context">
            <strong>{activeProduct.label}</strong>
            <span className={`testnet-badge ${wallet.address && !wallet.isArcChain ? "wrong" : ""}`}>
              {wallet.address ? (wallet.isArcChain ? "Wallet on Arc" : "Wrong network") : "Arc testnet"}
            </span>
            <span className="network-links">
              <a href="/docs">Docs</a>
              <button type="button" onClick={() => void prepareArcFaucet()}>Get test USDC ↗</button>
            </span>
          </div>
          <div className="wallet-area">
            {wallet.walletError && <span className="wallet-error" role="alert">{shortError(new Error(wallet.walletError))}</span>}
            {!connected ? (
              <button className="wallet-button" type="button" onClick={() => void wallet.connect()} disabled={wallet.connecting}>
                <span className="wallet-dot" /> {wallet.connecting ? "Connecting…" : "Connect wallet"}
              </button>
            ) : !wallet.isArcChain ? (
              <button className="wallet-button wrong-network" type="button" onClick={() => void wallet.switchToArc()}>
                Switch to Arc
              </button>
            ) : (
              <button className="wallet-button connected" type="button" onClick={wallet.disconnect} aria-label="Disconnect wallet">
                <span className="wallet-balance">{formatToken(snapshot.usdcBalance)} USDC</span>
                <span>{compactAddress(wallet.address)}</span>
              </button>
            )}
          </div>
        </header>

        <main className="dashboard">
          {!isCoreDeploymentConfigured && (
            <section className="deployment-banner" aria-labelledby="deployment-title">
              <div className="deployment-icon" aria-hidden="true">!</div>
              <div>
                <p className="eyebrow">Preview mode</p>
                <h2 id="deployment-title">Transactions are not available yet.</h2>
                <p>You can explore every market now. Actions unlock when the testnet contracts are connected.</p>
              </div>
              <details>
                <summary>Developer details</summary>
                <ul>
                  {missingContractKeys.map((key) => <li key={key}><code>{requiredEnvironmentVariables[key]}</code></li>)}
                </ul>
              </details>
            </section>
          )}

          <section className="product-overview" aria-labelledby="workspace-title">
            <div className="overview-copy">
              <p className="workspace-kicker">{activeProduct.kicker}</p>
              <h1 id="workspace-title">{activeProduct.label}</h1>
              <p>{activeProduct.description}</p>
            </div>

            <dl className="readiness-grid" aria-label="Transaction readiness">
              <div>
                <dt>Network</dt>
                <dd className={wallet.address && !wallet.isArcChain ? "limited" : ""}>
                  <span className={snapshot.rpcOnline && (!wallet.address || wallet.isArcChain) ? "status-dot online" : "status-dot"} />
                  {wallet.address && !wallet.isArcChain ? "Switching required" : snapshot.rpcOnline ? "Arc is ready" : "Arc unavailable"}
                </dd>
              </div>
              <div>
                <dt>Wallet</dt>
                <dd>{wallet.address ? compactAddress(wallet.address) : "Connect to begin"}</dd>
              </div>
              <div>
                <dt>Transactions</dt>
                <dd className={writeStatus === "Ready" ? "ready" : "limited"}>{writeStatus}</dd>
              </div>
            </dl>
          </section>

          {faucetOpen && (
            <section className="faucet-panel" aria-labelledby="faucet-title">
              <span className="faucet-symbol" aria-hidden="true"><i /></span>
              <div className="faucet-copy">
                <p>ARC TESTNET FAUCET</p>
                <h2 id="faucet-title">Get test USDC for gas and deposits.</h2>
                <p className={`faucet-message ${visibleFaucetFeedback?.tone ?? "neutral"}`} role="status" aria-live="polite">
                  {faucetMessage}
                </p>
                {wallet.address && (
                  <div className="faucet-address">
                    <span>Recipient</span>
                    <code title={wallet.address}>{compactAddress(wallet.address)}</code>
                    <button type="button" onClick={() => void copyFaucetAddress()}>Copy</button>
                  </div>
                )}
                <small>
                  App balance: {formatToken(snapshot.usdcBalance)} USDC · Circle currently sends 20 test USDC per address and network every 2 hours. Test assets have no real value.
                </small>
              </div>
              <div className="faucet-actions">
                <button className="faucet-primary" type="button" onClick={() => void prepareArcFaucet()} disabled={wallet.connecting}>
                  {faucetActionLabel}<span aria-hidden="true">↗</span>
                </button>
                <div>
                  <a href={CIRCLE_FAUCET_URL} target="_blank" rel="noreferrer">Open Circle faucet</a>
                  {wallet.address && wallet.isArcChain && (
                    <button type="button" onClick={() => void refreshFaucetBalance()} disabled={faucetRefreshing}>
                      {faucetRefreshing ? "Checking…" : "Refresh balance"}
                    </button>
                  )}
                </div>
                <button className="faucet-close" type="button" onClick={() => setFaucetOpen(false)} aria-label="Close test USDC panel">×</button>
              </div>
            </section>
          )}

          <details className="market-overview-disclosure">
            <summary>
              <span>Market overview</span>
              <strong>{formatUsd(snapshot.availableLiquidity)} available</strong>
            </summary>
            <section className="metric-strip" aria-label="Protocol overview">
              <Metric label="Term principal" value={formatUsd(snapshot.totalPrincipal)} note={marketLive ? "Live onchain" : "Awaiting deployment"} />
              <Metric label="USDC liquidity" value={formatUsd(snapshot.availableLiquidity)} note={`Utilization ${formatPercentFromWad(snapshot.utilization)}`} />
              <Metric label="Variable borrow" value={formatPercentFromWad(snapshot.borrowRate)} note={`Max LTV ${formatBps(snapshot.maxLtvBps)}`} />
              <Metric label="Junior reserve" value={formatUsd(snapshot.reserveAssets)} note="Real USDC only" accent />
            </section>
          </details>

          <section className="workspace-grid">
            <div className="product-panel" role="tabpanel" id={`panel-${activeTab}`} aria-labelledby={`tab-${activeTab}`}>
              {activeTab === "earn" && (
                <ProductSection kicker="USDC savings" title="Put your USDC to work" description="Supply USDC and earn interest paid by overcollateralized borrowers. The displayed rate does not include token incentives.">
                  <ModeSwitch value={earnMode} options={[{ id: "deposit", label: "Supply" }, { id: "withdraw", label: "Withdraw" }]} onChange={(value) => setEarnMode(value as typeof earnMode)} />
                  <AmountField id="earn-amount" label={earnMode === "deposit" ? "USDC to supply" : "USDC to withdraw"} value={earnAmount} onChange={setEarnAmount} balance={earnMode === "deposit" ? snapshot.usdcBalance : snapshot.lenderShares} symbol="USDC" />
                  <div className="quote-box">
                    <InfoRow label="Current borrow APR" value={formatPercentFromWad(snapshot.borrowRate)} />
                    <InfoRow label="Available liquidity" value={formatUsd(snapshot.availableLiquidity)} />
                    <InfoRow label="Protocol reserve factor" value={formatBps(reserveFactor)} />
                  </div>
                  <ProtocolButton ready={transactionReady && Boolean(protocolContracts.lendingMarket)} pending={tx.status === "pending"} onClick={() => void runAction(earnMode === "deposit" ? "Supply USDC" : "Withdraw USDC", submitEarn)}>
                    {earnMode === "deposit" ? "Supply USDC" : "Withdraw USDC"}
                  </ProtocolButton>
                  <RiskNote tone="neutral">Supplier returns vary with utilization. Bad debt is isolated to this market and may reduce withdrawal value.</RiskNote>
                </ProductSection>
              )}

              {activeTab === "split" && (
                <ProductSection
                  kicker={splitMarket === "term" ? "Principal and cash flow" : "Project cash flow"}
                  title="Choose what you want to own"
                  description={splitMarket === "term"
                    ? "Split USDC into a principal claim at maturity and a transferable claim on every realized yield payment before then."
                    : "Separate a project's principal asset from real creator or launchpad fees transferred by its dedicated notifier."}
                >
                  <ModeSwitch
                    value={splitMarket}
                    options={[{ id: "term", label: "Yield source" }, { id: "cashflow", label: "Project cashflow" }]}
                    onChange={(value) => {
                      setSplitMarket(value as typeof splitMarket);
                      setSplitMode("split");
                      setSplitAmount("");
                    }}
                  />

                  {splitMarket === "cashflow" && !cashflowConfigured ? (
                    <>
                      <div className="quote-box">
                        <InfoRow label="Optional market" value="Not configured" />
                        <InfoRow label="Environment variable" value="NEXT_PUBLIC_RICCATI_CASHFLOW_MARKET_ADDRESS" mono />
                        <InfoRow label="Activation requirement" value="Separate real-USDC fee notifier" />
                      </div>
                      <RiskNote tone="neutral">Project cashflow activates only after a standalone market receives actual creator or launchpad fees in USDC from its dedicated notifier. A token price or promised revenue is not accepted as cash flow.</RiskNote>
                      <RiskNote tone="danger">Project-cashflow PT and YT are never accepted by Riccati lending, the Pair Vault, or Loop.</RiskNote>
                    </>
                  ) : splitMarket === "cashflow" ? (
                    <>
                      <ModeSwitch value={splitMode} options={[{ id: "split", label: "Split" }, { id: "merge", label: "Merge" }]} onChange={(value) => setSplitMode(value as typeof splitMode)} />
                      <div className="token-balance-row">
                        <MiniBalance label="Project PT" value={`${formatToken(snapshot.cashflowPtBalance, cashflowPrincipalDecimals)} PT-CF`} />
                        <MiniBalance label="Project YT" value={`${formatToken(snapshot.cashflowYtBalance, cashflowPrincipalDecimals)} YT-CF`} />
                        <MiniBalance label="Claimable fees" value={`${formatToken(snapshot.cashflowPendingReward, cashflowRewardDecimals)} ${cashflowRewardSymbol}`} />
                      </div>
                      <AmountField
                        id="cashflow-split-amount"
                        label={splitMode === "split" ? `${cashflowPrincipalSymbol} principal to split` : "Project PT + YT to merge"}
                        value={splitAmount}
                        onChange={setSplitAmount}
                        balance={splitMode === "split" ? snapshot.cashflowPrincipalAssetBalance : snapshot.cashflowPtBalance}
                        symbol={splitMode === "split" ? cashflowPrincipalSymbol : "units"}
                        decimals={cashflowPrincipalDecimals}
                      />
                      <div className="split-preview">
                        <div><span>You provide</span><strong>{splitAmount || "0"} {splitMode === "split" ? cashflowPrincipalSymbol : "PT-CF + YT-CF"}</strong></div>
                        <span className="preview-arrow" aria-hidden="true">→</span>
                        <div><span>You receive</span><strong>{splitAmount || "0"} {splitMode === "split" ? "PT-CF + YT-CF" : `${cashflowPrincipalSymbol}*`}</strong></div>
                      </div>
                      <div className="quote-box compact-box">
                        <InfoRow label="Cashflow fee" value={formatBps(snapshot.cashflowFeeBps)} />
                        <InfoRow label="Project maturity" value={formatDate(snapshot.cashflowMaturity)} />
                        <InfoRow label="New splits" value={snapshot.cashflowSplitsPaused ? "Paused" : "Open"} />
                      </div>
                      <ProtocolButton
                        ready={transactionReady && Boolean(protocolContracts.cashflowMarket) && Boolean(snapshot.cashflowPrincipalAsset) && (splitMode !== "split" || !snapshot.cashflowSplitsPaused)}
                        pending={tx.status === "pending"}
                        onClick={() => void runAction(splitMode === "split" ? `Split ${cashflowPrincipalSymbol}` : "Merge project PT + YT", submitSplit)}
                      >
                        {splitMode === "split" ? "Split into project PT + YT" : `Merge to ${cashflowPrincipalSymbol}`}
                      </ProtocolButton>
                      <div className="secondary-actions">
                        <button type="button" disabled={!transactionReady || !snapshot.cashflowPendingReward} onClick={() => void runAction("Claim project cashflow", claimCashflowReward)}>Claim {formatToken(snapshot.cashflowPendingReward, cashflowRewardDecimals)} {cashflowRewardSymbol}</button>
                        <button type="button" disabled={!transactionReady || snapshot.cashflowMaturity === undefined || Number(snapshot.cashflowMaturity) * 1_000 > observedNow || !snapshot.cashflowPtBalance} onClick={() => void runAction("Redeem project PT", redeemCashflowPrincipal)}>Redeem matured project PT</button>
                      </div>
                      <RiskNote tone="danger">This market tokenizes only principal and separately transferred real fees. Its PT and YT never enter lending, the Pair Vault, or Loop as collateral.</RiskNote>
                    </>
                  ) : (
                    <>
                      <ModeSwitch value={splitMode} options={[{ id: "split", label: "Split" }, { id: "merge", label: "Merge" }, { id: "pair", label: "Pair vault" }]} onChange={(value) => setSplitMode(value as typeof splitMode)} />
                      <div className="token-balance-row">
                        <MiniBalance label="PT balance" value={`${formatToken(snapshot.ptBalance)} PT`} />
                        <MiniBalance label="YT balance" value={`${formatToken(snapshot.ytBalance)} YT`} />
                        <MiniBalance label="Claimable" value={`${formatToken(snapshot.pendingYield)} USDC`} />
                      </div>
                      <AmountField id="split-amount" label={splitMode === "split" ? "USDC to split" : splitMode === "merge" ? "PT + YT to merge" : "PT + YT to pair"} value={splitAmount} onChange={setSplitAmount} balance={splitMode === "split" ? snapshot.usdcBalance : snapshot.ptBalance} symbol={splitMode === "split" ? "USDC" : "units"} />
                      <div className="split-preview">
                        <div><span>You provide</span><strong>{splitAmount || "0"} {splitMode === "split" ? "USDC" : "PT + YT"}</strong></div>
                        <span className="preview-arrow" aria-hidden="true">→</span>
                        <div><span>You receive</span><strong>{splitAmount || "0"} {splitMode === "split" ? "PT + YT" : splitMode === "pair" ? "PAIR" : "USDC*"}</strong></div>
                      </div>
                      <ProtocolButton ready={transactionReady && Boolean(protocolContracts.termMarket)} pending={tx.status === "pending"} onClick={() => void runAction(splitMode === "split" ? "Split USDC" : splitMode === "merge" ? "Merge PT + YT" : "Deposit pair", submitSplit)}>
                        {splitMode === "split" ? "Split into PT + YT" : splitMode === "merge" ? "Merge to USDC" : "Lock paired collateral"}
                      </ProtocolButton>
                      <div className="secondary-actions">
                        <button type="button" disabled={!transactionReady || !snapshot.pendingYield} onClick={() => void runAction("Claim YT cash flow", claimYield)}>Claim {formatToken(snapshot.pendingYield)} USDC</button>
                        <button type="button" disabled={!transactionReady || snapshot.marketMaturity === undefined || Number(snapshot.marketMaturity) * 1_000 > observedNow || !snapshot.ptBalance} onClick={() => void runAction("Redeem matured PT", redeemPrincipal)}>Redeem matured PT</button>
                      </div>
                      <RiskNote tone="warning">PT is a claim on the accounting asset, not a guarantee against losses in the underlying yield source. YT expires at zero.</RiskNote>
                    </>
                  )}
                </ProductSection>
              )}

              {activeTab === "trade" && (
                <ProductSection kicker="Direct trade" title="Complete a private term trade" description="Review the tokens, amounts, expiration, and signature. Riccati settles the signed quote without holding inventory.">
                  <label className="field-label" htmlFor="rfq-quote"><span>Signed quote payload</span><small>Base-unit amounts</small></label>
                  <textarea id="rfq-quote" className="quote-textarea" value={quote} onChange={(event) => setQuote(event.target.value)} spellCheck={false} />
                  <div className="quote-box compact-box">
                    <InfoRow label="Taker fee" value={formatBps(rfqFee)} />
                    <InfoRow label="Signed fee ceiling" value={quoteFeeLimit} />
                    <InfoRow label="Settlement" value="Atomic" />
                    <InfoRow label="RFQ contract" value={compactAddress(protocolContracts.rfqSettlement)} mono />
                  </div>
                  <ProtocolButton ready={transactionReady && Boolean(protocolContracts.rfqSettlement) && !snapshot.rfqPaused} pending={tx.status === "pending"} onClick={() => void runAction("Fill signed RFQ", fillQuote)}>Validate & fill quote</ProtocolButton>
                  <RiskNote tone="neutral">The signed maxFeeBps is a hard taker-fee ceiling. The fill reverts if the live fee rises above it; a settled fill is final.</RiskNote>
                </ProductSection>
              )}

              {activeTab === "borrow" && (
                <ProductSection kicker="Borrow against PT" title="Borrow without selling your principal" description="Lock PT as collateral and receive USDC today. This market has its own limits, price feed, and risk boundary.">
                  <ModeSwitch value={borrowMode} options={[{ id: "borrow", label: "Borrow" }, { id: "repay", label: "Repay" }]} onChange={(value) => setBorrowMode(value as typeof borrowMode)} />
                  {borrowMode === "borrow" && <AmountField id="collateral-amount" label="PT collateral" value={collateralAmount} onChange={setCollateralAmount} balance={snapshot.ptBalance} symbol="PT" />}
                  <AmountField id="borrow-amount" label={borrowMode === "borrow" ? "USDC to borrow" : "USDC to repay"} value={borrowAmount} onChange={setBorrowAmount} balance={borrowMode === "repay" ? snapshot.usdcBalance : snapshot.availableLiquidity} symbol="USDC" />
                  <div className="health-card">
                    <div><span>Your debt</span><strong>{formatUsd(snapshot.debtBalance)}</strong></div>
                    <div><span>Health factor</span><strong className={snapshot.healthFactor !== undefined && snapshot.healthFactor < BigInt("1250000000000000000") ? "danger-text" : "safe-text"}>{formatHealthFactor(snapshot.healthFactor)}</strong></div>
                    <div className="health-track"><span style={{ width: snapshot.healthFactor && snapshot.healthFactor < BigInt("3000000000000000000") ? `${Math.max(5, Math.min(100, Number(snapshot.healthFactor) / 3e16))}%` : "100%" }} /></div>
                  </div>
                  <div className="quote-box compact-box">
                    <InfoRow label="Max / liquidation LTV" value={`${formatBps(snapshot.maxLtvBps)} / ${formatBps(snapshot.liquidationLtvBps)}`} />
                    <InfoRow label="Origination fee" value={formatBps(originationFee)} />
                    <InfoRow label="Borrow cutoff" value={formatDate(snapshot.borrowCutoff)} />
                  </div>
                  <ProtocolButton ready={transactionReady && Boolean(protocolContracts.lendingMarket) && !snapshot.borrowPaused} pending={tx.status === "pending"} onClick={() => void runAction(borrowMode === "borrow" ? "Borrow USDC" : "Repay USDC", submitBorrow)}>
                    {borrowMode === "borrow" ? "Supply PT & borrow" : "Repay debt"}
                  </ProtocolButton>
                  <RiskNote tone="danger">If your health factor reaches 1.00, liquidators can seize PT. Variable interest can move the position toward liquidation.</RiskNote>
                </ProductSection>
              )}

              {activeTab === "loop" && (
                <ProductSection kicker="Guided leverage" title="Amplify your cash-flow exposure" description="Riccati repeats the split and borrow cycle in one transaction. You keep the YT, along with the debt and liquidation risk.">
                  <AmountField id="loop-amount" label="Initial USDC" value={loopAmount} onChange={setLoopAmount} balance={snapshot.usdcBalance} symbol="USDC" />
                  <div className="dual-inputs">
                    <label><span>Loop steps</span><select value={loopSteps} onChange={(event) => setLoopSteps(event.target.value)}><option value="2">2 steps</option><option value="3">3 steps</option><option value="4">4 steps</option><option value="5">5 steps</option></select></label>
                    <label><span>Target LTV</span><div className="suffix-input"><input type="number" min="1" max={snapshot.maxLtvBps ? Number(snapshot.maxLtvBps) / 100 : 80} value={loopLtv} onChange={(event) => setLoopLtv(event.target.value)} /><b>%</b></div></label>
                  </div>
                  <div className="leverage-readout">
                    <div><span>Estimated YT exposure</span><strong>{loopProjection.exposure.toFixed(2)}×</strong></div>
                    <div className="loop-bars" aria-hidden="true">{Array.from({ length: 5 }, (_, index) => <span key={index} className={index < Number(loopSteps) ? "filled" : ""} style={{ height: `${100 - index * 14}%` }} />)}</div>
                    <div className="loop-flow"><span>USDC</span><i>→</i><span>PT collateral</span><i>→</i><span>more YT</span></div>
                  </div>
                  <div className="debt-cap-field">
                    <div className="debt-cap-heading">
                      <label htmlFor="loop-debt-cap">Maximum added debt</label>
                      <small>Expected {formatToken(loopProjection.expectedAddedDebt)} USDC</small>
                    </div>
                    <div className="debt-cap-controls">
                      <div className="debt-cap-amount">
                        <input
                          id="loop-debt-cap"
                          type="text"
                          inputMode="decimal"
                          value={loopDebtCap || recommendedDebtCapInput}
                          placeholder="0.00"
                          onChange={(event) => setLoopDebtCap(event.target.value)}
                        />
                        <b>USDC</b>
                      </div>
                      <label className="buffer-control">
                        <span>Buffer</span>
                        <input
                          type="number"
                          min="0"
                          max="20"
                          step="0.5"
                          value={loopDebtBuffer}
                          onChange={(event) => {
                            setLoopDebtBuffer(event.target.value);
                            setLoopDebtCap("");
                          }}
                        />
                        <b>%</b>
                      </label>
                    </div>
                    <p>Recommended cap uses the live PT oracle, current debt, origination fee, and a {Number(loopProjection.bufferBps) / 100}% safety buffer. Lowering it may make the atomic loop revert.</p>
                  </div>
                  <div className="quote-box compact-box">
                    <InfoRow label="Estimated added debt" value={`${formatToken(loopProjection.expectedAddedDebt)} USDC`} />
                    <InfoRow label="Hard debt cap" value={`${loopDebtCap || recommendedDebtCapInput || "0"} USDC`} />
                    <InfoRow label="Loop execution fee" value={formatBps(loopFee)} />
                    <InfoRow label="Borrow APR" value={formatPercentFromWad(snapshot.borrowRate)} />
                    <InfoRow label="Router authorization" value={snapshot.isLoopOperator ? "Active" : "Required once"} />
                  </div>
                  <ProtocolButton ready={transactionReady && Boolean(protocolContracts.loopRouter) && !snapshot.loopPaused} pending={tx.status === "pending"} onClick={() => void runAction("Open yield loop", submitLoop)}>Open {loopProjection.exposure.toFixed(2)}× loop</ProtocolButton>
                  <RiskNote tone="danger">This position can be liquidated. maximumAddedDebtAssets is enforced atomically, but it does not prevent later interest accrual or liquidation.</RiskNote>
                </ProductSection>
              )}

              {activeTab === "reserve" && (
                <ProductSection kicker="Market protection" title="Strengthen the market reserve" description="Deposit real USDC into the junior reserve. Your jFLOW value can fall if an approved market realizes bad debt.">
                  <ModeSwitch value={reserveMode} options={[{ id: "deposit", label: "Deposit" }, { id: "withdraw", label: "Request exit" }]} onChange={(value) => setReserveMode(value as typeof reserveMode)} />
                  <div className="reserve-statement">
                    <div><span>Reserve assets</span><strong>{formatUsd(snapshot.reserveAssets)}</strong></div>
                    <div><span>Your jFLOW</span><strong>{formatToken(snapshot.reserveUserShares)} shares</strong></div>
                    <div><span>Minimum floor</span><strong>{formatUsd(snapshot.reserveFloor)}</strong></div>
                  </div>
                  <AmountField id="reserve-amount" label={reserveMode === "deposit" ? "USDC to underwrite" : "jFLOW shares to queue"} value={reserveAmount} onChange={setReserveAmount} balance={reserveMode === "deposit" ? snapshot.usdcBalance : snapshot.reserveUserShares} symbol={reserveMode === "deposit" ? "USDC" : "jFLOW"} />
                  {snapshot.withdrawalRequestShares !== undefined && snapshot.withdrawalRequestShares > BigInt(0) && (
                    <div className="withdrawal-ticket">
                      <span>{withdrawalWindowExpired ? "Exit window expired — submit a new request" : "Queued exit"}</span>
                      <strong>{formatToken(snapshot.withdrawalRequestShares)} jFLOW</strong>
                      <small>Unlocks {formatDate(snapshot.withdrawalUnlockTime)}</small>
                      <small>{Math.round(Number(reserveWithdrawalWindow) / 86_400)}-day execution window closes {formatDate(withdrawalDeadline)}</small>
                      <button type="button" disabled={!withdrawalExecutable} onClick={() => void runAction("Execute reserve withdrawal", executeReserveWithdrawal)}>{withdrawalWindowExpired ? "Expired" : "Execute"}</button>
                    </div>
                  )}
                  <ProtocolButton ready={transactionReady && Boolean(protocolContracts.safetyModule) && !snapshot.reservePaused} pending={tx.status === "pending"} onClick={() => void runAction(reserveMode === "deposit" ? "Deposit reserve USDC" : "Queue jFLOW exit", submitReserve)}>
                    {reserveMode === "deposit" ? "Mint jFLOW at NAV" : "Start cooldown"}
                  </ProtocolButton>
                  <RiskNote tone="warning">jFLOW is not pegged, transferable, protocol collateral, or deposit insurance. Exit waits {snapshot.reserveCooldown ? Math.round(Number(snapshot.reserveCooldown) / 86_400) : "7–30"} days, then must execute within the {Math.round(Number(reserveWithdrawalWindow) / 86_400)}-day window. If it expires, submit a new request. Every exit must preserve the reserve floor.</RiskNote>
                </ProductSection>
              )}
            </div>

            <aside className="market-rail" aria-label="Market and risk details">
              <div className="rail-card maturity-card">
                <div className="rail-head"><span>Current term</span><span className={marketLive ? "live-pill" : "draft-pill"}>{marketLive ? "Live" : "Preview"}</span></div>
                <h3>USDC · 90 days</h3>
                <p>{timeRemaining(snapshot.marketMaturity, observedNow)}</p>
                <div className="term-price"><span>Reference PT price</span><strong>{snapshot.principalRate ? `${(Number(snapshot.principalRate) / 1e16).toFixed(2)}¢` : "—"}</strong></div>
                <InfoRow label="Maturity" value={formatDate(snapshot.marketMaturity)} />
                <InfoRow label="Principal outstanding" value={formatUsd(snapshot.totalPrincipal)} />
                <InfoRow label="Splits" value={snapshot.splitsPaused ? "Paused" : marketLive ? "Open" : "Unavailable"} />
              </div>

              <details className="rail-disclosure">
                <summary><span>Fees</span><small>View fee schedule</small></summary>
                <div className="disclosure-content fee-card">
                  <FeeLine label="YT cash flow" value={formatBps(yieldFee)} fill="60%" />
                  <FeeLine label="Borrow origination" value={`${Number(originationFee)} bp`} fill="18%" />
                  <FeeLine label="Interest reserve" value={formatBps(reserveFactor)} fill="78%" />
                  <FeeLine label="Loop execution" value={`${Number(loopFee)} bp`} fill="12%" />
                  <p className="fee-footnote">No fee for minting, merging, repaying, or redeeming at maturity.</p>
                </div>
              </details>

              <details className="rail-disclosure">
                <summary><span>How risk is contained</span><small>Three safeguards</small></summary>
                <div className="disclosure-content risk-card">
                  <ul>
                    <li><span className="risk-check">✓</span><div><strong>Only term PT is collateral</strong><small>Project cash-flow tokens never enter lending or Loop.</small></div></li>
                    <li><span className="risk-check">✓</span><div><strong>The reserve holds real USDC</strong><small>Token market capitalization cannot expand credit.</small></div></li>
                    <li><span className="risk-check">✓</span><div><strong>Markets launch selectively</strong><small>Lending stays disabled without reliable pricing and liquidity.</small></div></li>
                  </ul>
                </div>
              </details>

              <details className="rail-disclosure contract-disclosure">
                <summary><span>Contracts</span><small>Technical details</small></summary>
                <div className="contract-links disclosure-content">
                  {Object.entries(protocolContracts).slice(0, 4).map(([key, address]) => address ? (
                    <a key={key} href={explorerAddress(address)} target="_blank" rel="noreferrer"><span>{key.replace(/([A-Z])/g, " $1")}</span><code>{compactAddress(address)}</code></a>
                  ) : (
                    <div key={key}><span>{key.replace(/([A-Z])/g, " $1")}</span><code>Not deployed</code></div>
                  ))}
                </div>
              </details>
            </aside>
          </section>

          <footer className="dashboard-footer">
            <div><span className="brand-mark small" aria-hidden="true"><span /></span><p><strong>riccati.finance</strong><br />Programmable term capital on Arc.</p></div>
            <p>Public Testnet · No real-value assets · Not audited · CCTP-ready, bridge UI not enabled<br />Last read {snapshot.updatedAt ? new Date(snapshot.updatedAt).toLocaleTimeString() : "pending"} · Block {snapshot.blockNumber?.toString() ?? "—"}</p>
          </footer>
        </main>
      </div>

      {tx.status !== "idle" && (
        <div className={`transaction-toast ${tx.status}`} role="status" aria-live="polite">
          <span className="toast-status" aria-hidden="true">{tx.status === "pending" ? "···" : tx.status === "success" ? "✓" : "!"}</span>
          <div><strong>{tx.label}</strong><p>{tx.message}</p>{tx.hash && <a href={explorerTransaction(tx.hash)} target="_blank" rel="noreferrer">View transaction ↗</a>}</div>
          {tx.status !== "pending" && <button type="button" aria-label="Dismiss transaction notice" onClick={() => setTx({ status: "idle" })}>×</button>}
        </div>
      )}

      {mobileNavOpen && <button type="button" className="nav-scrim" aria-label="Close navigation" onClick={() => setMobileNavOpen(false)} />}
      {loading && <div className="loading-line" aria-label="Loading protocol data" />}
    </div>
  );
}

function ProductSection({ kicker, title, description, children }: { kicker: string; title: string; description: string; children: React.ReactNode }) {
  return <div className="product-section"><div className="section-heading"><p className="eyebrow">{kicker}</p><h2>{title}</h2><p>{description}</p></div>{children}</div>;
}

function Metric({ label, value, note, accent = false }: { label: string; value: string; note: string; accent?: boolean }) {
  return <div className={`metric ${accent ? "accent" : ""}`}><span>{label}</span><strong>{value}</strong><small>{note}</small></div>;
}

function ModeSwitch({ value, options, onChange }: { value: string; options: Array<{ id: string; label: string }>; onChange: (value: string) => void }) {
  return <div className="mode-switch" role="group" aria-label="Transaction mode">{options.map((option) => <button key={option.id} type="button" className={value === option.id ? "selected" : ""} aria-pressed={value === option.id} onClick={() => onChange(option.id)}>{option.label}</button>)}</div>;
}

function AmountField({ id, label, value, onChange, balance, symbol, decimals = 6 }: { id: string; label: string; value: string; onChange: (value: string) => void; balance?: bigint; symbol: string; decimals?: number }) {
  return <div className="amount-field"><label htmlFor={id}><span>{label}</span><small>Available {formatToken(balance, decimals)} {symbol}</small></label><div><input id={id} type="text" inputMode="decimal" autoComplete="off" placeholder="0.00" value={value} onChange={(event) => onChange(event.target.value)} /><button type="button" onClick={() => balance !== undefined && onChange(formatUnits(balance, decimals))}>MAX</button><b>{symbol}</b></div></div>;
}

function ProtocolButton({ ready, pending, onClick, children }: { ready: boolean; pending: boolean; onClick: () => void; children: React.ReactNode }) {
  return <button type="button" className="protocol-action" disabled={!ready || pending} onClick={onClick}><span>{pending ? "Transaction pending…" : ready ? children : "Deployment required"}</span><i aria-hidden="true">↗</i></button>;
}

function InfoRow({ label, value, mono = false }: { label: string; value: string; mono?: boolean }) {
  return <div className="info-row"><span>{label}</span><strong className={mono ? "mono" : ""}>{value}</strong></div>;
}

function MiniBalance({ label, value }: { label: string; value: string }) {
  return <div className="mini-balance"><span>{label}</span><strong>{value}</strong></div>;
}

function RiskNote({ tone, children }: { tone: "neutral" | "warning" | "danger"; children: React.ReactNode }) {
  return <div className={`risk-note ${tone}`}><span aria-hidden="true">{tone === "danger" ? "!" : tone === "warning" ? "△" : "i"}</span><p>{children}</p></div>;
}

function FeeLine({ label, value, fill }: { label: string; value: string; fill: string }) {
  return <div className="fee-line"><div><span>{label}</span><strong>{value}</strong></div><div className="fee-track"><span style={{ width: fill }} /></div></div>;
}
