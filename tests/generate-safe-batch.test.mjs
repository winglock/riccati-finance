import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const ROOT = fileURLToPath(new URL("../", import.meta.url));
const SCRIPT = resolve(ROOT, "scripts/generate-safe-batch.mjs");
const ARC_CHAIN_ID = "5042002";
const ARC_USDC = "0x3600000000000000000000000000000000000000";
const SAFE = "0x1000000000000000000000000000000000000001";
const FACTORY = "0x2000000000000000000000000000000000000002";
const SOURCE = "0x3000000000000000000000000000000000000003";
const WRONG_USDC = "0x4000000000000000000000000000000000000004";

const operationalKeys = [
  "DEPLOYMENT_OUTPUT",
  "EXPECTED_CHAIN_ID",
  "USDC_ADDRESS",
  "SAFE_ADDRESS",
  "PROTOCOL_ADMIN",
  "GUARDIAN",
  "SERIES_FACTORY_ADDRESS",
  "LOOP_ROUTER_ADDRESS",
  "SAFETY_MODULE_ADDRESS",
  "RFQ_SETTLEMENT_ADDRESS",
  "YIELD_SOURCE_ADDRESS",
  "SAFE_BATCH_OUTPUT",
  "SAFETY_BOOTSTRAP_ASSETS",
  "MARKET_COVER_LIMIT",
  "INCLUDE_CORE_INITIALIZATION",
  "TERM_MARKET_ADDRESS",
  "LENDING_MARKET_ADDRESS",
  "CASHFLOW_MARKET_ADDRESS",
];

function cleanEnvironment(overrides) {
  const env = { ...process.env };
  for (const key of operationalKeys) delete env[key];
  return { ...env, ...overrides };
}

function run(overrides) {
  return spawnSync(process.execPath, [SCRIPT], {
    cwd: ROOT,
    encoding: "utf8",
    env: cleanEnvironment(overrides),
  });
}

async function withTempDirectory(callback) {
  const directory = await mkdtemp(join(tmpdir(), "riccati-safe-batch-"));
  try {
    return await callback(directory);
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
}

function baseEnvironment(directory) {
  return {
    DEPLOYMENT_OUTPUT: join(directory, "missing-deployment.json"),
    EXPECTED_CHAIN_ID: ARC_CHAIN_ID,
    USDC_ADDRESS: ARC_USDC,
    SAFE_ADDRESS: SAFE,
    SERIES_FACTORY_ADDRESS: FACTORY,
    YIELD_SOURCE_ADDRESS: SOURCE,
    SAFE_BATCH_OUTPUT: join(directory, "batch.json"),
  };
}

test("writes a testnet batch when config, environment, and targets agree", async () => {
  await withTempDirectory(async (directory) => {
    const result = run(baseEnvironment(directory));
    assert.equal(result.status, 0, result.stderr);
    const batch = JSON.parse(await readFile(join(directory, "batch.json"), "utf8"));
    assert.equal(batch.chainId, ARC_CHAIN_ID);
    assert.equal(batch.meta.createdFromSafeAddress, SAFE);
    assert.equal(batch.transactions.length, 1);
  });
});

test("rejects EXPECTED_CHAIN_ID that differs from the committed testnet config", async () => {
  await withTempDirectory(async (directory) => {
    const result = run({ ...baseEnvironment(directory), EXPECTED_CHAIN_ID: "1" });
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /EXPECTED_CHAIN_ID 1 does not match Arc Testnet 5042002/);
  });
});

test("rejects USDC_ADDRESS that differs from the committed testnet config", async () => {
  await withTempDirectory(async (directory) => {
    const result = run({ ...baseEnvironment(directory), USDC_ADDRESS: WRONG_USDC });
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /USDC_ADDRESS .* does not match Arc Testnet USDC/);
  });
});

test("rejects a deployment artifact for a different chain", async () => {
  await withTempDirectory(async (directory) => {
    const deployment = join(directory, "deployment.json");
    await writeFile(deployment, JSON.stringify({ chainId: 1, usdc: ARC_USDC, protocolAdmin: SAFE }));
    const result = run({ ...baseEnvironment(directory), DEPLOYMENT_OUTPUT: deployment });
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Deployment chainId 1 does not match Arc Testnet 5042002/);
  });
});

test("rejects a deployment artifact with a different USDC", async () => {
  await withTempDirectory(async (directory) => {
    const deployment = join(directory, "deployment.json");
    await writeFile(deployment, JSON.stringify({
      chainId: Number(ARC_CHAIN_ID),
      usdc: WRONG_USDC,
      protocolAdmin: SAFE,
    }));
    const result = run({ ...baseEnvironment(directory), DEPLOYMENT_OUTPUT: deployment });
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Deployment USDC .* does not match Arc Testnet USDC/);
  });
});
