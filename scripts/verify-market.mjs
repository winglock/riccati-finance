import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { createPublicClient, http, isAddress, parseAbi } from "viem";

const artifactPath = process.argv.find((value, index) => index > 1 && !value.startsWith("--"))
  ?? process.env.MARKET_DEPLOYMENT_OUTPUT
  ?? "deployments/5042002.market.latest.json";
const activated = process.argv.includes("--activated");
const market = JSON.parse(await readFile(resolve(artifactPath), "utf8"));
const network = JSON.parse(await readFile(new URL("../config/arc-testnet.json", import.meta.url), "utf8"));
const client = createPublicClient({
  transport: http(process.env.ARC_TESTNET_RPC_URL || network.rpcHttp, { retryCount: 2, timeout: 20_000 }),
});
const failures = [];
const check = (condition, message) => {
  if (!condition) failures.push(message);
};
const sameAddress = (actual, expected, label) =>
  check(String(actual).toLowerCase() === String(expected).toLowerCase(), `${label}: ${actual} != ${expected}`);
const sameUint = (actual, expected, label) =>
  check(BigInt(actual) === BigInt(expected), `${label}: ${actual} != ${expected}`);

const addressFields = [
  "protocolAdmin",
  "guardian",
  "feeRecipient",
  "usdc",
  "yieldSource",
  "termMarket",
  "principalToken",
  "yieldToken",
  "pairVault",
  "ptOracle",
  "lendingMarket",
];
for (const field of addressFields) check(isAddress(market[field]), `missing or invalid ${field}`);
for (const field of [
  "maturity",
  "borrowCutoff",
  "ptStartingDiscountBps",
  "maxLtvBps",
  "liquidationLtvBps",
  "liquidationBonusBps",
  "originationFeeBps",
  "reserveFactorBps",
  "oracleMaxDelay",
  "baseRatePerYear",
  "slopeOnePerYear",
  "slopeTwoPerYear",
  "kinkUtilization",
  "supplyCap",
  "borrowCap",
]) {
  try {
    BigInt(market[field]);
  } catch {
    failures.push(`missing or invalid integer ${field}`);
  }
}
if (failures.length) finish();

const liveChainId = await withRpcRetry("eth_chainId", () => client.getChainId());
check(liveChainId === network.chainId, `RPC chain is ${liveChainId}, expected ${network.chainId}`);
check(Number(market.chainId) === network.chainId, `market artifact chain is ${market.chainId}`);
sameAddress(market.usdc, network.contracts.usdc, "market USDC");

for (const field of [
  "yieldSource",
  "termMarket",
  "principalToken",
  "yieldToken",
  "pairVault",
  "ptOracle",
  "lendingMarket",
]) {
  const code = await withRpcRetry(`eth_getCode(${field})`, () => client.getBytecode({ address: market[field] }));
  check(Boolean(code && code !== "0x"), `${field} has no bytecode`);
}

const sourceAbi = parseAbi(["function asset() view returns (address)"]);
const tokenAbi = parseAbi(["function decimals() view returns (uint8)"]);
const termAbi = parseAbi([
  "function owner() view returns (address)",
  "function guardian() view returns (address)",
  "function asset() view returns (address)",
  "function yieldSource() view returns (address)",
  "function principalToken() view returns (address)",
  "function yieldToken() view returns (address)",
  "function maturity() view returns (uint256)",
  "function feeRecipient() view returns (address)",
  "function yieldFeeBps() view returns (uint16)",
  "function newSplitsPaused() view returns (bool)",
]);
const pairAbi = parseAbi([
  "function termMarket() view returns (address)",
  "function principalToken() view returns (address)",
  "function yieldToken() view returns (address)",
  "function accountingAsset() view returns (address)",
]);
const oracleAbi = parseAbi([
  "function series() view returns (address)",
  "function maturity() view returns (uint256)",
  "function startingDiscountBps() view returns (uint16)",
]);
const lendingAbi = parseAbi([
  "function owner() view returns (address)",
  "function guardian() view returns (address)",
  "function loanAsset() view returns (address)",
  "function collateralToken() view returns (address)",
  "function oracle() view returns (address)",
  "function maturitySeries() view returns (address)",
  "function feeRecipient() view returns (address)",
  "function maxLtvBps() view returns (uint16)",
  "function liquidationLtvBps() view returns (uint16)",
  "function liquidationBonusBps() view returns (uint16)",
  "function originationFeeBps() view returns (uint16)",
  "function reserveFactorBps() view returns (uint16)",
  "function oracleMaxDelay() view returns (uint64)",
  "function borrowCutoff() view returns (uint64)",
  "function maturity() view returns (uint64)",
  "function baseRatePerYear() view returns (uint64)",
  "function slopeOnePerYear() view returns (uint64)",
  "function slopeTwoPerYear() view returns (uint64)",
  "function kinkUtilization() view returns (uint64)",
  "function supplyCap() view returns (uint256)",
  "function borrowCap() view returns (uint256)",
  "function supplyPaused() view returns (bool)",
  "function borrowPaused() view returns (bool)",
]);

const calls = [
  [market.yieldSource, sourceAbi, "asset"],
  [market.principalToken, tokenAbi, "decimals"],
  [market.yieldToken, tokenAbi, "decimals"],
  [market.termMarket, termAbi, "owner"],
  [market.termMarket, termAbi, "guardian"],
  [market.termMarket, termAbi, "asset"],
  [market.termMarket, termAbi, "yieldSource"],
  [market.termMarket, termAbi, "principalToken"],
  [market.termMarket, termAbi, "yieldToken"],
  [market.termMarket, termAbi, "maturity"],
  [market.termMarket, termAbi, "feeRecipient"],
  [market.termMarket, termAbi, "yieldFeeBps"],
  [market.termMarket, termAbi, "newSplitsPaused"],
  [market.pairVault, pairAbi, "termMarket"],
  [market.pairVault, pairAbi, "principalToken"],
  [market.pairVault, pairAbi, "yieldToken"],
  [market.pairVault, pairAbi, "accountingAsset"],
  [market.ptOracle, oracleAbi, "series"],
  [market.ptOracle, oracleAbi, "maturity"],
  [market.ptOracle, oracleAbi, "startingDiscountBps"],
  [market.lendingMarket, lendingAbi, "owner"],
  [market.lendingMarket, lendingAbi, "guardian"],
  [market.lendingMarket, lendingAbi, "loanAsset"],
  [market.lendingMarket, lendingAbi, "collateralToken"],
  [market.lendingMarket, lendingAbi, "oracle"],
  [market.lendingMarket, lendingAbi, "maturitySeries"],
  [market.lendingMarket, lendingAbi, "feeRecipient"],
  [market.lendingMarket, lendingAbi, "maxLtvBps"],
  [market.lendingMarket, lendingAbi, "liquidationLtvBps"],
  [market.lendingMarket, lendingAbi, "liquidationBonusBps"],
  [market.lendingMarket, lendingAbi, "originationFeeBps"],
  [market.lendingMarket, lendingAbi, "reserveFactorBps"],
  [market.lendingMarket, lendingAbi, "oracleMaxDelay"],
  [market.lendingMarket, lendingAbi, "borrowCutoff"],
  [market.lendingMarket, lendingAbi, "maturity"],
  [market.lendingMarket, lendingAbi, "baseRatePerYear"],
  [market.lendingMarket, lendingAbi, "slopeOnePerYear"],
  [market.lendingMarket, lendingAbi, "slopeTwoPerYear"],
  [market.lendingMarket, lendingAbi, "kinkUtilization"],
  [market.lendingMarket, lendingAbi, "supplyCap"],
  [market.lendingMarket, lendingAbi, "borrowCap"],
  [market.lendingMarket, lendingAbi, "supplyPaused"],
  [market.lendingMarket, lendingAbi, "borrowPaused"],
].map(([address, abi, functionName]) => ({ address, abi, functionName }));

const values = await withRpcRetry("Multicall3 market invariants", () =>
  client.multicall({ contracts: calls, allowFailure: false, multicallAddress: network.contracts.multicall3 }));
let i = 0;
const next = () => values[i++];
const sourceAsset = next();
const ptDecimals = next();
const ytDecimals = next();
const termOwner = next();
const termGuardian = next();
const termAsset = next();
const termSource = next();
const termPT = next();
const termYT = next();
const termMaturity = next();
const termFeeRecipient = next();
const yieldFee = next();
const termPaused = next();
const pairTerm = next();
const pairPT = next();
const pairYT = next();
const pairAsset = next();
const oracleSeries = next();
const oracleMaturity = next();
const oracleDiscount = next();
const lendingOwner = next();
const lendingGuardian = next();
const loanAsset = next();
const collateralToken = next();
const lendingOracle = next();
const maturitySeries = next();
const lendingFeeRecipient = next();
const maxLtv = next();
const liquidationLtv = next();
const liquidationBonus = next();
const originationFee = next();
const reserveFactor = next();
const oracleMaxDelay = next();
const borrowCutoff = next();
const lendingMaturity = next();
const baseRate = next();
const slopeOne = next();
const slopeTwo = next();
const kink = next();
const supplyCap = next();
const borrowCap = next();
const supplyPaused = next();
const borrowPaused = next();

for (const [actual, expected, label] of [
  [sourceAsset, market.usdc, "yield source asset"],
  [termOwner, market.protocolAdmin, "term owner"],
  [termAsset, market.usdc, "term asset"],
  [termSource, market.yieldSource, "term yield source"],
  [termPT, market.principalToken, "term PT"],
  [termYT, market.yieldToken, "term YT"],
  [termFeeRecipient, market.feeRecipient, "term fee recipient"],
  [pairTerm, market.termMarket, "pair term market"],
  [pairPT, market.principalToken, "pair PT"],
  [pairYT, market.yieldToken, "pair YT"],
  [pairAsset, market.usdc, "pair asset"],
  [oracleSeries, market.termMarket, "oracle series"],
  [lendingOwner, market.protocolAdmin, "lending owner"],
  [lendingGuardian, market.guardian, "lending guardian"],
  [loanAsset, market.usdc, "loan asset"],
  [collateralToken, market.principalToken, "lending collateral"],
  [lendingOracle, market.ptOracle, "lending oracle"],
  [maturitySeries, market.termMarket, "lending maturity series"],
  [lendingFeeRecipient, market.feeRecipient, "lending fee recipient"],
]) sameAddress(actual, expected, label);

for (const [actual, expected, label] of [
  [ptDecimals, 6, "PT decimals"],
  [ytDecimals, 6, "YT decimals"],
  [termMaturity, market.maturity, "term maturity"],
  [oracleMaturity, market.maturity, "oracle maturity"],
  [oracleDiscount, market.ptStartingDiscountBps, "oracle discount"],
  [maxLtv, market.maxLtvBps, "max LTV"],
  [liquidationLtv, market.liquidationLtvBps, "liquidation LTV"],
  [liquidationBonus, market.liquidationBonusBps, "liquidation bonus"],
  [originationFee, market.originationFeeBps, "origination fee"],
  [reserveFactor, market.reserveFactorBps, "reserve factor"],
  [oracleMaxDelay, market.oracleMaxDelay, "oracle max delay"],
  [borrowCutoff, market.borrowCutoff, "borrow cutoff"],
  [lendingMaturity, market.maturity, "lending maturity"],
  [baseRate, market.baseRatePerYear, "base rate"],
  [slopeOne, market.slopeOnePerYear, "slope one"],
  [slopeTwo, market.slopeTwoPerYear, "slope two"],
  [kink, market.kinkUtilization, "kink"],
  [supplyCap, market.supplyCap, "supply cap"],
  [borrowCap, market.borrowCap, "borrow cap"],
]) sameUint(actual, expected, label);

check(yieldFee <= 500, `term yield fee ${yieldFee} exceeds cap`);
check(termPaused === false, "term market is unexpectedly paused");
check(supplyPaused === false && borrowPaused === false, "lending market is unexpectedly paused");
sameAddress(termGuardian, activated ? market.guardian : market.protocolAdmin, "term guardian phase");

if (activated) {
  const loopRouter = process.env.LOOP_ROUTER_ADDRESS;
  if (!isAddress(loopRouter)) {
    failures.push("LOOP_ROUTER_ADDRESS is required for --activated verification");
  } else {
    const loopAbi = parseAbi([
      "function isTermMarketAllowed(address market) view returns (bool)",
      "function isLendingMarketAllowed(address market) view returns (bool)",
    ]);
    const [termAllowed, lendingAllowed] = await withRpcRetry("LoopRouter activation", () =>
      client.multicall({
        contracts: [
          { address: loopRouter, abi: loopAbi, functionName: "isTermMarketAllowed", args: [market.termMarket] },
          { address: loopRouter, abi: loopAbi, functionName: "isLendingMarketAllowed", args: [market.lendingMarket] },
        ],
        allowFailure: false,
        multicallAddress: network.contracts.multicall3,
      }));
    check(termAllowed && lendingAllowed, "market pair is not fully active in LoopRouter");
  }
}

finish();

function finish() {
  if (failures.length) {
    console.error("Market verification failed:\n" + failures.map((item) => `- ${item}`).join("\n"));
    process.exit(1);
  }
  console.log(`Verified Riccati market (${activated ? "activated" : "fresh"}) at ${artifactPath}.`);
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
