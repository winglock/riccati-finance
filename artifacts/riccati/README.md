# Riccati contract artifacts

These deterministic client/release artifacts are generated from Foundry output by `npm run contracts:build`. Each file contains the ABI, creation/runtime bytecode, compiler/settings metadata, and method identifiers; `manifest.json` is the lookup index.

Do not edit generated JSON manually. After a contract change, rebuild and commit the resulting diff. `MockYieldVault` is present only for Arc Public Testnet and must never be treated as a mainnet dependency.
