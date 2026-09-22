[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("ValidateConfig", "PublishPreflight", "RollbackDryRun", "CreateStudioCandidate", "GenerateManifest", "Freeze")][string]$Action,
    [Parameter(Mandatory)][string]$Commit,
    [string]$BuildPath,
    [string]$PremanifestPath,
    [string]$StudioPath,
    [string]$ManifestPath,
    [string]$CandidatePath,
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
. (Join-Path $PSScriptRoot "Release.Common.ps1")

$root = Get-FoodChainRoot
Assert-ReleaseSha -Commit $Commit
$actualCommit = (& git -C $root rev-parse HEAD).Trim()
if ($actualCommit -cne $Commit) { throw "RELEASE_STALE_COMMIT:expected=$Commit actual=$actualCommit" }
if ($Action -in @("GenerateManifest", "Freeze")) { Assert-FoodChainCleanHead -Root $root -Commit $Commit | Out-Null }
$configPath = Join-Path $root "config/release.json"
$checklistPath = Join-Path $root "config/user-qa-checklist.json"
$config = Get-ReleaseJson -Path $configPath
$checklist = Get-ReleaseJson -Path $checklistPath
Assert-DisabledReleaseConfig -Config $config
Assert-ReleaseChecklist -Checklist $checklist

if ($Action -ceq "PublishPreflight") {
    throw "RELEASE_PUBLICATION_REFUSED: unpublished candidate; commerce disabled; owner-approved external publication required"
}

if ($Action -ceq "ValidateConfig") {
    $result = [ordered]@{ schemaVersion=1; status="PASS"; rcSha=$Commit; lane="task-23"; commerceEnabled=$false; placeId=$null; placeVersion=$null; cloud=$config.cloud; checklistStatus="PendingExternal"; capturedAt=[DateTimeOffset]::Now.ToString("o") }
} elseif ($Action -ceq "RollbackDryRun") {
    $result = [ordered]@{ schemaVersion=1; status="PASS"; rcSha=$Commit; lane="task-23"; dryRun=$true; mutationPerformed=$false; publishAttempted=$false; rollbackTarget="owner-selected-prior-version"; guard="explicit-owner-approval-required"; capturedAt=[DateTimeOffset]::Now.ToString("o") }
} elseif ($Action -ceq "CreateStudioCandidate") {
    foreach ($pair in @(@("BuildPath",$BuildPath), @("PremanifestPath",$PremanifestPath), @("CandidatePath",$CandidatePath))) {
        if ([string]::IsNullOrWhiteSpace([string]$pair[1])) { throw "RELEASE_ARGUMENT_REQUIRED:$($pair[0])" }
    }
    $build = Assert-FoodChainDescendant -Root $root -Path $BuildPath -FailureName "RELEASE_BUILD_OUTSIDE_ROOT"
    $premanifest = Assert-FoodChainDescendant -Root $root -Path $PremanifestPath -FailureName "RELEASE_EVIDENCE_OUTSIDE_ROOT"
    $candidate = Assert-FoodChainDescendant -Root $root -Path $CandidatePath -FailureName "RELEASE_CANDIDATE_OUTSIDE_ROOT"
    if (-not (Test-Path -LiteralPath $build -PathType Leaf)) { throw "RELEASE_INPUT_MISSING:$build" }
    if (-not (Test-Path -LiteralPath $premanifest -PathType Leaf)) { throw "RELEASE_INPUT_MISSING:$premanifest" }
    if (Test-Path -LiteralPath $candidate) { throw "RELEASE_STUDIO_CANDIDATE_ALREADY_EXISTS" }
    if (Test-Path -LiteralPath (Join-Path $root "build/release-manifest.json")) { throw "RELEASE_STUDIO_CANDIDATE_POSTMANIFEST_FORBIDDEN" }
    $tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    Assert-ReleasePremanifestEvidence -Report (Get-ReleaseJson $premanifest) -Root $root -PremanifestPath $premanifest -Commit $Commit -TreeSha $tree -PlaceSha256 (Get-FoodChainSha256 $build)
    New-Item -ItemType Directory -Path $candidate | Out-Null
    $candidateBuild = Join-Path $candidate "food-chain.rbxlx"
    Copy-Item -LiteralPath $build -Destination $candidateBuild
    $identityPath = Join-Path $candidate "identity.json"
    $identity = [ordered]@{ schemaVersion=1; status="PASS"; rcSha=$Commit; treeSha=$tree; lane="task-23"; placeSha256=Get-FoodChainSha256 $candidateBuild; placeBytes=(Get-Item -LiteralPath $candidateBuild).Length; manifestPresent=$false; isFrozenCandidate=$false; candidate=$candidateBuild; capturedAt=[DateTimeOffset]::Now.ToString("o") }
    Write-FoodChainJson $identity $identityPath 30
    Set-ReleaseReadOnly $candidateBuild
    Set-ReleaseReadOnly $identityPath
    Set-ReleaseReadOnly $candidate -Directory
    Assert-StudioCandidateIdentity -CandidatePath $candidateBuild -Commit $Commit -TreeSha $tree | Out-Null
    $result = $identity
} elseif ($Action -ceq "GenerateManifest") {
    foreach ($pair in @(@("BuildPath",$BuildPath), @("PremanifestPath",$PremanifestPath), @("StudioPath",$StudioPath), @("ManifestPath",$ManifestPath))) {
        if ([string]::IsNullOrWhiteSpace([string]$pair[1])) { throw "RELEASE_ARGUMENT_REQUIRED:$($pair[0])" }
    }
    $build = Assert-FoodChainDescendant -Root $root -Path $BuildPath -FailureName "RELEASE_BUILD_OUTSIDE_ROOT"
    $premanifest = Assert-FoodChainDescendant -Root $root -Path $PremanifestPath -FailureName "RELEASE_EVIDENCE_OUTSIDE_ROOT"
    $studio = Assert-FoodChainDescendant -Root $root -Path $StudioPath -FailureName "RELEASE_EVIDENCE_OUTSIDE_ROOT"
    $manifest = Assert-FoodChainDescendant -Root $root -Path $ManifestPath -FailureName "RELEASE_MANIFEST_OUTSIDE_ROOT"
    if (Test-Path -LiteralPath $manifest) { throw "RELEASE_MANIFEST_ALREADY_EXISTS" }
    foreach ($path in @($build,$premanifest,$studio)) { if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "RELEASE_INPUT_MISSING:$path" } }
    $pre = Get-ReleaseJson $premanifest
    $studioReport = Get-ReleaseJson $studio
    Assert-ReleasePremanifestEvidence -Report $pre -Root $root -PremanifestPath $premanifest -Commit $Commit -TreeSha ((& git -C $root rev-parse 'HEAD^{tree}').Trim()) -PlaceSha256 (Get-FoodChainSha256 $build)
    if ((Get-ReleaseProperty $studioReport "status") -cne "PASS" -or (Get-ReleaseProperty $studioReport "rcSha") -cne $Commit) { throw "RELEASE_STUDIO_EVIDENCE_INVALID" }
    $tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    Assert-ReleaseNegativeReplay -Report (Get-ReleaseJson (Join-Path (Split-Path -Parent $premanifest) "premanifest-negative.json")) -Commit $Commit
    Assert-StudioCatalogEvidence -Report $studioReport -Commit $Commit -TreeSha $tree -PlaceSha256 (Get-FoodChainSha256 $build)
    $evidenceRecords = @(Get-ReleaseEvidenceHashRecords -Root $root -Paths @((Get-ReleasePremanifestEvidencePaths -Report $pre -PremanifestPath $premanifest) + (Get-ReleaseStudioEvidencePaths -Report $studioReport -StudioPath $studio -Root $root)))
    $domain = [ordered]@{
        schemaVersion = 1
        exclusions = @("release-manifest.json", "verifier-attestation", "F1", "F2", "F3", "F4")
        identity = [ordered]@{ rcSha=$Commit; treeSha=$tree; lane="task-23" }
        sourceHashes = @(Get-ReleaseTrackedHashes -Root $root)
        configSha256 = Get-FoodChainSha256 $configPath
        checklistSha256 = Get-FoodChainSha256 $checklistPath
        buildSha256 = Get-FoodChainSha256 $build
        evidence = [ordered]@{
            premanifest = [ordered]@{ path=$premanifest; sha256=Get-FoodChainSha256 $premanifest }
            studio = [ordered]@{ path=$studio; sha256=Get-FoodChainSha256 $studio }
            children = $evidenceRecords
        }
        release = $config
        humanChecklistStatus = "PendingExternal"
    }
    $manifestObject = [ordered]@{ schemaVersion=1; status="UNPUBLISHED_RELEASE_CANDIDATE"; rcSha=$Commit; treeSha=$tree; lane="task-23"; placeId=$null; placeVersion=$null; commerceEnabled=$false; external=$config.external; cloud=$config.cloud; humanChecklistStatus="PendingExternal"; hashDomain=$domain; generatedAt=[DateTimeOffset]::Now.ToString("o") }
    Assert-ReleaseManifestAcyclic $manifestObject
    Write-FoodChainJson -Value $manifestObject -Path $manifest -Depth 100
    $result = [ordered]@{ schemaVersion=1; status="PASS"; rcSha=$Commit; treeSha=$tree; lane="task-23"; manifest=$manifest; manifestSha256=Get-FoodChainSha256 $manifest; hashDomainExclusions=$domain.exclusions; capturedAt=[DateTimeOffset]::Now.ToString("o") }
} elseif ($Action -ceq "Freeze") {
    foreach ($pair in @(@("BuildPath",$BuildPath), @("ManifestPath",$ManifestPath), @("CandidatePath",$CandidatePath))) {
        if ([string]::IsNullOrWhiteSpace([string]$pair[1])) { throw "RELEASE_ARGUMENT_REQUIRED:$($pair[0])" }
    }
    $build = Assert-FoodChainDescendant -Root $root -Path $BuildPath -FailureName "RELEASE_BUILD_OUTSIDE_ROOT"
    $manifest = Assert-FoodChainDescendant -Root $root -Path $ManifestPath -FailureName "RELEASE_MANIFEST_OUTSIDE_ROOT"
    $candidate = Assert-FoodChainDescendant -Root $root -Path $CandidatePath -FailureName "RELEASE_CANDIDATE_OUTSIDE_ROOT"
    if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { throw "RELEASE_PREMANIFEST_FREEZE_REFUSED" }
    if (Test-Path -LiteralPath $candidate) { throw "RELEASE_CANDIDATE_ALREADY_EXISTS" }
    $manifestObject = Get-ReleaseJson $manifest
    if ($manifestObject.rcSha -cne $Commit) { throw "RELEASE_MANIFEST_STALE_SHA" }
    New-Item -ItemType Directory -Path $candidate | Out-Null
    $candidateBuild = Join-Path $candidate "food-chain.rbxlx"
    $candidateManifest = Join-Path $candidate "release-manifest.json"
    Copy-Item -LiteralPath $build -Destination $candidateBuild
    Copy-Item -LiteralPath $manifest -Destination $candidateManifest
    if ((Get-FoodChainSha256 $candidateBuild) -cne $manifestObject.hashDomain.buildSha256) { throw "RELEASE_FROZEN_BUILD_HASH_MISMATCH" }
    if ((Get-FoodChainSha256 $candidateManifest) -cne (Get-FoodChainSha256 $manifest)) { throw "RELEASE_FROZEN_MANIFEST_HASH_MISMATCH" }
    Set-ReleaseReadOnly $candidateBuild
    Set-ReleaseReadOnly $candidateManifest
    Set-ReleaseReadOnly $candidate -Directory
    $result = [ordered]@{ schemaVersion=1; status="PASS"; rcSha=$Commit; treeSha=$manifestObject.treeSha; lane="task-23"; candidate=$candidate; buildSha256=Get-FoodChainSha256 $candidateBuild; manifestSha256=Get-FoodChainSha256 $candidateManifest; readOnly=$true; capturedAt=[DateTimeOffset]::Now.ToString("o") }
}

if ($ReportPath) {
    $report = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "RELEASE_REPORT_OUTSIDE_ROOT"
    Write-FoodChainJson -Value $result -Path $report -Depth 100
}
$result | ConvertTo-Json -Depth 100
