import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { createPublicClient, http, isAddress, parseAbi } from "viem";

const deploymentPath = process.argv.find((value, index) => index > 1 && !value.startsWith("--"))
  ?? process.env.DEPLOYMENT_OUTPUT
  ?? "deployments/5042002.latest.json";
const deployment = JSON.parse(await readFile(resolve(deploymentPath), "utf8"));
const network = JSON.parse(await readFile(new URL("../config/arc-testnet.json", import.meta.url), "utf8"));
const rpcUrl = process.env.ARC_TESTNET_RPC_URL || network.rpcHttp;
const client = createPublicClient({ transport: http(rpcUrl, { retryCount: 2, timeout: 20_000 }) });
const initialized = process.argv.includes("--initialized");
const failures = [];
const check = (condition, message) => {
  if (!condition) failures.push(message);
};
const same = (actual, expected, label) =>
  check(String(actual).toLowerCase() === String(expected).toLowerCase(), `${label}: ${actual} != ${expected}`);

const requiredAddresses = [
  "protocolAdmin",
  "guardian",
  "treasury",
  "securityFund",
  "usdc",
  "safetyModule",
  "feeController",
  "seriesFactory",
  "rfqSettlement",
  "loopRouter",
];
for (const field of requiredAddresses) check(isAddress(deployment[field]), `missing or invalid ${field}`);
if (failures.length) finish();

const liveChainId = await withRpcRetry("eth_chainId", () => client.getChainId());
check(liveChainId === network.chainId, `RPC chain is ${liveChainId}, expected ${network.chainId}`);
check(Number(deployment.chainId) === network.chainId, `deployment chain is ${deployment.chainId}`);
same(deployment.usdc, network.contracts.usdc, "deployment USDC");

const contractFields = ["safetyModule", "feeController", "seriesFactory", "rfqSettlement", "loopRouter"];
const bytecodes = [];
for (const field of contractFields) {
  bytecodes.push(await withRpcRetry(`eth_getCode(${field})`, () =>
    client.getBytecode({ address: deployment[field] })));
}
contractFields.forEach((field, index) =>
  check(Boolean(bytecodes[index] && bytecodes[index] !== "0x"), `${field} has no bytecode`),
);

const safetyAbi = parseAbi([
  "function owner() view returns (address)",
  "function asset() view returns (address)",
  "function cooldown() view returns (uint64)",
  "function depositsPaused() view returns (bool)",
  "function bootstrapped() view returns (bool)",
  "function totalSupply() view returns (uint256)",
  "function balanceOf(address account) view returns (uint256)",
]);
const feeAbi = parseAbi([
  "function owner() view returns (address)",
  "function safetyReserve() view returns (address)",
  "function accountingAsset() view returns (address)",
  "function treasury() view returns (address)",
  "function securityFund() view returns (address)",
  "function safetyShareBps() view returns (uint16)",
  "function treasuryShareBps() view returns (uint16)",
  "function securityShareBps() view returns (uint16)",
]);
const factoryAbi = parseAbi([
  "function owner() view returns (address)",
  "function feeRecipient() view returns (address)",
  "function defaultYieldFeeBps() view returns (uint16)",
]);
const rfqAbi = parseAbi([
  "function owner() view returns (address)",
  "function feeRecipient() view returns (address)",
  "function feeBps() view returns (uint16)",
  "function paused() view returns (bool)",
  "function guardian() view returns (address)",
]);
const routerAbi = parseAbi([
  "function owner() view returns (address)",
  "function feeRecipient() view returns (address)",
  "function loopFeeBps() view returns (uint16)",
  "function paused() view returns (bool)",
  "function guardian() view returns (address)",
]);

const lockedSharesHolder = "0x000000000000000000000000000000000000dEaD";
const calls = [
  [deployment.safetyModule, safetyAbi, "owner"],
  [deployment.safetyModule, safetyAbi, "asset"],
  [deployment.safetyModule, safetyAbi, "cooldown"],
  [deployment.safetyModule, safetyAbi, "depositsPaused"],
  [deployment.safetyModule, safetyAbi, "bootstrapped"],
  [deployment.safetyModule, safetyAbi, "totalSupply"],
  [deployment.safetyModule, safetyAbi, "balanceOf", [lockedSharesHolder]],
  [deployment.feeController, feeAbi, "owner"],
  [deployment.feeController, feeAbi, "safetyReserve"],
  [deployment.feeController, feeAbi, "accountingAsset"],
  [deployment.feeController, feeAbi, "treasury"],
  [deployment.feeController, feeAbi, "securityFund"],
  [deployment.feeController, feeAbi, "safetyShareBps"],
  [deployment.feeController, feeAbi, "treasuryShareBps"],
  [deployment.feeController, feeAbi, "securityShareBps"],
  [deployment.seriesFactory, factoryAbi, "owner"],
  [deployment.seriesFactory, factoryAbi, "feeRecipient"],
  [deployment.seriesFactory, factoryAbi, "defaultYieldFeeBps"],
  [deployment.rfqSettlement, rfqAbi, "owner"],
  [deployment.rfqSettlement, rfqAbi, "feeRecipient"],
  [deployment.rfqSettlement, rfqAbi, "feeBps"],
  [deployment.rfqSettlement, rfqAbi, "paused"],
  [deployment.rfqSettlement, rfqAbi, "guardian"],
  [deployment.loopRouter, routerAbi, "owner"],
  [deployment.loopRouter, routerAbi, "feeRecipient"],
  [deployment.loopRouter, routerAbi, "loopFeeBps"],
  [deployment.loopRouter, routerAbi, "paused"],
  [deployment.loopRouter, routerAbi, "guardian"],
].map(([address, abi, functionName, args]) => ({ address, abi, functionName, args }));

const [
  safetyOwner,
  safetyAsset,
  cooldown,
  depositsPaused,
  bootstrapped,
  safetySupply,
  lockedShares,
  feeOwner,
  safetyReserve,
  feeAccountingAsset,
  treasury,
  securityFund,
  safetyShare,
  treasuryShare,
  securityShare,
  factoryOwner,
  factoryRecipient,
  yieldFee,
  rfqOwner,
  rfqRecipient,
  rfqFee,
  rfqPaused,
  rfqGuardian,
  routerOwner,
  routerRecipient,
  loopFee,
  loopPaused,
  routerGuardian,
] = await withRpcRetry("Multicall3 core invariants", () =>
  client.multicall({
    contracts: calls,
    allowFailure: false,
    multicallAddress: network.contracts.multicall3,
  }));

for (const [label, owner] of [
  ["safety owner", safetyOwner],
  ["fee owner", feeOwner],
  ["factory owner", factoryOwner],
  ["RFQ owner", rfqOwner],
  ["router owner", routerOwner],
]) same(owner, deployment.protocolAdmin, label);
same(safetyAsset, deployment.usdc, "safety asset");
same(safetyReserve, deployment.safetyModule, "safety revenue recipient");
same(feeAccountingAsset, deployment.usdc, "fee accounting asset");
same(treasury, deployment.treasury, "treasury recipient");
same(securityFund, deployment.securityFund, "security recipient");
same(factoryRecipient, deployment.feeController, "factory fee routing");
same(rfqRecipient, deployment.feeController, "RFQ fee routing");
same(routerRecipient, deployment.feeController, "router fee routing");
check(safetyShare === 5_000 && treasuryShare === 3_000 && securityShare === 2_000, "revenue split is not 50/30/20");
check(yieldFee <= 500, `yield fee ${yieldFee} exceeds cap`);
check(rfqFee <= 100, `RFQ fee ${rfqFee} exceeds cap`);
check(loopFee <= 20, `loop fee ${loopFee} exceeds cap`);
check(cooldown >= 7n * 86_400n && cooldown <= 30n * 86_400n, `invalid safety cooldown ${cooldown}`);
check(rfqPaused === false, "RFQ is unexpectedly paused");
check(loopPaused === false, "LoopRouter is unexpectedly paused");

if (initialized) {
  same(rfqGuardian, deployment.guardian, "RFQ guardian");
  same(routerGuardian, deployment.guardian, "LoopRouter guardian");
  check(bootstrapped === true, "safety module is not bootstrapped");
  check(depositsPaused === false, "safety deposits remain paused");
  check(lockedShares >= 100_000_000n, `locked bootstrap shares ${lockedShares} are below 100 USDC`);
  check(safetySupply >= lockedShares, "safety total supply is below permanently locked shares");
} else {
  same(rfqGuardian, deployment.protocolAdmin, "initial RFQ guardian");
  same(routerGuardian, deployment.protocolAdmin, "initial LoopRouter guardian");
  check(bootstrapped === false, "fresh safety module is already bootstrapped");
  check(depositsPaused === true, "fresh safety module deposits must start paused");
  check(safetySupply === 0n && lockedShares === 0n, "fresh safety module already has shares");
}

finish();

function finish() {
  if (failures.length) {
    console.error("Deployment verification failed:\n" + failures.map((item) => `- ${item}`).join("\n"));
    process.exit(1);
  }
  console.log(`Verified Riccati core (${initialized ? "initialized" : "fresh"}) at ${deploymentPath} on Arc chain ${network.chainId}.`);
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
