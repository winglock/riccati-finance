import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { encodeFunctionData, isAddress, parseAbi } from "viem";

const network = JSON.parse(
  await readFile(new URL("../config/arc-testnet.json", import.meta.url), "utf8"),
);
const deploymentPath = process.env.DEPLOYMENT_OUTPUT || "deployments/5042002.latest.json";
const deployment = await optionalJson(resolve(deploymentPath));
const chainId = normalizeChainId("config/arc-testnet.json chainId", network.chainId);
if (process.env.EXPECTED_CHAIN_ID) {
  const expectedChainId = normalizeChainId("EXPECTED_CHAIN_ID", process.env.EXPECTED_CHAIN_ID);
  if (expectedChainId !== chainId) {
    fail(`EXPECTED_CHAIN_ID ${expectedChainId} does not match Arc Testnet ${chainId}`);
  }
}
if (deployment) {
  if (deployment.chainId === undefined || deployment.chainId === null) {
    fail(`Deployment artifact ${deploymentPath} is missing chainId`);
  }
  const deploymentChainId = normalizeChainId("deployment chainId", deployment.chainId);
  if (deploymentChainId !== chainId) {
    fail(`Deployment chainId ${deploymentChainId} does not match Arc Testnet ${chainId}`);
  }
}

const officialUsdc = requiredAddress("config/arc-testnet.json USDC", network.contracts?.usdc);
const configuredUsdc = optionalAddress("USDC_ADDRESS", process.env.USDC_ADDRESS);
if (configuredUsdc && !sameAddress(configuredUsdc, officialUsdc)) {
  fail(`USDC_ADDRESS ${configuredUsdc} does not match Arc Testnet USDC ${officialUsdc}`);
}
let deploymentUsdc;
if (deployment) {
  deploymentUsdc = requiredAddress("deployment usdc", deployment.usdc);
  if (!sameAddress(deploymentUsdc, officialUsdc)) {
    fail(`Deployment USDC ${deploymentUsdc} does not match Arc Testnet USDC ${officialUsdc}`);
  }
}
if (configuredUsdc && deploymentUsdc && !sameAddress(configuredUsdc, deploymentUsdc)) {
  fail(`USDC_ADDRESS ${configuredUsdc} does not match deployment USDC ${deploymentUsdc}`);
}
const usdc = configuredUsdc || deploymentUsdc || officialUsdc;

const safe = requiredAddress("SAFE_ADDRESS", process.env.SAFE_ADDRESS || process.env.PROTOCOL_ADMIN);
if (deployment?.protocolAdmin && safe.toLowerCase() !== deployment.protocolAdmin.toLowerCase()) {
  fail(`SAFE_ADDRESS ${safe} does not match deployed protocolAdmin ${deployment.protocolAdmin}`);
}
const seriesFactory = optionalAddress("SERIES_FACTORY_ADDRESS", process.env.SERIES_FACTORY_ADDRESS || deployment?.seriesFactory);
const loopRouter = optionalAddress("LOOP_ROUTER_ADDRESS", process.env.LOOP_ROUTER_ADDRESS || deployment?.loopRouter);
const safetyModule = optionalAddress("SAFETY_MODULE_ADDRESS", process.env.SAFETY_MODULE_ADDRESS || deployment?.safetyModule);
const rfqSettlement = optionalAddress("RFQ_SETTLEMENT_ADDRESS", process.env.RFQ_SETTLEMENT_ADDRESS || deployment?.rfqSettlement);
const guardian = optionalAddress("GUARDIAN", process.env.GUARDIAN || deployment?.guardian);
const yieldSource = optionalAddress("YIELD_SOURCE_ADDRESS", process.env.YIELD_SOURCE_ADDRESS);
const termMarket = optionalAddress("TERM_MARKET_ADDRESS", process.env.TERM_MARKET_ADDRESS);
const lendingMarket = optionalAddress("LENDING_MARKET_ADDRESS", process.env.LENDING_MARKET_ADDRESS);
const cashflowMarket = optionalAddress("CASHFLOW_MARKET_ADDRESS", process.env.CASHFLOW_MARKET_ADDRESS);
const coverLimit = BigInt(process.env.MARKET_COVER_LIMIT || "0");
const includeCoreInitialization = process.env.INCLUDE_CORE_INITIALIZATION?.toLowerCase() === "true";
const bootstrapAssets = BigInt(process.env.SAFETY_BOOTSTRAP_ASSETS || "100000000");
const transactions = [];

const erc20Abi = parseAbi(["function approve(address spender, uint256 amount) returns (bool)"]);
const factoryAbi = parseAbi(["function setYieldSourceAllowed(address yieldSource, bool allowed)"]);
const guardianAbi = parseAbi(["function setGuardian(address guardian)"]);
const routerAbi = parseAbi([
  "function setGuardian(address guardian)",
  "function setMarketAllowed(address market, bool termMarket, bool allowed)",
]);
const safetyAbi = parseAbi([
  "function bootstrap(uint256 seedAssets) returns (uint256 lockedShares)",
  "function setDepositsPaused(bool paused)",
  "function setMarketCoverLimit(address market, uint128 maximum)",
]);

if (includeCoreInitialization) {
  if (!guardian) fail("GUARDIAN (or a core deployment file containing it) is required");
  if (!loopRouter || !rfqSettlement || !safetyModule) {
    fail("LoopRouter, RFQSettlement, and SafetyModule addresses are required for core initialization");
  }
  if (bootstrapAssets < 100_000_000n) fail("SAFETY_BOOTSTRAP_ASSETS must be at least 100 USDC (100000000)");
  add(loopRouter, routerAbi, "setGuardian", [guardian]);
  add(rfqSettlement, guardianAbi, "setGuardian", [guardian]);
  add(usdc, erc20Abi, "approve", [safetyModule, bootstrapAssets]);
  add(safetyModule, safetyAbi, "bootstrap", [bootstrapAssets]);
  add(safetyModule, safetyAbi, "setDepositsPaused", [false]);
}

if (yieldSource) {
  if (!seriesFactory) fail("SERIES_FACTORY_ADDRESS (or a core deployment file) is required for source approval");
  add(seriesFactory, factoryAbi, "setYieldSourceAllowed", [yieldSource, true]);
}

if (termMarket || lendingMarket) {
  if (!termMarket || !lendingMarket) fail("TERM_MARKET_ADDRESS and LENDING_MARKET_ADDRESS must be provided together");
  if (!loopRouter) fail("LOOP_ROUTER_ADDRESS (or a core deployment file) is required for market activation");
  if (!guardian) fail("GUARDIAN (or a core deployment file containing it) is required for market activation");
  add(termMarket, guardianAbi, "setGuardian", [guardian]);
  add(loopRouter, routerAbi, "setMarketAllowed", [termMarket, true, true]);
  add(loopRouter, routerAbi, "setMarketAllowed", [lendingMarket, false, true]);
}

if (cashflowMarket) {
  if (!guardian) fail("GUARDIAN (or a core deployment file containing it) is required for cashflow configuration");
  add(cashflowMarket, guardianAbi, "setGuardian", [guardian]);
}

if (coverLimit > 0n) {
  if (!lendingMarket) fail("LENDING_MARKET_ADDRESS is required when MARKET_COVER_LIMIT is non-zero");
  if (!safetyModule) fail("SAFETY_MODULE_ADDRESS (or a core deployment file) is required for cover limits");
  if (coverLimit >= 2n ** 128n) fail("MARKET_COVER_LIMIT exceeds uint128");
  add(safetyModule, safetyAbi, "setMarketCoverLimit", [lendingMarket, coverLimit]);
}

if (!transactions.length) {
  fail("No action requested. Select core initialization, a yield source, a term/lending pair, or a cashflow market.");
}

const batch = {
  version: "1.0",
  chainId,
  createdAt: Date.now(),
  meta: {
    name: "Riccati Safe activation",
    description: "Review every target and decoded call before Safe signers approve this batch.",
    txBuilderVersion: "1.18.0",
    createdFromSafeAddress: safe,
    createdFromOwnerAddress: "",
  },
  transactions,
};

const output = resolve(process.env.SAFE_BATCH_OUTPUT || `deployments/${chainId}.safe-batch.json`);
await mkdir(dirname(output), { recursive: true });
await writeFile(output, JSON.stringify(batch, null, 2) + "\n", { flag: "w" });
console.log(`Wrote ${transactions.length} Safe transaction(s) to ${output}.`);

function add(to, abi, functionName, args) {
  transactions.push({
    to,
    value: "0",
    data: encodeFunctionData({ abi, functionName, args }),
    contractMethod: null,
    contractInputsValues: null,
  });
}

function optionalAddress(name, value) {
  if (!value) return undefined;
  if (!isAddress(value)) fail(`${name} is not a valid address: ${value}`);
  return value;
}

function requiredAddress(name, value) {
  return optionalAddress(name, value) || fail(`${name} is required`);
}

function normalizeChainId(name, value) {
  try {
    const normalized = BigInt(value);
    if (normalized <= 0n) throw new Error("non-positive chain ID");
    return normalized.toString();
  } catch {
    return fail(`${name} is not a valid positive integer: ${value}`);
  }
}

function sameAddress(left, right) {
  return left.toLowerCase() === right.toLowerCase();
}

async function optionalJson(path) {
  try {
    return JSON.parse(await readFile(path, "utf8"));
  } catch (error) {
    if (error.code === "ENOENT") return undefined;
    throw error;
  }
}

function fail(message) {
  console.error(message);
  process.exit(1);
}
