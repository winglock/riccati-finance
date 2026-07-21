# Deployment artifacts

Generated `*.latest.json` and Safe batch files are ignored by Git until an operator reviews and renames them as immutable release records. Never overwrite the only copy of a deployment record.

For each release archive:

- chain ID/network, release commit/tag, compiler and Foundry versions;
- deployer public address, deployment block, transaction hashes and receipts;
- every deployed address and runtime bytecode hash;
- exact constructor values and standard JSON compiler input;
- ArcScan verified-source links;
- role/Safe addresses, thresholds, batch JSON, execution transaction hashes;
- offline/live config validation and onchain verification output;
- risk parameters, caps, source approval, market activation, and reviewer sign-off.
- `verify-deployment.mjs` fresh/initialized output and `verify-market.mjs` fresh/activated output.

Deployment artifacts contain public data but still require integrity protection. Store a content hash and a read-only copy outside the deployment workstation. Secrets, keystore files, passwords, seed phrases, RPC credentials, and signer metadata do not belong here.
