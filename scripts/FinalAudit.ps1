[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("compliance", "quality", "scope", "studio")][string]$Mode,
    [Parameter(Mandatory)][string]$Commit,
    [string]$Plan,
    [string]$Manifest,
    [string]$SourceRoot,
    [string]$Metrics,
    [string]$StudioReport,
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
. (Join-Path $PSScriptRoot "Release.Common.ps1")
. (Join-Path $PSScriptRoot "ReleaseReplay.Tasks.ps1")

Assert-ReleaseSha $Commit

if ($Mode -ceq "compliance") {
    if (-not $Plan -or -not $Manifest) { throw "FINAL_COMPLIANCE_INPUT_REQUIRED" }
    $planText = Get-Content -LiteralPath $Plan -Raw
    $manifestValue = Get-ReleaseJson $Manifest
    if ((Get-ReleaseProperty $manifestValue "rcSha") -cne $Commit) { throw "FINAL_COMPLIANCE_MANIFEST_STALE_SHA" }
    $domain = Get-ReleaseProperty $manifestValue "hashDomain"
    $evidence = Get-ReleaseProperty $domain "evidence"
    $premanifestRecord = Get-ReleaseProperty $evidence "premanifest"
    $premanifestPath = [string](Get-ReleaseProperty $premanifestRecord "path")
    if ((Get-FoodChainSha256 $premanifestPath) -cne (Get-ReleaseProperty $premanifestRecord "sha256")) { throw "FINAL_COMPLIANCE_PREMANIFEST_HASH_MISMATCH" }
    $premanifest = Get-ReleaseJson $premanifestPath
    if ((Get-ReleaseProperty $premanifest "status") -cne "PASS" -or (Get-ReleaseProperty $premanifest "rcSha") -cne $Commit) { throw "FINAL_COMPLIANCE_PREMANIFEST_IDENTITY_INVALID" }
    $entries = @(Get-ReleaseProperty $premanifest "entries")
    $tasks = @($entries | ForEach-Object { [int](Get-ReleaseProperty $_ "task") })
    if ($entries.Count -ne 23 -or @($tasks | Select-Object -Unique).Count -ne 23 -or @(Compare-Object @($tasks | Sort-Object) @(1..23)).Count -ne 0) { throw "FINAL_COMPLIANCE_TASK_MAPPING_INVALID" }
    $children = @(Get-ReleaseProperty $evidence "children")
    $treeSha = [string](Get-ReleaseProperty $manifestValue "treeSha")
    $placeSha256 = [string](Get-ReleaseProperty $domain "buildSha256")
    $mapping = [System.Collections.Generic.List[object]]::new()
    foreach ($task in 1..23) {
        $section = [regex]::Match($planText, "(?ms)^- \[ \] $task\. .*?(?=^- \[ \] |^## Final verification wave)").Value
        $requirements = @([regex]::Matches($section, '(?m)^  (What to do|Must NOT do|Acceptance criteria \(agent-executable\)): (.+)$') | ForEach-Object { [ordered]@{kind=$_.Groups[1].Value;text=$_.Groups[2].Value} })
        if ($requirements.Count -ne 3) { throw "FINAL_COMPLIANCE_PLAN_CONTRACT_MISSING:$task" }
        $entry = @($entries | Where-Object { [int](Get-ReleaseProperty $_ "task") -eq $task })
        if ($entry.Count -ne 1 -or (Get-ReleaseProperty $entry[0] "status") -cne "PASS") { throw "FINAL_COMPLIANCE_TASK_EVIDENCE_INVALID:$task" }
        foreach ($field in @("criterion","invocation","observable","artifact")) { if ([string]::IsNullOrWhiteSpace([string](Get-ReleaseProperty $entry[0] $field))) { throw "FINAL_COMPLIANCE_TASK_FIELD_INVALID:${task}:$field" } }
        $artifact = [IO.Path]::GetFullPath([string](Get-ReleaseProperty $entry[0] "artifact"))
        if (-not (Test-Path -LiteralPath $artifact -PathType Leaf)) { throw "FINAL_COMPLIANCE_TASK_ARTIFACT_MISSING:$task" }
        $child = @($children | Where-Object { [IO.Path]::GetFullPath([string](Get-ReleaseProperty $_ "path")) -ceq $artifact })
        if ($child.Count -ne 1 -or (Get-FoodChainSha256 $artifact) -cne (Get-ReleaseProperty $child[0] "sha256")) { throw "FINAL_COMPLIANCE_TASK_ARTIFACT_UNBOUND:$task" }
        try {
            $validated = Get-ValidatedReleaseReplayTaskEntry -Root (Get-FoodChainRoot) -Entry $entry[0] -Commit $Commit -TreeSha $treeSha -PlaceSha256 $placeSha256
        } catch {
            throw "FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:${task}:$($_.Exception.Message)"
        }
        foreach ($field in @("status","criterion","invocation","observable")) {
            if ([string](Get-ReleaseProperty $entry[0] $field) -cne [string](Get-ReleaseProperty $validated $field)) { throw "FINAL_COMPLIANCE_TASK_EVIDENCE_CONTRADICTORY:${task}:$field" }
        }
        $entryReferences = @((Get-ReleaseProperty $entry[0] "rawResultReferences")) | ConvertTo-Json -Depth 30 -Compress
        $validatedReferences = @((Get-ReleaseProperty $validated "rawResultReferences")) | ConvertTo-Json -Depth 30 -Compress
        if ($entryReferences -cne $validatedReferences) { throw "FINAL_COMPLIANCE_TASK_EVIDENCE_CONTRADICTORY:${task}:rawResultReferences" }
        $artifactSha256 = Get-FoodChainSha256 $artifact
        $boundRequirements = @($requirements | ForEach-Object {
            $clauseHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes([string]$_.text))).ToLowerInvariant()
            [ordered]@{kind=$_.kind;text=$_.text;planClauseSha256=$clauseHash;independentValidator="Get-ValidatedReleaseReplayTaskEntry";validatedCriterion=$validated.criterion;validatedObservable=$validated.observable;artifact=$artifact;artifactSha256=$artifactSha256}
        })
        $mapping.Add([ordered]@{task=$task;requirements=$boundRequirements;criterion=$validated.criterion;invocation=$validated.invocation;observable=$validated.observable;artifact=$artifact;artifactSha256=$artifactSha256})
    }
    $result = [ordered]@{schemaVersion=1;status="PASS";rcSha=$Commit;mode=$Mode;mappedTaskCount=23;requirementCount=69;mapping=@($mapping)}
} elseif ($Mode -ceq "quality") {
    if (-not $SourceRoot -or -not $Metrics) { throw "FINAL_QUALITY_INPUT_REQUIRED" }
    $metricSource = Get-Content -LiteralPath (Join-Path $SourceRoot "tests/security/AdversarialSuite.luau") -Raw
    $configured = [ordered]@{}
    foreach ($match in [regex]::Matches($metricSource, '(?s)\{\s*name\s*=\s*"([^"]+)"\s*,\s*statistic\s*=\s*"([^"]+)"\s*,\s*unit\s*=\s*"([^"]+)"\s*,\s*threshold\s*=\s*([0-9.]+)\s*,?\s*\}')) {
        $configured[$match.Groups[1].Value] = [double]$match.Groups[4].Value
    }
    if ($configured.Count -ne 12) { throw "FINAL_QUALITY_METRIC_CONFIG_INVALID:$($configured.Count)" }
    $report = Get-ReleaseJson $Metrics
    $observed = @(Get-ReleaseProperty $report "metrics")
    if ($observed.Count -ne $configured.Count) { throw "FINAL_QUALITY_METRIC_COUNT_INVALID:$($observed.Count)" }
    foreach ($name in $configured.Keys) {
        $entry = @($observed | Where-Object { (Get-ReleaseProperty $_ "name") -ceq $name })
        if ($entry.Count -ne 1) { throw "FINAL_QUALITY_METRIC_MISSING:$name" }
        $limit = [double]$configured[$name]
        if ([double](Get-ReleaseProperty $entry[0] "threshold") -ne $limit) { throw "FINAL_QUALITY_THRESHOLD_STALE:$name" }
        $value = [double](Get-ReleaseProperty $entry[0] "value")
        if ([double]::IsNaN($value) -or [double]::IsInfinity($value)) { throw "FINAL_QUALITY_METRIC_NON_FINITE:$name" }
        if ($value -gt $limit) { throw "FINAL_QUALITY_BUDGET_EXCEEDED:${name}:value=${value}:threshold=$limit" }
    }
    $result = [ordered]@{schemaVersion=1;status="PASS";rcSha=$Commit;mode=$Mode;metricCount=$configured.Count;metrics=$observed}
} elseif ($Mode -ceq "scope") {
    if (-not $Plan -or -not $Manifest -or -not $SourceRoot) { throw "FINAL_SCOPE_INPUT_REQUIRED" }
    $manifestValue = Get-ReleaseJson $Manifest
    if ((Get-ReleaseProperty $manifestValue "rcSha") -cne $Commit) { throw "FINAL_SCOPE_MANIFEST_STALE_SHA" }
    $release = Get-ReleaseProperty (Get-ReleaseProperty $manifestValue "hashDomain") "release"
    Assert-DisabledReleaseConfig $release
    Assert-ReleaseChecklist (Get-ReleaseJson (Join-Path $SourceRoot "config/user-qa-checklist.json"))
    $planText = Get-Content -LiteralPath $Plan -Raw
    foreach ($required in @("indirectly improve the carried Phase 2 build", "no paid direct combat power", "Do not publish production", "copied assets")) {
        if (-not $planText.Contains($required, [StringComparison]::OrdinalIgnoreCase)) { throw "FINAL_SCOPE_PLAN_REQUIREMENT_MISSING:$required" }
    }
    $externalIds = Get-Content -LiteralPath (Join-Path $SourceRoot "src/ReplicatedStorage/Shared/Config/ExternalIds.luau") -Raw
    if (@([regex]::Matches($externalIds, 'ExternalProductId\s*=\s*nil')).Count -ne 1 -or @([regex]::Matches($externalIds, 'disabled\("[^"]+"\)')).Count -ne 4) { throw "FINAL_SCOPE_EXTERNAL_IDS_ENABLED" }
    $gadgets = Get-Content -LiteralPath (Join-Path $SourceRoot "src/ReplicatedStorage/Shared/Config/Gadgets.luau") -Raw
    if (-not $gadgets.Contains('entry("PushPlate", 45, 3600, { armTicks = 60, pushDistance = 8, damage = 0 })')) { throw "FINAL_SCOPE_PHASE1_DAMAGE_CONTRACT_INVALID" }
    $assets = Get-ReleaseJson (Join-Path $SourceRoot "assets/manifest.json")
    if ([bool](Get-ReleaseProperty (Get-ReleaseProperty $assets "policy") "externalAssetsAllowed") -or [bool](Get-ReleaseProperty (Get-ReleaseProperty $assets "policy") "marketplaceModelsAllowed")) { throw "FINAL_SCOPE_COPIED_ASSET_POLICY_INVALID" }
    foreach ($asset in @(Get-ReleaseProperty $assets "assets")) {
        if ([string]::IsNullOrWhiteSpace([string](Get-ReleaseProperty $asset "source")) -or [string]::IsNullOrWhiteSpace([string](Get-ReleaseProperty $asset "license")) -or $null -ne (Get-ReleaseProperty $asset "assetId")) { throw "FINAL_SCOPE_ASSET_ATTRIBUTION_INVALID" }
    }
    $scopeText = (@(Get-ChildItem -LiteralPath (Join-Path $SourceRoot "src") -Recurse -File) + @(Get-ChildItem -LiteralPath (Join-Path $SourceRoot "config") -Recurse -File) | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
    foreach ($forbidden in @("PaidPhase2DamageSku", '"directPhase2Power":true', '"randomMonetization":true', '"unapprovedPublication":true')) {
        if (($scopeText -replace '\s','').Contains(($forbidden -replace '\s',''))) { throw "FINAL_SCOPE_FORBIDDEN_CONTRACT:$forbidden" }
    }
    $result = [ordered]@{schemaVersion=1;status="PASS";rcSha=$Commit;mode=$Mode;phase1IndirectAdvantage="bounded-earned-disclosed-counterable";directPhase2Power=$false;randomMonetization=$false;copiedAssets=$false;unapprovedAction=$false}
} else {
    if (-not $StudioReport) { throw "FINAL_STUDIO_REPORT_REQUIRED" }
    $report = Get-ReleaseJson $StudioReport
    if ((Get-ReleaseProperty $report "producer") -cne "scripts/run-studio-multiplayer.ps1" -or -not [bool](Get-ReleaseProperty $report "studioProduced")) { throw "FINAL_STUDIO_PROVENANCE_INVALID" }
    $tree = (& git -C (Get-FoodChainRoot) rev-parse 'HEAD^{tree}').Trim()
    $placeHash = [string](Get-ReleaseProperty $report "placeSha256")
    Assert-StudioCatalogEvidence -Report $report -Commit $Commit -TreeSha $tree -PlaceSha256 $placeHash
    $paths = @(Get-ReleaseStudioEvidencePaths -Report $report -StudioPath $StudioReport -Root (Split-Path -Parent $StudioReport))
    if ($paths.Count -ne 11) { throw "FINAL_STUDIO_PROVENANCE_CHILD_COUNT_INVALID:$($paths.Count)" }
    foreach ($witness in @(Get-ReleaseProperty $report "runtimeWitnesses")) {
        $device = Get-ReleaseProperty $witness "deviceProfile"
        $network = Get-ReleaseProperty $witness "networkProfile"
        if ((Get-ReleaseProperty $device "source") -cne "StudioDeviceSimulatorService" -or -not [bool](Get-ReleaseProperty $device "readbackMatched")) { throw "FINAL_STUDIO_DEVICE_PROFILE_NOT_OBSERVED" }
        if ((Get-ReleaseProperty $network "source") -cne "StudioNetworkSettings" -or -not [bool](Get-ReleaseProperty $network "readbackMatched")) { throw "FINAL_STUDIO_NETWORK_PROFILE_NOT_OBSERVED" }
    }
    $result = [ordered]@{schemaVersion=1;status="PASS";rcSha=$Commit;mode=$Mode;runtimeWitnessCount=8;evidenceChildren=$paths}
}

if ($ReportPath) { Write-FoodChainJson $result $ReportPath 100 }
$result | ConvertTo-Json -Depth 100
