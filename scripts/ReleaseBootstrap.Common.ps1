Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Assert-ReleaseBootstrapBuild {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$BuildPath,
        [Parameter(Mandatory)][string]$BuildReportPath
    )
    Assert-ReleaseSha $Commit
    $rootPath = [IO.Path]::GetFullPath($Root)
    Assert-FoodChainCleanHead -Root $rootPath -Commit $Commit | Out-Null
    $tree = (& git -C $rootPath rev-parse 'HEAD^{tree}').Trim()
    if ($LASTEXITCODE -ne 0 -or $tree -cnotmatch '^[0-9a-f]{40}$') { throw "RELEASE_BOOTSTRAP_TREE_UNAVAILABLE" }
    if (Test-Path -LiteralPath (Join-Path $rootPath "build/release-manifest.json")) { throw "RELEASE_BOOTSTRAP_MANIFEST_MUST_NOT_EXIST" }
    if (Test-Path -LiteralPath (Join-Path $rootPath ".omo/evidence/todo23-final/task-23/studio-candidate/identity.json")) { throw "RELEASE_BOOTSTRAP_CANDIDATE_MUST_NOT_EXIST" }

    $build = Assert-FoodChainDescendant -Root $rootPath -Path $BuildPath -FailureName "RELEASE_BOOTSTRAP_BUILD_OUTSIDE_ROOT"
    if (-not (Test-Path -LiteralPath $build -PathType Leaf)) { throw "RELEASE_BOOTSTRAP_BUILD_MISSING:$build" }
    $reportPath = Assert-FoodChainDescendant -Root $rootPath -Path $BuildReportPath -FailureName "RELEASE_BOOTSTRAP_REPORT_OUTSIDE_ROOT"
    $report = Get-ReleaseJson $reportPath
    $binding = Get-ReleaseProperty $report "buildBinding"
    $placeHash = Get-FoodChainSha256 $build
    if ((Get-ReleaseProperty $report "status") -cne "PASS" -or [IO.Path]::GetFullPath([string](Get-ReleaseProperty $report "root")) -cne $rootPath -or
        [IO.Path]::GetFullPath([string](Get-ReleaseProperty $report "output")) -cne $build -or (Get-ReleaseProperty $report "outputSha256") -cne $placeHash) {
        throw "RELEASE_BOOTSTRAP_BUILD_REPORT_INVALID"
    }
    if ((Get-ReleaseProperty $binding "commitSha") -cne $Commit) { throw "RELEASE_BOOTSTRAP_STALE_RCSHA" }
    if ((Get-ReleaseProperty $binding "treeSha") -cne $tree) { throw "RELEASE_BOOTSTRAP_STALE_TREE" }
    if (-not [bool](Get-ReleaseProperty $binding "sourcesClean")) { throw "RELEASE_BOOTSTRAP_DIRTY_BUILD" }
    if ((Get-ReleaseProperty $binding "lane") -cne "task-23") { throw "RELEASE_BOOTSTRAP_WRONG_BUILD_LANE" }

    $modulePath = Join-Path $rootPath ".tmp/BootstrapBuildBinding.luau"
    if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) { throw "RELEASE_BOOTSTRAP_BINDING_MISSING:$modulePath" }
    $module = Get-Content -LiteralPath $modulePath -Raw
    $commitMatch = [regex]::Match($module, 'commitSha\s*=\s*"([0-9a-f]{40})"')
    $treeMatch = [regex]::Match($module, 'treeSha\s*=\s*"([0-9a-f]{40})"')
    $cleanMatch = [regex]::Match($module, 'sourcesClean\s*=\s*(true|false)')
    $laneMatch = [regex]::Match($module, 'lane\s*=\s*"([^"]*)"')
    if (-not $commitMatch.Success -or -not $treeMatch.Success -or -not $cleanMatch.Success -or -not $laneMatch.Success) { throw "RELEASE_BOOTSTRAP_BINDING_INVALID" }
    if ($commitMatch.Groups[1].Value -cne $Commit) { throw "RELEASE_BOOTSTRAP_BINDING_STALE_RCSHA" }
    if ($treeMatch.Groups[1].Value -cne $tree) { throw "RELEASE_BOOTSTRAP_BINDING_STALE_TREE" }
    if ($cleanMatch.Groups[1].Value -cne "true") { throw "RELEASE_BOOTSTRAP_BINDING_DIRTY" }
    if ($laneMatch.Groups[1].Value -cne "task-23") { throw "RELEASE_BOOTSTRAP_BINDING_WRONG_LANE" }

    return [ordered]@{ schemaVersion=1; status="PASS"; role="premanifest-bootstrap"; rcSha=$Commit; treeSha=$tree; placePath=$build; placeSha256=$placeHash; buildReportPath=$reportPath; manifestPresent=$false; candidatePresent=$false }
}
