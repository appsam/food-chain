# Unpublished release candidate

Task 23 produces a local, hash-bound candidate for independent review. It does not publish a place, enable cloud services, create products, or mutate Roblox dashboard state.

The enforced order is: clean committed SHA, deterministic build, local bootstrap validation and runtime capture, premanifest positive/negative replay, read-only Studio candidate, candidate-bound Studio catalog, one manifest generation, immutable frozen bundle, then read-only verification. Any source or documentation change creates a new candidate SHA and restarts the entire sequence.

`config/release.json` is intentionally closed: `placeId` and `placeVersion` are null, commerce and every external enablement flag are false, every external identifier is null, and DataStore/Marketplace remain `PendingExternal`.

Publication preflight always refuses while this configuration is active. Rollback is a local dry-run guard only: it verifies the candidate identity and describes restoring a known prior version through Roblox version history after explicit owner approval. It never invokes a publish or cloud API.

Use `scripts/verify-release.ps1 -ReadOnly` against the copied manifest in the frozen bundle. The verifier writes attestations only to its separate output directory and refuses a writable, stale, cyclic, incomplete, or mutated candidate.

# Task 23 local premanifest bootstrap

After the combined release commit is final and the worktree is clean, capture the
current-SHA runtime prerequisite before creating a Studio candidate or manifest:

```powershell
$sha = (git rev-parse HEAD).Trim()
$bootstrap = ".omo/evidence/todo23-bootstrap"
pwsh -NoProfile -File scripts/build.ps1 -Lane task-23 -OutputPath build/food-chain.rbxlx -SourcemapPath sourcemap.json -ReportPath "$bootstrap/build.json"
pwsh -NoProfile -File scripts/qa.ps1 -Suite release-bootstrap -Commit $sha -BuildReportPath "$bootstrap/build.json" -RuntimeReportPath "$bootstrap/studio-bootstrap-runtime.json" -OutputDir $bootstrap -ValidateOnly
pwsh -NoProfile -File scripts/open-studio.ps1 -Place build/food-chain.rbxlx -Commit $sha -Lane task-23-bootstrap
pwsh -NoProfile -File scripts/qa.ps1 -Suite release-bootstrap -Commit $sha -BuildReportPath "$bootstrap/build.json" -RuntimeReportPath "$bootstrap/studio-bootstrap-runtime.json" -OutputDir $bootstrap
pwsh -NoProfile -File scripts/qa.ps1 -Suite release-replay -Commit $sha -Todos 1-23 -Phase premanifest -PositiveAndNegative -RuntimeReportPath "$bootstrap/studio-bootstrap-runtime.json" -OutputDir .omo/evidence/todo23-final/premanifest
```

The bootstrap runtime is raw current-SHA input to premanifest replay only. It is
tagged `premanifest-bootstrap` and is rejected as the later candidate catalog.
After replay passes, retain the existing order: create the read-only Studio
candidate from premanifest evidence, capture a new candidate catalog, generate
the manifest, then freeze. The bootstrap lane reuses the unchanged N=6/N=8
runtime oracle and 60/75/525/15/615-second readiness, watchdog, window, cleanup,
and total limits.
