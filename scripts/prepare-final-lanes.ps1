[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Commit,
    [Parameter(Mandatory)][string]$Candidate,
    [Parameter(Mandatory)][string]$Lanes,
    [string]$OutputRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
. (Join-Path $PSScriptRoot "Release.Common.ps1")

function Invoke-FinalLaneGit {
    param([Parameter(Mandatory)][string[]]$Arguments)
    $result = & $script:git -C $script:root @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "FINAL_LANE_GIT_FAILED:$($Arguments -join ' '):$($result -join [Environment]::NewLine)" }
    return ($result | Out-String).Trim()
}

function Assert-FinalLaneOutputRoot {
    param([Parameter(Mandatory)][string]$Path)
    $base = [IO.Path]::GetFullPath((Join-Path $script:root ".omo/evidence"))
    $full = [IO.Path]::GetFullPath($Path)
    $separator = [IO.Path]::DirectorySeparatorChar
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    if ($full -ceq $base -or -not $full.StartsWith($base.TrimEnd($separator, [IO.Path]::AltDirectorySeparatorChar) + $separator, $comparison)) { throw "FINAL_LANE_OUTPUT_OUTSIDE_EVIDENCE:$full" }
    if (Test-Path -LiteralPath $full) { throw "FINAL_LANE_OUTPUT_ROOT_EXISTS:$full" }
    return $full
}

function Assert-FinalLaneWorktree {
    param([string]$Path, [string]$ExpectedCommit, [string]$ExpectedTree)
    $head = (& $script:git -C $Path rev-parse HEAD 2>&1 | Out-String).Trim()
    $tree = (& $script:git -C $Path rev-parse 'HEAD^{tree}' 2>&1 | Out-String).Trim()
    if ($head -cne $ExpectedCommit -or $tree -cne $ExpectedTree) { throw "FINAL_LANE_WORKTREE_IDENTITY_MISMATCH:$Path" }
    & $script:git -C $Path symbolic-ref -q HEAD *> $null
    if ($LASTEXITCODE -eq 0) { throw "FINAL_LANE_WORKTREE_NOT_DETACHED:$Path" }
    $status = (& $script:git -C $Path status --porcelain 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $status) { throw "FINAL_LANE_WORKTREE_DIRTY:${Path}:$status" }
}

function Remove-FinalLaneWorktrees {
    param([System.Collections.Generic.List[string]]$Paths, [string]$RootPath)
    $failures = [System.Collections.Generic.List[string]]::new()
    foreach ($path in @($Paths | Sort-Object Length -Descending)) {
        if (-not (Test-Path -LiteralPath $path -PathType Container)) { continue }
        if (-not $IsWindows) { & chmod -R u+w $path *> $null }
        & $script:git -C $script:root worktree remove --force $path *> $null
        if ($LASTEXITCODE -ne 0) { $failures.Add($path) }
    }
    if ($failures.Count -eq 0 -and $RootPath -and (Test-Path -LiteralPath $RootPath)) { Remove-Item -LiteralPath $RootPath -Recurse -Force }
    return @($failures)
}

$root = Get-FoodChainRoot
$git = Get-FoodChainGit
Assert-ReleaseSha $Commit
$resolvedCommit = Invoke-FinalLaneGit @("rev-parse", "$Commit^{commit}")
if ($resolvedCommit -cne $Commit) { throw "FINAL_LANE_COMMIT_NOT_CANONICAL:requested=$Commit resolved=$resolvedCommit" }
$head = Invoke-FinalLaneGit @("rev-parse", "HEAD")
if ($head -cne $Commit) { throw "FINAL_LANE_WRONG_SHA:requested=$Commit head=$head" }
$dirty = Invoke-FinalLaneGit @("status", "--porcelain=v1", "--untracked-files=all")
if ($dirty) { throw "FINAL_LANE_SOURCE_DIRTY:$dirty" }
$tree = Invoke-FinalLaneGit @("rev-parse", "$Commit^{tree}")

$requested = @($Lanes -split ',' | ForEach-Object { $_.Trim() })
$allowed = @("F1", "F2", "F3", "F4")
if ($requested.Count -ne 4 -or @($requested | Select-Object -Unique).Count -ne 4 -or @(Compare-Object @($requested | Sort-Object) $allowed).Count -ne 0) { throw "FINAL_LANE_SET_INVALID:$Lanes" }

$source = Assert-FrozenCandidateIdentity -CandidatePath (Join-Path ([IO.Path]::GetFullPath($Candidate)) "food-chain.rbxlx") -Commit $Commit -TreeSha $tree
$sourceDirectory = [IO.Path]::GetFullPath($Candidate)
$sourceManifest = Join-Path $sourceDirectory "release-manifest.json"
$sourceBuild = Join-Path $sourceDirectory "food-chain.rbxlx"
$sourceBuildHash = Get-FoodChainSha256 $sourceBuild
$sourceManifestHash = Get-FoodChainSha256 $sourceManifest
$seleneStandardLibrary = Join-Path $root "roblox.yml"
if (-not (Test-Path -LiteralPath $seleneStandardLibrary -PathType Leaf) -or (Get-Item -LiteralPath $seleneStandardLibrary).Length -le 0) { throw "FINAL_LANE_SELENE_STANDARD_LIBRARY_MISSING" }
$seleneStandardLibraryHash = Get-FoodChainSha256 $seleneStandardLibrary
$output = Assert-FinalLaneOutputRoot $(if ($OutputRoot) { $OutputRoot } else { Join-Path $root (".omo/evidence/final-lanes-" + [Guid]::NewGuid().ToString("N")) })
$sourcePrefix = $sourceDirectory.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
if ($output.StartsWith($sourcePrefix, [StringComparison]::Ordinal) -or $sourceDirectory.StartsWith(($output.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar), [StringComparison]::Ordinal)) { throw "FINAL_LANE_CANDIDATE_OUTPUT_OVERLAP" }

$created = [System.Collections.Generic.List[string]]::new()
try {
    New-Item -ItemType Directory -Path (Join-Path $output "worktrees") -Force | Out-Null
    foreach ($lane in $allowed) {
        New-Item -ItemType Directory -Path (Join-Path $output $lane) | Out-Null
    }
    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($lane in $allowed) {
        $worktree = Join-Path $output "worktrees/$lane"
        & $git -C $root worktree add --detach $worktree $Commit *> $null
        if ($LASTEXITCODE -ne 0) { throw "FINAL_LANE_WORKTREE_CREATE_FAILED:$lane" }
        $created.Add($worktree)
        Assert-FinalLaneWorktree $worktree $Commit $tree
        $bindingDirectory = Join-Path $worktree ".tmp"
        New-Item -ItemType Directory -Path $bindingDirectory -Force | Out-Null
        $binding = @"
-- Generated by scripts/prepare-final-lanes.ps1 from the frozen candidate identity.
return table.freeze({
    schemaVersion = 2,
    commitSha = "$Commit",
    treeSha = "$tree",
    sourcesClean = true,
    projectName = "FoodChain",
    lane = "task-23",
})
"@
        [IO.File]::WriteAllText((Join-Path $bindingDirectory "BootstrapBuildBinding.luau"), $binding, [Text.UTF8Encoding]::new($false))
        Copy-Item -LiteralPath $seleneStandardLibrary -Destination (Join-Path $worktree "roblox.yml")
        if ((Get-FoodChainSha256 (Join-Path $worktree "roblox.yml")) -cne $seleneStandardLibraryHash) { throw "FINAL_LANE_SELENE_STANDARD_LIBRARY_STALE:$lane" }
        $laneCandidate = Join-Path $worktree "build/final-candidate"
        New-Item -ItemType Directory -Path $laneCandidate | Out-Null
        Copy-Item -LiteralPath $sourceBuild -Destination (Join-Path $laneCandidate "food-chain.rbxlx")
        Copy-Item -LiteralPath $sourceManifest -Destination (Join-Path $laneCandidate "release-manifest.json")
        Set-ReleaseReadOnly (Join-Path $laneCandidate "food-chain.rbxlx")
        Set-ReleaseReadOnly (Join-Path $laneCandidate "release-manifest.json")
        Set-ReleaseReadOnly $laneCandidate -Directory
        $copy = Assert-FrozenCandidateIdentity -CandidatePath (Join-Path $laneCandidate "food-chain.rbxlx") -Commit $Commit -TreeSha $tree
        if ($copy.placeSha256 -cne $sourceBuildHash -or (Get-FoodChainSha256 $copy.manifest) -cne $sourceManifestHash) { throw "FINAL_LANE_COPY_HASH_MISMATCH:$lane" }
        Assert-FinalLaneWorktree $worktree $Commit $tree
        $records.Add([ordered]@{lane=$lane;worktree=$worktree;candidate=$laneCandidate;output=(Join-Path $output $lane);rcSha=$Commit;treeSha=$tree;buildSha256=$sourceBuildHash;manifestSha256=$sourceManifestHash;seleneStandardLibrarySha256=$seleneStandardLibraryHash;candidateReadOnly=$true})
    }
    if ((Get-FoodChainSha256 $sourceBuild) -cne $sourceBuildHash -or (Get-FoodChainSha256 $sourceManifest) -cne $sourceManifestHash) { throw "FINAL_LANE_SOURCE_MUTATION_DETECTED" }
    $registry = [ordered]@{schemaVersion=1;status="PREPARED";rcSha=$Commit;treeSha=$tree;originalCandidate=$sourceDirectory;originalBuildSha256=$sourceBuildHash;originalManifestSha256=$sourceManifestHash;seleneStandardLibrarySha256=$seleneStandardLibraryHash;lanes=@($records);capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $registry (Join-Path $output "lane-registry.json") 30
    $registry | ConvertTo-Json -Depth 30
} catch {
    $originalError = $_.Exception.Message
    $cleanupFailures = @(Remove-FinalLaneWorktrees $created $output)
    if ($cleanupFailures.Count -gt 0) { throw "FINAL_LANE_PREPARATION_FAILED:$originalError;CLEANUP_INCOMPLETE:$($cleanupFailures -join ',')" }
    throw $originalError
}
