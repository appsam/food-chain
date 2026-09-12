[CmdletBinding()]
param(
    [Parameter(Mandatory)][switch]$ReadOnly,
    [Parameter(Mandatory)][string]$Commit,
    [Parameter(Mandatory)][string]$Manifest,
    [Parameter(Mandatory)][string]$OutputDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
. (Join-Path $PSScriptRoot "Release.Common.ps1")

$root = Get-FoodChainRoot
Assert-ReleaseSha $Commit
$output = Assert-FoodChainDescendant -Root $root -Path $OutputDir -FailureName "RELEASE_VERIFY_OUTPUT_OUTSIDE_ROOT"
$manifestPath = Assert-FoodChainDescendant -Root $root -Path $Manifest -FailureName "RELEASE_MANIFEST_OUTSIDE_ROOT"
$candidate = Split-Path -Parent $manifestPath
$candidateBuild = Join-Path $candidate "food-chain.rbxlx"
if ([IO.Path]::GetFullPath($output).StartsWith(([IO.Path]::GetFullPath($candidate) + [IO.Path]::DirectorySeparatorChar), [StringComparison]::Ordinal)) {
    throw "RELEASE_VERIFY_OUTPUT_INSIDE_CANDIDATE"
}
$beforeManifest = Get-FoodChainSha256 $manifestPath
$beforeBuild = Get-FoodChainSha256 $candidateBuild
$value = Get-ReleaseJson $manifestPath

if ($value.rcSha -cne $Commit) { throw "RELEASE_VERIFY_STALE_RCSHA" }
$actualCommit = (& git -C $root rev-parse HEAD).Trim()
$actualTree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
if ($actualCommit -cne $Commit) { throw "RELEASE_VERIFY_WRONG_CHECKOUT" }
if ($value.treeSha -cne $actualTree) { throw "RELEASE_VERIFY_STALE_TREE" }
if ($value.lane -cne "task-23") { throw "RELEASE_VERIFY_WRONG_LANE" }
try { Assert-ReleaseManifestAcyclic $value } catch { throw "RELEASE_VERIFY_$($_.Exception.Message)" }
if ($null -ne $value.placeId -or $null -ne $value.placeVersion -or [bool]$value.commerceEnabled) { throw "RELEASE_VERIFY_COMMERCE_SHAPE" }
Assert-DisabledReleaseConfig $value.hashDomain.release
if ($value.humanChecklistStatus -cne "PendingExternal" -or $value.hashDomain.humanChecklistStatus -cne "PendingExternal") { throw "RELEASE_VERIFY_CHECKLIST_COMPLETE_FORBIDDEN" }

$sources = @($value.hashDomain.sourceHashes)
$sourcePaths = @($sources | ForEach-Object { [string]$_.path })
if (@($sourcePaths | Select-Object -Unique).Count -ne $sourcePaths.Count) { throw "RELEASE_VERIFY_DUPLICATE_SOURCE" }
$actualSources = @(Get-ReleaseTrackedHashes -Root $root)
if ($sources.Count -ne $actualSources.Count) { throw "RELEASE_VERIFY_OMITTED_SOURCE" }
foreach ($expected in $actualSources) {
    $matches = @($sources | Where-Object { $_.path -ceq $expected.path })
    if ($matches.Count -ne 1) { throw "RELEASE_VERIFY_SOURCE_CARDINALITY:$($expected.path)" }
    if ($matches[0].sha256 -cne $expected.sha256) { throw "RELEASE_VERIFY_SOURCE_HASH:$($expected.path)" }
}

if ((Get-FoodChainSha256 (Join-Path $root "config/release.json")) -cne $value.hashDomain.configSha256) { throw "RELEASE_VERIFY_CONFIG_HASH" }
if ((Get-FoodChainSha256 (Join-Path $root "config/user-qa-checklist.json")) -cne $value.hashDomain.checklistSha256) { throw "RELEASE_VERIFY_CHECKLIST_HASH" }
Assert-ReleaseChecklist (Get-ReleaseJson (Join-Path $root "config/user-qa-checklist.json"))
if ($beforeBuild -cne $value.hashDomain.buildSha256) { throw "RELEASE_VERIFY_BUILD_HASH" }
foreach ($name in @("premanifest", "studio")) {
    $entry = $value.hashDomain.evidence.$name
    if ($null -eq $entry -or -not (Test-Path -LiteralPath $entry.path -PathType Leaf)) { throw "RELEASE_VERIFY_EVIDENCE_MISSING:$name" }
    if ((Get-FoodChainSha256 $entry.path) -cne $entry.sha256) { throw "RELEASE_VERIFY_EVIDENCE_HASH:$name" }
    $evidence = Get-ReleaseJson $entry.path
    if ($evidence.rcSha -cne $Commit -or $evidence.status -cne "PASS") { throw "RELEASE_VERIFY_EVIDENCE_IDENTITY:$name" }
}
$children = @($value.hashDomain.evidence.children)
if ($children.Count -le 2) { throw "RELEASE_VERIFY_EVIDENCE_CHILDREN_MISSING" }
foreach ($child in $children) {
    $path = Assert-FoodChainDescendant -Root $root -Path ([string]$child.path) -FailureName "RELEASE_VERIFY_EVIDENCE_OUTSIDE_ROOT"
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "RELEASE_VERIFY_EVIDENCE_CHILD_MISSING:$path" }
    if ((Get-FoodChainSha256 $path) -cne $child.sha256) { throw "RELEASE_VERIFY_EVIDENCE_CHILD_HASH:$path" }
}

Assert-ReadOnlyFile $manifestPath
Assert-ReadOnlyFile $candidateBuild
Assert-ReadOnlyDirectory $candidate
New-Item -ItemType Directory -Path $output -Force | Out-Null
$result = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    readOnly = $true
    rcSha = $Commit
    treeSha = $actualTree
    placeSha256 = $beforeBuild
    lane = "task-23"
    manifest = $manifestPath
    manifestSha256 = $beforeManifest
    candidate = $candidate
    candidateReadOnly = $true
    sourceCount = $sources.Count
    evidenceHashesVerified = @("premanifest", "studio", "children")
    manifestUnchanged = $false
    buildUnchanged = $false
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
$result.manifestUnchanged = (Get-FoodChainSha256 $manifestPath) -ceq $beforeManifest
$result.buildUnchanged = (Get-FoodChainSha256 $candidateBuild) -ceq $beforeBuild
if (-not $result.manifestUnchanged -or -not $result.buildUnchanged) { throw "RELEASE_VERIFY_MUTATION_DETECTED" }
Write-FoodChainJson -Value $result -Path (Join-Path $output "verifier-attestation.json") -Depth 100
$result | ConvertTo-Json -Depth 100
