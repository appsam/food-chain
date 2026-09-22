[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("compliance", "quality", "scope", "studio")][string]$Mode,
    [Parameter(Mandatory)][string]$Commit,
    [string]$Plan,
    [string]$Manifest,
    [string]$SourceRoot,
    [string]$Metrics,
    [switch]$ValidatorFixture,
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
        $section = [regex]::Match($planText, "(?ms)^- \[[ xX]\] $task\. .*?(?=^- \[[ xX]\] |^## Final verification wave)").Value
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
            $validated = Get-ValidatedReleaseReplayTaskEntry -Root (Get-FoodChainRoot) -Entry $entry[0] -Commit $Commit -TreeSha $treeSha -PlaceSha256 $placeSha256 -EvidenceChildren $children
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
        $configured[$match.Groups[1].Value] = [ordered]@{statistic=$match.Groups[2].Value;unit=$match.Groups[3].Value;threshold=[double]$match.Groups[4].Value}
    }
    if ($configured.Count -ne 12) { throw "FINAL_QUALITY_METRIC_CONFIG_INVALID:$($configured.Count)" }

    $metricCases = [System.Collections.Generic.List[object]]::new()
    if ($ValidatorFixture) {
        $fixture = Get-ReleaseJson $Metrics
        if ((Get-ReleaseProperty $fixture "fixturePurpose") -cne "validator-only; never candidate QA") { throw "FINAL_QUALITY_VALIDATOR_FIXTURE_LABEL_REQUIRED" }
        $metricCases.Add([ordered]@{coordinate="validator-only";report=$fixture})
    } else {
        if (-not $Manifest) { throw "FINAL_QUALITY_MANIFEST_REQUIRED" }
        $manifestValue = Get-ReleaseJson $Manifest
        $domain = Get-ReleaseProperty $manifestValue "hashDomain"
        $identity = Get-ReleaseProperty $domain "identity"
        $treeSha = (& git -C $SourceRoot rev-parse 'HEAD^{tree}').Trim()
        $headSha = (& git -C $SourceRoot rev-parse HEAD).Trim()
        $placeSha256 = [string](Get-ReleaseProperty $domain "buildSha256")
        if ($headSha -cne $Commit -or (Get-ReleaseProperty $identity "rcSha") -cne $Commit -or (Get-ReleaseProperty $identity "treeSha") -cne $treeSha) { throw "FINAL_QUALITY_SOURCE_IDENTITY_STALE" }
        $studioRecord = Get-ReleaseProperty (Get-ReleaseProperty $domain "evidence") "studio"
        $studioPath = [IO.Path]::GetFullPath([string](Get-ReleaseProperty $studioRecord "path"))
        if ($studioPath -cne [IO.Path]::GetFullPath($Metrics) -or (Get-FoodChainSha256 $studioPath) -cne (Get-ReleaseProperty $studioRecord "sha256")) { throw "FINAL_QUALITY_STUDIO_HASH_MISMATCH" }
        $studio = Get-ReleaseJson $studioPath
        try { $producerPaths = @(Get-ValidatedStudioProducedEvidencePaths -Report $studio -StudioPath $studioPath -Commit $Commit -TreeSha $treeSha -PlaceSha256 $placeSha256) } catch { throw "FINAL_QUALITY_STUDIO_PROVENANCE_INVALID:$($_.Exception.Message)" }
        $children = @(Get-ReleaseProperty (Get-ReleaseProperty $domain "evidence") "children")
        foreach ($path in $producerPaths) {
            $absolute = [IO.Path]::GetFullPath($path)
            $record = @($children | Where-Object { [IO.Path]::GetFullPath([string](Get-ReleaseProperty $_ "path")) -ceq $absolute })
            if ($record.Count -ne 1 -or (Get-FoodChainSha256 $absolute) -cne (Get-ReleaseProperty $record[0] "sha256")) { throw "FINAL_QUALITY_STUDIO_CHILD_HASH_MISMATCH:$absolute" }
        }
        foreach ($witness in @(Get-ReleaseProperty $studio "runtimeWitnesses")) {
            $coordinate = "$(Get-ReleaseProperty $witness 'device')/$(Get-ReleaseProperty $witness 'latencyMs')"
            $rows = @(Get-ReleaseProperty (Get-ReleaseProperty $witness "result") "results")
            $match = @($rows | Where-Object { (Get-ReleaseProperty $_ "suite") -ceq "adversarial" -and (Get-ReleaseProperty $_ "test") -ceq "production-coupled-twelve-principal-load" -and (Get-ReleaseProperty $_ "class") -ceq "happy" -and (Get-ReleaseProperty $_ "status") -ceq "PASS" })
            if ($match.Count -ne 1) { throw "FINAL_QUALITY_RUNTIME_CASE_MISSING:$coordinate" }
            $metricCases.Add([ordered]@{coordinate=$coordinate;report=(Get-ReleaseProperty $match[0] "observable")})
        }
        if ($metricCases.Count -ne 8) { throw "FINAL_QUALITY_RUNTIME_CASE_COUNT_INVALID:$($metricCases.Count)" }
    }

    $validatedMetrics = [System.Collections.Generic.List[object]]::new()
    foreach ($case in $metricCases) {
        $report = $case.report
        $configuration = Get-ReleaseProperty $report "configuration"
        $workload = Get-ReleaseProperty $report "workload"
        if ((Get-ReleaseProperty $report "status") -cne "PASS" -or -not [string]::IsNullOrEmpty([string](Get-ReleaseProperty $report "injection")) -or
            [int](Get-ReleaseProperty $configuration "players") -ne 12 -or [int](Get-ReleaseProperty $configuration "warmupSeconds") -ne 60 -or [int](Get-ReleaseProperty $configuration "minutes") -ne 30 -or
            @((Get-ReleaseProperty $configuration "latencyMs")) -join ',' -cne "50,150" -or [int](Get-ReleaseProperty $workload "postWarmupSeconds") -ne 1800 -or
            @((Get-ReleaseProperty $report "failures")).Count -ne 0) { throw "FINAL_QUALITY_RUNTIME_SHAPE_INVALID:$($case.coordinate)" }
        $observed = @(Get-ReleaseProperty $report "metrics")
        if ($observed.Count -ne $configured.Count) { throw "FINAL_QUALITY_METRIC_COUNT_INVALID:$($case.coordinate):$($observed.Count)" }
        foreach ($name in $configured.Keys) {
            $entry = @($observed | Where-Object { (Get-ReleaseProperty $_ "name") -ceq $name })
            if ($entry.Count -ne 1) { throw "FINAL_QUALITY_METRIC_MISSING:$($case.coordinate):$name" }
            $definition = $configured[$name]
            $metric = $entry[0]
            $limit = [double]$definition.threshold
            if ((Get-ReleaseProperty $metric "statistic") -cne $definition.statistic -or (Get-ReleaseProperty $metric "unit") -cne $definition.unit -or [double](Get-ReleaseProperty $metric "threshold") -ne $limit) { throw "FINAL_QUALITY_METRIC_CONTRACT_STALE:$($case.coordinate):$name" }
            $samples = @(Get-ReleaseProperty $metric "raw")
            $minimum = [int](Get-ReleaseProperty $metric "minimumSamples")
            if ($minimum -lt 1000 -or $samples.Count -lt $minimum -or $samples.Count -ne [int](Get-ReleaseProperty $workload "postWarmupSeconds") -or [int](Get-ReleaseProperty $metric "samples") -ne $samples.Count) { throw "FINAL_QUALITY_SAMPLE_COUNT_INVALID:$($case.coordinate):${name}:actual=$($samples.Count):minimum=$minimum" }
            $numeric = [System.Collections.Generic.List[double]]::new()
            foreach ($sample in $samples) {
                if ($sample -is [string] -or $sample -is [bool] -or $null -eq $sample) { throw "FINAL_QUALITY_METRIC_NON_FINITE:$($case.coordinate):$name" }
                $number = [double]$sample
                if ([double]::IsNaN($number) -or [double]::IsInfinity($number)) { throw "FINAL_QUALITY_METRIC_NON_FINITE:$($case.coordinate):$name" }
                $numeric.Add($number)
            }
            $sorted = @($numeric | Sort-Object)
            $computed = if ($definition.statistic -ceq "max") {
                [double]($numeric | Measure-Object -Maximum).Maximum
            } else {
                $fraction = if ($definition.statistic -ceq "p99") { 0.99 } else { 0.95 }
                [double]$sorted[[Math]::Max(0, [Math]::Ceiling($sorted.Count * $fraction) - 1)]
            }
            $reported = Get-ReleaseProperty $metric "value"
            if ($reported -is [string] -or $reported -is [bool] -or $null -eq $reported) { throw "FINAL_QUALITY_METRIC_NON_FINITE:$($case.coordinate):$name" }
            $reportedNumber = [double]$reported
            if ([double]::IsNaN($reportedNumber) -or [double]::IsInfinity($reportedNumber)) { throw "FINAL_QUALITY_METRIC_NON_FINITE:$($case.coordinate):$name" }
            if ([Math]::Abs($computed - $reportedNumber) -gt 0.000001) { throw "FINAL_QUALITY_RAW_PARSED_MISMATCH:$($case.coordinate):${name}:reported=$reportedNumber`:recomputed=$computed" }
            if ($computed -gt $limit) { throw "FINAL_QUALITY_BUDGET_EXCEEDED:$($case.coordinate):${name}:value=${computed}:threshold=$limit" }
            if (-not [bool](Get-ReleaseProperty $metric "passed") -or $null -ne (Get-ReleaseProperty $metric "diagnostic")) { throw "FINAL_QUALITY_METRIC_VERDICT_INVALID:$($case.coordinate):$name" }
            $validatedMetrics.Add([ordered]@{coordinate=$case.coordinate;name=$name;statistic=$definition.statistic;unit=$definition.unit;threshold=$limit;recomputed=$computed;samples=$samples.Count})
        }
    }
    if ($ValidatorFixture) { throw "FINAL_QUALITY_VALIDATOR_FIXTURE_NON_GATING" }
    $result = [ordered]@{schemaVersion=2;status="PASS";rcSha=$Commit;mode=$Mode;runtimeCaseCount=$metricCases.Count;metricCount=$configured.Count;validatedMetricCount=$validatedMetrics.Count;metrics=@($validatedMetrics)}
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
    $tree = (& git -C (Get-FoodChainRoot) rev-parse 'HEAD^{tree}').Trim()
    $placeHash = [string](Get-ReleaseProperty $report "placeSha256")
    try { $paths = @(Get-ValidatedStudioProducedEvidencePaths -Report $report -StudioPath $StudioReport -Commit $Commit -TreeSha $tree -PlaceSha256 $placeHash) } catch { throw "FINAL_STUDIO_PROVENANCE_INVALID:$($_.Exception.Message)" }
    if ($paths.Count -ne 11) { throw "FINAL_STUDIO_PROVENANCE_CHILD_COUNT_INVALID:$($paths.Count)" }
    $result = [ordered]@{schemaVersion=1;status="PASS";rcSha=$Commit;mode=$Mode;runtimeWitnessCount=8;evidenceChildren=$paths}
}

if ($ReportPath) { Write-FoodChainJson $result $ReportPath 100 }
$result | ConvertTo-Json -Depth 100
