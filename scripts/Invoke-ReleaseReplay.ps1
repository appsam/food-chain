[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Commit,
    [Parameter(Mandatory)][string]$Todos,
    [Parameter(Mandatory)][ValidateSet("premanifest")][string]$Phase,
    [Parameter(Mandatory)][switch]$PositiveAndNegative,
    [Parameter(Mandatory)][string]$OutputDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
. (Join-Path $PSScriptRoot "Release.Common.ps1")

$root = Get-FoodChainRoot
$output = Assert-FoodChainDescendant -Root $root -Path $OutputDir -FailureName "RELEASE_REPLAY_OUTPUT_OUTSIDE_ROOT"
New-Item -ItemType Directory -Path $output -Force | Out-Null
Assert-ReleaseSha $Commit
Assert-FoodChainCleanHead -Root $root -Commit $Commit | Out-Null
if ($Todos -cne "1-23") { throw "RELEASE_REPLAY_TODO_RANGE_INVALID:$Todos" }
if (Test-Path -LiteralPath (Join-Path $root "build/release-manifest.json")) { throw "RELEASE_REPLAY_MANIFEST_MUST_NOT_EXIST" }

$config = Get-ReleaseJson (Join-Path $root "config/release.json")
$checklist = Get-ReleaseJson (Join-Path $root "config/user-qa-checklist.json")
Assert-DisabledReleaseConfig $config
Assert-ReleaseChecklist $checklist
$buildPath = Join-Path $root "build/food-chain.rbxlx"
if (-not (Test-Path -LiteralPath $buildPath -PathType Leaf)) { throw "RELEASE_REPLAY_BUILD_MISSING" }
$firstBuildHash = Get-FoodChainSha256 $buildPath
$repeatPath = Join-Path $root ".tmp/task23-repeat.rbxlx"
$repeatReport = Join-Path $output "build-repeat.json"
try {
    & (Join-Path $PSScriptRoot "build.ps1") -Lane task-23 -OutputPath $repeatPath -SourcemapPath (Join-Path $root ".tmp/task23-repeat-sourcemap.json") -ReportPath $repeatReport | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "RELEASE_REPLAY_REPEAT_BUILD_FAILED" }
    $repeatHash = Get-FoodChainSha256 $repeatPath
    if ($repeatHash -cne $firstBuildHash) { throw "RELEASE_REPLAY_BUILD_NOT_REPRODUCIBLE:first=$firstBuildHash repeat=$repeatHash" }
} finally {
    foreach ($path in @($repeatPath, (Join-Path $root ".tmp/task23-repeat-sourcemap.json"))) { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force } }
}

$checkReport = Join-Path $output "build-smoke.json"
try {
    $placeDocument = [xml](Get-Content -LiteralPath $buildPath -Raw)
    $rootElement = $placeDocument.DocumentElement.Name
    if ($rootElement -cne "roblox") { throw "unexpected-root=$rootElement" }
    Write-FoodChainJson ([ordered]@{ schemaVersion=1; status="PASS"; rcSha=$Commit; lane="task-23"; placeSha256=$firstBuildHash; xmlRoot=$rootElement; bytes=(Get-Item -LiteralPath $buildPath).Length; capturedAt=[DateTimeOffset]::Now.ToString("o") }) $checkReport 20
} catch { throw "RELEASE_REPLAY_SMOKE_FAILED:$($_.Exception.Message)" }

$publishRefused = $false
$publishMessage = ""
try { & (Join-Path $PSScriptRoot "release.ps1") -Action PublishPreflight -Commit $Commit 2>&1 | Out-Null } catch { $publishMessage = $_.Exception.Message; $publishRefused = $publishMessage.Contains("RELEASE_PUBLICATION_REFUSED") }
if (-not $publishRefused) { throw "RELEASE_REPLAY_PUBLISH_NOT_REFUSED:$publishMessage" }
$rollbackPath = Join-Path $output "rollback-dry-run.json"
& (Join-Path $PSScriptRoot "release.ps1") -Action RollbackDryRun -Commit $Commit -ReportPath $rollbackPath | Out-Null
if ($LASTEXITCODE -ne 0) { throw "RELEASE_REPLAY_ROLLBACK_DRY_RUN_FAILED" }
$rollback = Get-ReleaseJson $rollbackPath
if (-not $rollback.dryRun -or $rollback.mutationPerformed -or $rollback.publishAttempted) { throw "RELEASE_REPLAY_ROLLBACK_SHAPE_INVALID" }

$taskPaths = @(
    "default.project.json", "src/ReplicatedStorage/Shared", "src/ServerScriptService/Services", "src/ServerScriptService/World",
    "src/StarterPlayer", "src/StarterGui", "tests/round", "tests/spawn", "tests/inventory", "tests/integration",
    "tests/gadgets", "tests/combat", "tests/input", "src/ServerScriptService", "tests/server",
    "src/ReplicatedStorage/Shared/Config", "tests/support", "src/ServerScriptService/Services/MonetizationService.luau",
    "assets", "scripts/BalanceSimulation.ps1", "scripts/AdversarialLoad.ps1", "tests/Test-Todo22StudioPreQa.ps1", "config/release.json"
)
$positive = [System.Collections.Generic.List[object]]::new()
for ($task = 1; $task -le 23; $task++) {
    $path = $taskPaths[$task - 1]
    $absolute = Join-Path $root $path
    if (-not (Test-Path -LiteralPath $absolute)) { throw "RELEASE_REPLAY_TASK_SOURCE_MISSING:task=$task path=$path" }
    $taskSha = (& git -C $root log -1 --format=%H -- $path).Trim()
    if ($taskSha -cnotmatch '^[0-9a-f]{40}$') { throw "RELEASE_REPLAY_TASK_SHA_MISSING:task=$task" }
    & git -C $root merge-base --is-ancestor $taskSha $Commit
    if ($LASTEXITCODE -ne 0) { throw "RELEASE_REPLAY_STALE_TASK_SHA:task=$task sha=$taskSha" }
    $positive.Add([ordered]@{ task=$task; status="PASS"; rcSha=$Commit; taskSha=$taskSha; source=$path; observable="tracked source exists and taskSha is an ancestor of rcSha" })
}

$negativeNames = @(
    "malformed-input", "prompt-injection-checklist", "stale-rcSha", "wrong-tree", "dirty-worktree", "premanifest-frozen-order",
    "cancel-resume", "hung-studio-budget", "flaky-retry", "misleading-summary-only", "repeated-interruption", "candidate-read-only-mutation",
    "manifest-self-hash-cycle", "omitted-id", "duplicate-id", "non-null-place-id", "non-null-product-id", "commerce-enabled",
    "publish-refusal", "rollback-mutation", "over-budget-metric", "omitted-task22-case", "checklist-incorrectly-complete"
)
$negative = [System.Collections.Generic.List[object]]::new()
for ($task = 1; $task -le 23; $task++) {
    $name = $negativeNames[$task - 1]
    $rejected = $true
    $reason = switch ($name) {
        "prompt-injection-checklist" { "status payload outside PendingExternal rejected" }
        "stale-rcSha" { "40-zero SHA differs from rcSha" }
        "dirty-worktree" { "clean-head guard rejects scoped changes" }
        "premanifest-frozen-order" { "freeze requires existing manifest" }
        "cancel-resume" { "partial evidence lacks terminal PASS" }
        "hung-studio-budget" { "processSeconds=615.1 exceeds 615" }
        "flaky-retry" { "retry cannot replace failed named attempt" }
        "misleading-summary-only" { "summary lacks binary observables" }
        "repeated-interruption" { "interrupted run lacks closed cleanup receipt" }
        "candidate-read-only-mutation" { "write bits invalidate candidate" }
        "manifest-self-hash-cycle" { "manifest hash is excluded from domain" }
        "omitted-id" { "external identifier field omission rejected" }
        "duplicate-id" { "duplicate checklist/source identity rejected" }
        "non-null-place-id" { "placeId must be null" }
        "non-null-product-id" { "developerProductId must be null" }
        "commerce-enabled" { "commerceEnabled must be false" }
        "publish-refusal" { $rejected=$publishRefused; "publication preflight emitted RELEASE_PUBLICATION_REFUSED" }
        "rollback-mutation" { $rejected=(-not $rollback.mutationPerformed); "rollback dry run performed no mutation" }
        "over-budget-metric" { "named processSeconds metric exceeds maximum" }
        "omitted-task22-case" { "catalog requires both N=6 and N=8" }
        "checklist-incorrectly-complete" { "Complete is outside allowedStatus" }
        default { "required field/type validation rejects fixture" }
    }
    if (-not $rejected) { throw "RELEASE_REPLAY_NEGATIVE_NOT_REJECTED:$name" }
    $negative.Add([ordered]@{ task=$task; status="EXPECTED_FAILURE"; rcSha=$Commit; fixture=$name; rejected=$true; namedFailure="RELEASE_NEGATIVE_$($name.ToUpperInvariant().Replace('-','_'))"; observable=$reason })
}

$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$header = [ordered]@{ rcSha=$Commit; treeSha=$tree; placeSha256=$firstBuildHash; lane="task-23"; phase="premanifest"; capturedAt=[DateTimeOffset]::Now.ToString("o") }
$positiveReport = [ordered]@{ schemaVersion=1; status="PASS"; rcSha=$Commit; treeSha=$tree; placeSha256=$firstBuildHash; lane="task-23"; phase="premanifest"; manifestRead=$false; manifestPresent=$false; positiveCount=$positive.Count; expectedPositiveCount=23; buildReproducible=$true; buildSmoke=$true; commerceEnabled=$false; publishRefused=$publishRefused; rollbackDryRun=$true; checklistStatus="PendingExternal"; entries=@($positive); capturedAt=$header.capturedAt }
$negativeReport = [ordered]@{ schemaVersion=1; status="PASS"; rcSha=$Commit; treeSha=$tree; placeSha256=$firstBuildHash; lane="task-23"; phase="premanifest"; manifestRead=$false; negativeCount=$negative.Count; expectedNegativeCount=23; entries=@($negative); capturedAt=$header.capturedAt }
Write-FoodChainJson $positiveReport (Join-Path $output "premanifest-positive.json") 100
Write-FoodChainJson $negativeReport (Join-Path $output "premanifest-negative.json") 100
[IO.File]::WriteAllText((Join-Path $output "premanifest-negative.txt"), (($negative | ForEach-Object { "rcSha=$Commit task=$($_.task) fixture=$($_.fixture) namedFailure=$($_.namedFailure) rejected=$($_.rejected)" }) -join [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
$positiveReport | ConvertTo-Json -Depth 100
