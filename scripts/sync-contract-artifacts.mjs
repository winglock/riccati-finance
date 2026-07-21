import { mkdir, readFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = fileURLToPath(new URL("../", import.meta.url));
const OUT = resolve(ROOT, "out");
const TARGET = resolve(ROOT, "artifacts", "riccati");
const contracts = [
  ["RiccatiCashflowMarket.sol", "RiccatiCashflowMarket"],
  ["RiccatiFeeController.sol", "RiccatiFeeController"],
  ["RiccatiIsolatedLending.sol", "RiccatiIsolatedLending"],
  ["RiccatiLoopRouter.sol", "RiccatiLoopRouter"],
  ["RiccatiPairVault.sol", "RiccatiPairVault"],
  ["RiccatiRFQSettlement.sol", "RiccatiRFQSettlement"],
  ["RiccatiSafetyModule.sol", "RiccatiSafetyModule"],
  ["RiccatiSeriesFactory.sol", "RiccatiSeriesFactory"],
  ["RiccatiTermMarket.sol", "RiccatiTermMarket"],
  ["RiccatiManualOracle.sol", "RiccatiManualOracle"],
  ["RiccatiPTOracle.sol", "RiccatiPTOracle"],
  ["RiccatiPrincipalToken.sol", "RiccatiPrincipalToken"],
  ["RiccatiYieldToken.sol", "RiccatiYieldToken"],
  ["MockYieldVault.sol", "MockYieldVault"],
];

await mkdir(TARGET, { recursive: true });
const manifest = { schema: "riccati.contract-artifacts.v1", contracts: {} };

for (const [source, contractName] of contracts) {
  const inputPath = resolve(OUT, source, `${contractName}.json`);
  let foundryArtifact;
  try {
    foundryArtifact = JSON.parse(await readFile(inputPath, "utf8"));
  } catch (error) {
    if (error.code === "ENOENT") {
      throw new Error(`Missing ${inputPath}. Run forge build before artifact sync.`, { cause: error });
    }
    throw error;
  }

  const bytecode = foundryArtifact.bytecode?.object;
  const deployedBytecode = foundryArtifact.deployedBytecode?.object;
  if (!Array.isArray(foundryArtifact.abi) || !bytecode || !deployedBytecode) {
    throw new Error(`Incomplete Foundry artifact for ${contractName}`);
  }

  const sourceName = Object.keys(foundryArtifact.metadata?.settings?.compilationTarget ?? {})[0]
    ?? `contracts/${source}`;
  const artifact = {
    schema: "riccati.contract-artifact.v1",
    contractName,
    sourceName,
    compiler: foundryArtifact.metadata?.compiler,
    settings: foundryArtifact.metadata?.settings,
    abi: foundryArtifact.abi,
    bytecode,
    deployedBytecode,
    methodIdentifiers: foundryArtifact.methodIdentifiers ?? {},
  };
  const filename = `${contractName}.json`;
  await writeFile(resolve(TARGET, filename), JSON.stringify(artifact, null, 2) + "\n");
  manifest.contracts[contractName] = filename;
}

await writeFile(resolve(TARGET, "manifest.json"), JSON.stringify(manifest, null, 2) + "\n");
console.log(`Synchronized ${contracts.length} contract artifacts to ${TARGET}.`);
