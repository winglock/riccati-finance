import { readFile } from "node:fs/promises";
import { createPublicClient, http, isAddress, parseAbi } from "viem";

const ROOT = new URL("../", import.meta.url);
const EXPECTED = Object.freeze({
  chainId: 5_042_002,
  chainIdHex: "0x4cef52",
  rpcHttp: "https://rpc.testnet.arc.network",
  rpcWs: "wss://rpc.testnet.arc.network",
  explorer: "https://testnet.arcscan.app",
  explorerApi: "https://testnet.arcscan.app/api/",
  usdc: "0x3600000000000000000000000000000000000000",
  cctpDomain: 26,
});

const [network, mainnet, protocol, cashflowConfig] = await Promise.all([
  loadJson("config/arc-testnet.json"),
  loadJson("config/arc-mainnet.json"),
  loadJson("config/protocol.json"),
  loadJson("config/cashflow-markets.example.json"),
]);

const failures = [];
const notes = [];
const check = (condition, message) => {
  if (!condition) failures.push(message);
};

for (const [field, expected] of Object.entries(EXPECTED)) {
  const actual = field === "usdc"
    ? network.contracts.usdc
    : field === "cctpDomain"
      ? network.cctp.domain
      : network[field];
  check(actual === expected, `arc-testnet.json ${field}: expected ${expected}, received ${actual}`);
}

check(network.nativeCurrency.nativeDecimals === 18, "Arc native currency decimals must be 18");
check(network.nativeCurrency.erc20AccountingDecimals === 6, "protocol ERC-20 accounting decimals must be 6");
check(network.nativeCurrency.displayDecimals === 6, "USDC display decimals must be 6");
check(network.cctp.version === 2, "Arc CCTP configuration must use V2");

for (const [name, value] of Object.entries({
  ...network.contracts,
  ...network.cctp,
  ...network.gateway,
})) {
  if (typeof value === "string") check(isAddress(value), `invalid configured address: ${name}=${value}`);
}

const mainnetMustRemainUnpublished = [
  mainnet.chainId,
  mainnet.chainIdHex,
  mainnet.rpcHttp,
  mainnet.rpcWs,
  mainnet.explorer,
  mainnet.explorerApi,
  mainnet.contractVerification,
  mainnet.confirmations,
  mainnet.nativeCurrency.nativeDecimals,
  ...Object.values(mainnet.contracts),
  mainnet.cctp.version,
  mainnet.cctp.domain,
  mainnet.cctp.tokenMessenger,
  mainnet.cctp.messageTransmitter,
  mainnet.cctp.tokenMinter,
  mainnet.gateway.wallet,
  mainnet.gateway.minter,
];
check(
  mainnet.status === "upcoming" && mainnetMustRemainUnpublished.every((value) => value === null),
  "Arc mainnet metadata must stay null until Arc publishes authoritative values",
);

const split = protocol.revenueDistribution;
check(
  split.safetyReserveBps + split.treasuryBps + split.securityFundBps === 10_000,
  "protocol revenue distribution must total 10,000 bps",
);
check(
  split.safetyReserveBps === 5_000 && split.treasuryBps === 3_000 && split.securityFundBps === 2_000,
  "protocol revenue distribution must remain 50/30/20",
);
check(protocol.fees.yieldFeeBps <= 500, "yield fee exceeds the immutable 500 bps cap");
check(protocol.fees.loopExecutionFeeBps <= 20, "loop fee exceeds the immutable 20 bps cap");
check(protocol.fees.loanOriginationFeeBps <= 20, "origination fee exceeds the immutable 20 bps cap");
check(protocol.fees.lendingReserveFactorBps <= 2_000, "reserve factor exceeds the immutable 2,000 bps cap");
check(protocol.fees.cashflowFeeBps <= 1_000, "cashflow fee exceeds the immutable 1,000 bps cap");
check(protocol.cashflowMarkets.acceptedAsLendingCollateral === false, "cashflow PT must not be lending collateral");
check(protocol.cashflowMarkets.loopRouterAllowed === false, "cashflow markets must not enter LoopRouter");
check(protocol.safetyModule.minimumBootstrapAssets === "100000000", "safety bootstrap must be at least 100 USDC");
check(protocol.safetyModule.bootstrapDecimals === 6, "safety bootstrap units must use USDC ERC-20 decimals");
check(protocol.safetyModule.startsDepositsPaused === true, "safety deposits must start paused");
for (const market of cashflowConfig.markets) {
  check(market.cashflowFeeBps <= market.cashflowFeeHardCapBps, `${market.id} cashflow fee exceeds cap`);
  check(market.lendingCollateral === false, `${market.id} must not be lending collateral`);
  check(market.loopRouterAllowed === false, `${market.id} must not be enabled in LoopRouter`);
}

if (process.argv.includes("--rpc")) {
  const client = createPublicClient({ transport: http(network.rpcHttp, { retryCount: 2, timeout: 15_000 }) });
  try {
    const liveChainId = await withRpcRetry("eth_chainId", () => client.getChainId());
    check(liveChainId === network.chainId, `RPC returned chain ${liveChainId}, expected ${network.chainId}`);

    const bytecode = await withRpcRetry("eth_getCode(USDC)", () =>
      client.getBytecode({ address: network.contracts.usdc }));
    check(Boolean(bytecode && bytecode !== "0x"), "official Arc USDC address has no bytecode through configured RPC");

    const usdcAbi = parseAbi([
      "function decimals() view returns (uint8)",
      "function symbol() view returns (string)",
    ]);
    const [decimals, symbol] = await Promise.all([
      withRpcRetry("USDC.decimals", () =>
        client.readContract({ address: network.contracts.usdc, abi: usdcAbi, functionName: "decimals" })),
      withRpcRetry("USDC.symbol", () =>
        client.readContract({ address: network.contracts.usdc, abi: usdcAbi, functionName: "symbol" })),
    ]);
    check(decimals === 6, `USDC ERC-20 interface returned ${decimals} decimals, expected 6`);
    check(symbol === "USDC", `USDC ERC-20 interface returned symbol ${symbol}, expected USDC`);
    notes.push(`live RPC chain ${liveChainId}; ${symbol} ERC-20 ${decimals} decimals`);
  } catch (error) {
    failures.push(`live RPC verification failed: ${error.shortMessage || error.message}`);
  }
}

if (failures.length > 0) {
  console.error("Riccati configuration validation failed:\n" + failures.map((item) => `- ${item}`).join("\n"));
  process.exit(1);
}

console.log(`Riccati configuration valid${notes.length ? ` (${notes.join("; ")})` : " (offline)"}.`);

async function loadJson(path) {
  return JSON.parse(await readFile(new URL(path, ROOT), "utf8"));
}

async function withRpcRetry(label, task) {
  let lastError;
  for (let attempt = 1; attempt <= 5; attempt += 1) {
    try {
      return await task();
    } catch (error) {
      lastError = error;
      if (attempt === 5) break;
      const delayMs = attempt * 1_000;
      console.warn(`${label} attempt ${attempt} failed; retrying in ${delayMs}ms.`);
      await new Promise((resolve) => setTimeout(resolve, delayMs));
    }
  }
  throw lastError;
}
