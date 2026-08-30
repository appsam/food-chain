# Unpublished release candidate

Task 23 produces a local, hash-bound candidate for independent review. It does not publish a place, enable cloud services, create products, or mutate Roblox dashboard state.

The enforced order is: clean committed SHA, deterministic build, premanifest positive/negative replay, read-only Studio candidate, candidate-bound Studio catalog, one manifest generation, immutable frozen bundle, then read-only verification. Any source or documentation change creates a new candidate SHA and restarts the entire sequence.

`config/release.json` is intentionally closed: `placeId` and `placeVersion` are null, commerce and every external enablement flag are false, every external identifier is null, and DataStore/Marketplace remain `PendingExternal`.

Publication preflight always refuses while this configuration is active. Rollback is a local dry-run guard only: it verifies the candidate identity and describes restoring a known prior version through Roblox version history after explicit owner approval. It never invokes a publish or cloud API.

Use `scripts/verify-release.ps1 -ReadOnly` against the copied manifest in the frozen bundle. The verifier writes attestations only to its separate output directory and refuses a writable, stale, cyclic, incomplete, or mutated candidate.
