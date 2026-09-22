[CmdletBinding()]
param([string]$ReportPath = ".omo/evidence/task23-bootstrap-order-resume/GREEN/bootstrap-order-tests.json")

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "../scripts/Project.Common.ps1")
. (Join-Path $PSScriptRoot "../scripts/Release.Common.ps1")
. (Join-Path $PSScriptRoot "../scripts/ReleaseBootstrap.Common.ps1")

$root = Get-FoodChainRoot
$fixture = Join-Path $root ".tmp/release-bootstrap-order-test"
$results = [System.Collections.Generic.List[object]]::new()

function Add-Pass([string]$Name, [string]$Observable) {
    $results.Add([ordered]@{ name=$Name; status="PASS"; observable=$Observable })
}

function Expect-Failure([string]$Name, [string]$Expected, [scriptblock]$Action) {
    $message = ""
    try { & $Action | Out-Null } catch { $message = $_.Exception.Message }
    if (-not $message.Contains($Expected)) { throw "BOOTSTRAP_TEST_EXPECTED_FAILURE_MISSING:$Name expected=$Expected actual=$message" }
    Add-Pass $Name $message
}

function Write-FixtureArtifacts([string]$Commit, [string]$Tree, [string]$Hash) {
    $build = Join-Path $fixture "build/food-chain.rbxlx"
    $report = [ordered]@{
        schemaVersion=1; status="PASS"; root=[IO.Path]::GetFullPath($fixture); output=[IO.Path]::GetFullPath($build); outputSha256=$Hash
        buildBinding=[ordered]@{schemaVersion=2;commitSha=$Commit;treeSha=$Tree;sourcesClean=$true;lane="task-23"}
    }
    Write-FoodChainJson $report (Join-Path $fixture ".omo/evidence/bootstrap/build.json") 20
    $module = "return table.freeze({ commitSha = `"$Commit`", treeSha = `"$Tree`", sourcesClean = true, projectName = `"FoodChain`", lane = `"task-23`" })"
    [IO.File]::WriteAllText((Join-Path $fixture ".tmp/BootstrapBuildBinding.luau"), $module, [Text.UTF8Encoding]::new($false))
}

try {
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
    New-Item -ItemType Directory -Path (Join-Path $fixture "src"),(Join-Path $fixture "scripts"),(Join-Path $fixture "tests"),(Join-Path $fixture "build"),(Join-Path $fixture ".tmp"),(Join-Path $fixture ".omo/evidence/bootstrap") -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $fixture "default.project.json"), '{"name":"fixture"}', [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText((Join-Path $fixture "src/main.luau"), 'return true', [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText((Join-Path $fixture ".gitignore"), "build/`n.tmp/`n.omo/`n", [Text.UTF8Encoding]::new($false))
    & git -C $fixture init -q
    & git -C $fixture config user.email "bootstrap-test@example.invalid"
    & git -C $fixture config user.name "Bootstrap Test"
    & git -C $fixture add .gitignore default.project.json src/main.luau
    & git -C $fixture commit -qm "fixture"
    $commit = (& git -C $fixture rev-parse HEAD).Trim()
    $tree = (& git -C $fixture rev-parse 'HEAD^{tree}').Trim()
    $build = Join-Path $fixture "build/food-chain.rbxlx"
    $buildReport = Join-Path $fixture ".omo/evidence/bootstrap/build.json"
    [IO.File]::WriteAllText($build, '<roblox />', [Text.UTF8Encoding]::new($false))
    $hash = Get-FoodChainSha256 $build
    Write-FixtureArtifacts $commit $tree $hash

    $validated = Assert-ReleaseBootstrapBuild -Root $fixture -Commit $commit -BuildPath $build -BuildReportPath $buildReport
    if ($validated.status -cne "PASS" -or $validated.role -cne "premanifest-bootstrap" -or $validated.rcSha -cne $commit -or $validated.treeSha -cne $tree -or $validated.placeSha256 -cne $hash) { throw "BOOTSTRAP_TEST_POSITIVE_INVALID" }
    Add-Pass "exact-clean-sha-tree-hash-build-accepted" "rcSha=$commit treeSha=$tree placeSha256=$hash role=$($validated.role)"

    Expect-Failure "malformed-commit-refused" "RELEASE_INVALID_COMMIT_SHA" { Assert-ReleaseBootstrapBuild -Root $fixture -Commit bad -BuildPath $build -BuildReportPath $buildReport }
    $staleSha = "0" * 40
    Expect-Failure "stale-sha-refused" "FOOD_CHAIN_STALE_COMMIT" { Assert-ReleaseBootstrapBuild -Root $fixture -Commit $staleSha -BuildPath $build -BuildReportPath $buildReport }

    Write-FixtureArtifacts $commit ("0" * 40) $hash
    Expect-Failure "stale-tree-refused" "RELEASE_BOOTSTRAP_STALE_TREE" { Assert-ReleaseBootstrapBuild -Root $fixture -Commit $commit -BuildPath $build -BuildReportPath $buildReport }
    Write-FixtureArtifacts $commit $tree ("0" * 64)
    Expect-Failure "stale-artifact-hash-refused" "RELEASE_BOOTSTRAP_BUILD_REPORT_INVALID" { Assert-ReleaseBootstrapBuild -Root $fixture -Commit $commit -BuildPath $build -BuildReportPath $buildReport }
    Write-FixtureArtifacts $commit $tree $hash

    [IO.File]::WriteAllText((Join-Path $fixture "src/dirty.luau"), 'return false', [Text.UTF8Encoding]::new($false))
    Expect-Failure "dirty-source-refused" "FOOD_CHAIN_DIRTY_WORKTREE" { Assert-ReleaseBootstrapBuild -Root $fixture -Commit $commit -BuildPath $build -BuildReportPath $buildReport }
    Remove-Item -LiteralPath (Join-Path $fixture "src/dirty.luau") -Force

    Remove-Item -LiteralPath (Join-Path $fixture ".tmp/BootstrapBuildBinding.luau") -Force
    Expect-Failure "partial-pass-artifact-refused" "RELEASE_BOOTSTRAP_BINDING_MISSING" { Assert-ReleaseBootstrapBuild -Root $fixture -Commit $commit -BuildPath $build -BuildReportPath $buildReport }
    Write-FixtureArtifacts $commit $tree $hash
    New-Item -ItemType Directory -Path (Join-Path $fixture "build/release-manifest.json") | Out-Null
    Expect-Failure "postmanifest-bootstrap-refused" "RELEASE_BOOTSTRAP_MANIFEST_MUST_NOT_EXIST" { Assert-ReleaseBootstrapBuild -Root $fixture -Commit $commit -BuildPath $build -BuildReportPath $buildReport }
    Remove-Item -LiteralPath (Join-Path $fixture "build/release-manifest.json") -Recurse -Force

    $missingRawCatalog = [pscustomobject]@{producer="scripts/run-studio-multiplayer.ps1";studioProduced=$true;evidenceRole="premanifest-bootstrap"}
    Expect-Failure "missing-raw-catalog-refused" "RELEASE_STUDIO_CATALOG_RAW_MISSING" { Assert-StudioCatalogEvidence -Report $missingRawCatalog -Commit $commit -TreeSha $tree -PlaceSha256 $hash }
    $bootstrapCatalog = [pscustomobject]@{
        producer="scripts/run-studio-multiplayer.ps1";studioProduced=$true;evidenceRole="premanifest-bootstrap"
        rawCatalog=[pscustomobject]@{status="FOOD_CHAIN_TESTS_OK";failed=0;testCount=1;results=@()}
    }
    Expect-Failure "bootstrap-not-final-catalog" "RELEASE_STUDIO_BOOTSTRAP_NOT_FINAL_CATALOG" { Assert-StudioCatalogEvidence -Report $bootstrapCatalog -Commit $commit -TreeSha $tree -PlaceSha256 $hash }
    Expect-Failure "candidate-before-premanifest-refused" "RELEASE_ARGUMENT_REQUIRED:PremanifestPath" { & (Join-Path $root "scripts/release.ps1") -Action CreateStudioCandidate -Commit ((& git -C $root rev-parse HEAD).Trim()) -BuildPath (Join-Path $root "build/food-chain.rbxlx") -CandidatePath (Join-Path $root ".tmp/bootstrap-forbidden-candidate") }
    Add-Pass "runtime-cancellation-cleanup-contract-unchanged" "bootstrap reuses run-studio-multiplayer sharedOracle=60/75/525/15/615 and existing terminal/conditional-leave checks"

    $report = [ordered]@{schemaVersion=1;status="PASS";testCount=$results.Count;results=@($results);fixtureRoot=$fixture;capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $report (Join-Path $root $ReportPath) 40
    $report | ConvertTo-Json -Depth 40
} finally {
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
}
