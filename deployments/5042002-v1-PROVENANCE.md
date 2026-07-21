# Arc Testnet V1 release provenance

The two V1 JSON records in this directory are byte-for-byte archives of the finalized local
deployment records. Their hashes are fixed in `SHA256SUMS`. The live verification script checks the
core record against Arc chain `5042002`.

The core record honestly retains `source.worktreeDirtyAtDeployment: true`. Its `source.gitHead`
points to the local pre-release commit that existed during broadcast and is **not** a reproducible
Riccati source snapshot by itself. The deployed Riccati source files were still uncommitted at that
time.

The public tag `v0.1.0-testnet` freezes the reviewed Riccati V1 source tree. From that tag:

```bash
npm ci
forge build
npm run verify:live
```

The locally compiled runtime bytecode was matched against all five live core contracts, all nine
deployment receipts succeeded, and ArcScan reports the five core sources as fully verified. This
provenance repair makes the public source inspectable; it is not an audit and does not activate the
protocol.
