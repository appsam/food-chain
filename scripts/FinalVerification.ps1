[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("final-compliance", "final-quality", "final-studio", "final-scope")][string]$Suite,
    [Parameter(Mandatory)][string]$Commit,
    [string]$Plan,
    [string]$Manifest,
    [string]$Catalog,
    [string]$Players = "6,8",
    [string]$Devices = "desktop,gamepad,phone,tablet",
    [string]$Latency = "50,150",
    [Parameter(Mandatory)][string]$OutputDir,
    [ValidateRange(30, 900)][int]$TimeoutSeconds = 300
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
. (Join-Path $PSScriptRoot "Release.Common.ps1")

$lane = @{"final-compliance"="F1";"final-quality"="F2";"final-studio"="F3";"final-scope"="F4"}[$Suite]
$root = Get-FoodChainRoot
$context = Assert-FinalLaneContext -Lane $lane -OutputDir $OutputDir
$output = $context.output
$record = $context.record
Assert-ReleaseSha $Commit
Assert-FoodChainCleanHead -Root $root -Commit $Commit | Out-Null
if ((Get-ReleaseProperty $record "rcSha") -cne $Commit) { throw "FINAL_LANE_STALE_REGISTRY_SHA:$lane" }
$candidate = [IO.Path]::GetFullPath([string](Get-ReleaseProperty $record "candidate"))
$manifestPath = Join-Path $candidate "release-manifest.json"
if ($Manifest -and [IO.Path]::GetFullPath($Manifest) -cne [IO.Path]::GetFullPath($manifestPath)) { throw "FINAL_LANE_WRONG_MANIFEST:$lane" }
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$identity = Assert-FrozenCandidateIdentity -CandidatePath (Join-Path $candidate "food-chain.rbxlx") -Commit $Commit -TreeSha $tree
$beforeBuild = $identity.placeSha256
$beforeManifest = Get-FoodChainSha256 $manifestPath
if ($beforeManifest -cne [string](Get-ReleaseProperty $record "manifestSha256")) { throw "FINAL_LANE_REGISTRY_MANIFEST_HASH_MISMATCH:$lane" }
New-Item -ItemType Directory -Path $output -Force | Out-Null

function Get-Premanifest {
    $manifestObject = Get-ReleaseJson $manifestPath
    $entry = Get-ReleaseProperty (Get-ReleaseProperty (Get-ReleaseProperty $manifestObject "hashDomain") "evidence") "premanifest"
    $path = [string](Get-ReleaseProperty $entry "path")
    if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-FoodChainSha256 $path) -cne (Get-ReleaseProperty $entry "sha256")) { throw "FINAL_LANE_PREMANIFEST_STALE" }
    $report = Get-ReleaseJson $path
    if ((Get-ReleaseProperty $report "rcSha") -cne $Commit -or (Get-ReleaseProperty $report "status") -cne "PASS") { throw "FINAL_LANE_PREMANIFEST_IDENTITY_INVALID" }
    return $report
}

function Invoke-FinalAudit {
    param([Parameter(Mandatory)][string[]]$Arguments, [Parameter(Mandatory)][string]$Name)
    $invocation = @("-NoProfile", "-NonInteractive", "-File", (Join-Path $root "scripts/FinalAudit.ps1")) + $Arguments
    $process = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments $invocation -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
    return [ordered]@{name=$Name;invocation=($invocation -join ' ');exitCode=$process.exitCode;timedOut=$process.timedOut;stdout=$process.stdout;stderr=$process.stderr}
}

function Assert-FinalAuditPass {
    param([Parameter(Mandatory)]$Run)
    if ($Run.timedOut -or $Run.exitCode -ne 0) { throw "FINAL_AUDIT_FAILED:$($Run.name):exit=$($Run.exitCode):stdout=$($Run.stdout):stderr=$($Run.stderr)" }
}

function Assert-FinalAuditFailure {
    param([Parameter(Mandatory)]$Run, [Parameter(Mandatory)][string]$Expected)
    $observable = "$($Run.stdout)`n$($Run.stderr)"
    if ($Run.timedOut -or $Run.exitCode -eq 0 -or -not $observable.Contains($Expected)) { throw "FINAL_NEGATIVE_FIXTURE_NOT_REJECTED:$($Run.name):expected=$Expected:exit=$($Run.exitCode):output=$observable" }
}

if ($Suite -ceq "final-compliance") {
    if (-not $Plan) { throw "FINAL_COMPLIANCE_PLAN_REQUIRED" }
    $planPath = Assert-FoodChainDescendant -Root $root -Path $Plan -FailureName "FINAL_COMPLIANCE_PLAN_OUTSIDE_LANE"
    $auditReport = Join-Path $output "F1-plan-compliance-audit.json"
    $positive = Invoke-FinalAudit @("-Mode","compliance","-Commit",$Commit,"-Plan",$planPath,"-Manifest",$manifestPath,"-ReportPath",$auditReport) "compliance-positive"
    Assert-FinalAuditPass $positive
    $fixtureRoot = Join-Path $output "fixtures/F1-task16"
    New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
    $manifestFixture = Get-ReleaseJson $manifestPath | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $preRecord = Get-ReleaseProperty (Get-ReleaseProperty (Get-ReleaseProperty $manifestFixture "hashDomain") "evidence") "premanifest"
    $basePre = Get-ReleaseJson ([string](Get-ReleaseProperty $preRecord "path")) | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    function Invoke-TaskArtifactFixture {
        param([int]$Task, [string]$Artifact, [string]$Name)
        $fixturePre = $basePre | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
        @($fixturePre.entries | Where-Object { [int]$_.task -eq $Task })[0].artifact = $Artifact
        $fixturePrePath = Join-Path $fixtureRoot "premanifest-$Name.json"
        Write-FoodChainJson $fixturePre $fixturePrePath 100
        $fixtureManifest = Get-ReleaseJson $manifestPath | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
        $fixturePreRecord = Get-ReleaseProperty (Get-ReleaseProperty (Get-ReleaseProperty $fixtureManifest "hashDomain") "evidence") "premanifest"
        $fixturePreRecord.path = $fixturePrePath; $fixturePreRecord.sha256 = Get-FoodChainSha256 $fixturePrePath
        $fixtureManifest.hashDomain.evidence.children += [pscustomobject]@{path=$Artifact;sha256=Get-FoodChainSha256 $Artifact}
        $fixtureManifestPath = Join-Path $fixtureRoot "release-manifest-$Name.json"
        Write-FoodChainJson $fixtureManifest $fixtureManifestPath 100
        return Invoke-FinalAudit @("-Mode","compliance","-Commit",$Commit,"-Plan",$planPath,"-Manifest",$fixtureManifestPath) $Name
    }
    $pre = $basePre | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $pre.entries = @($pre.entries | Where-Object { [int]$_.task -ne 16 })
    $removedPre = Join-Path $fixtureRoot "premanifest-task16-removed.json"
    Write-FoodChainJson $pre $removedPre 100
    $preRecord.path = $removedPre; $preRecord.sha256 = Get-FoodChainSha256 $removedPre
    $removedManifest = Join-Path $fixtureRoot "release-manifest-task16-removed.json"
    Write-FoodChainJson $manifestFixture $removedManifest 100
    $removed = Invoke-FinalAudit @("-Mode","compliance","-Commit",$Commit,"-Plan",$planPath,"-Manifest",$removedManifest) "task16-removed"
    Assert-FinalAuditFailure $removed "FINAL_COMPLIANCE_TASK_MAPPING_INVALID"
    $pre.rcSha = "0" * 40
    $stalePre = Join-Path $fixtureRoot "premanifest-task16-stale.json"
    Write-FoodChainJson $pre $stalePre 100
    $preRecord.path = $stalePre; $preRecord.sha256 = Get-FoodChainSha256 $stalePre
    $staleManifest = Join-Path $fixtureRoot "release-manifest-task16-stale.json"
    Write-FoodChainJson $manifestFixture $staleManifest 100
    $stale = Invoke-FinalAudit @("-Mode","compliance","-Commit",$Commit,"-Plan",$planPath,"-Manifest",$staleManifest) "task16-stale"
    Assert-FinalAuditFailure $stale "FINAL_COMPLIANCE_PREMANIFEST_IDENTITY_INVALID"
    $selfReportArtifact = Join-Path $fixtureRoot "task-01-self-report.txt"
    [IO.File]::WriteAllText($selfReportArtifact, "task=1 status=PASS rcSha=$Commit", [Text.UTF8Encoding]::new($false))
    $selfReportPre = $basePre | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $selfReportPre.entries[0].artifact = $selfReportArtifact
    $selfReportPath = Join-Path $fixtureRoot "premanifest-self-report-only.json"
    Write-FoodChainJson $selfReportPre $selfReportPath 100
    $selfReportManifestValue = Get-ReleaseJson $manifestPath | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $selfReportRecord = Get-ReleaseProperty (Get-ReleaseProperty (Get-ReleaseProperty $selfReportManifestValue "hashDomain") "evidence") "premanifest"
    $selfReportRecord.path = $selfReportPath; $selfReportRecord.sha256 = Get-FoodChainSha256 $selfReportPath
    $selfReportManifestValue.hashDomain.evidence.children += [pscustomobject]@{path=$selfReportArtifact;sha256=Get-FoodChainSha256 $selfReportArtifact}
    $selfReportManifest = Join-Path $fixtureRoot "release-manifest-self-report-only.json"
    Write-FoodChainJson $selfReportManifestValue $selfReportManifest 100
    $selfReport = Invoke-FinalAudit @("-Mode","compliance","-Commit",$Commit,"-Plan",$planPath,"-Manifest",$selfReportManifest) "self-report-only"
    Assert-FinalAuditFailure $selfReport "FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:1"
    $buildSelfReportArtifact = Join-Path $fixtureRoot "task-02-self-report.json"
    Write-FoodChainJson ([ordered]@{status="PASS";outputSha256=$beforeBuild;topology=[ordered]@{status="PASS"}}) $buildSelfReportArtifact 20
    $buildSelfReport = Invoke-TaskArtifactFixture 2 $buildSelfReportArtifact "task02-self-report-only"
    Assert-FinalAuditFailure $buildSelfReport "FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:2:RELEASE_REPLAY_BUILD_PROVENANCE_INVALID"
    $studioSource = [string](@($basePre.entries | Where-Object { [int]$_.task -eq 3 })[0].artifact)
    $studioSelfReportValue = Get-ReleaseJson $studioSource | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $studioSelfReportValue.PSObject.Properties.Remove("producer")
    $studioSelfReportValue.PSObject.Properties.Remove("studioProduced")
    $studioSelfReportArtifact = Join-Path $fixtureRoot "task-03-self-report.json"
    Write-FoodChainJson $studioSelfReportValue $studioSelfReportArtifact 100
    $studioSelfReport = Invoke-TaskArtifactFixture 3 $studioSelfReportArtifact "task03-self-report-only"
    Assert-FinalAuditFailure $studioSelfReport "FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:3:RELEASE_STUDIO_PROVENANCE_INVALID"
    $externalSelfReportArtifact = Join-Path $fixtureRoot "task-20-self-report.json"
    $externalSelfReportValue = [ordered]@{status="PASS";activePairs=45;utilitiesPerPair=5;gadgets=4;seedsPerGadget=10000;failureDiagnostics=3}
    Write-FoodChainJson ([ordered]@{schemaVersion=1;task=20;rcSha=$Commit;treeSha=$tree;workingDirectory=$root;command=(Get-FoodChainPowerShellPath);arguments=@();exitCode=0;timedOut=$false;stdout=($externalSelfReportValue|ConvertTo-Json -Compress);stderr=""}) $externalSelfReportArtifact 30
    $externalSelfReport = Invoke-TaskArtifactFixture 20 $externalSelfReportArtifact "task20-self-report-only"
    Assert-FinalAuditFailure $externalSelfReport "FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:20:RELEASE_REPLAY_PROCESS_ENVELOPE_INVALID:20"
    $producerOnlyValue = Get-ReleaseJson $studioSource | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $producerOnlyValue.evidenceChildren = @()
    $producerOnlyArtifact = Join-Path $fixtureRoot "task-22-producer-only.json"
    Write-FoodChainJson $producerOnlyValue $producerOnlyArtifact 100
    $producerOnly = Invoke-TaskArtifactFixture 22 $producerOnlyArtifact "task22-producer-only"
    Assert-FinalAuditFailure $producerOnly "FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:22:RELEASE_STUDIO_EVIDENCE_CHILD_COUNT_INVALID:0"
    $contradictoryStudioValue = Get-ReleaseJson $studioSource | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $contradictoryStudioValue.rawCatalog.failed = 1
    $contradictoryStudioArtifact = Join-Path $fixtureRoot "task-12-contradictory.json"
    Write-FoodChainJson $contradictoryStudioValue $contradictoryStudioArtifact 100
    $contradictoryStudio = Invoke-TaskArtifactFixture 12 $contradictoryStudioArtifact "task12-contradictory"
    Assert-FinalAuditFailure $contradictoryStudio "FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:12:RELEASE_STUDIO_CATALOG_RAW_FAILED"
    $contradictoryPre = $basePre | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $contradictoryPre.entries[0].observable = "contradicts independently validated artifact"
    $contradictoryPath = Join-Path $fixtureRoot "premanifest-contradictory.json"
    Write-FoodChainJson $contradictoryPre $contradictoryPath 100
    $contradictoryManifestValue = Get-ReleaseJson $manifestPath | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $contradictoryRecord = Get-ReleaseProperty (Get-ReleaseProperty (Get-ReleaseProperty $contradictoryManifestValue "hashDomain") "evidence") "premanifest"
    $contradictoryRecord.path = $contradictoryPath; $contradictoryRecord.sha256 = Get-FoodChainSha256 $contradictoryPath
    $contradictoryManifest = Join-Path $fixtureRoot "release-manifest-contradictory.json"
    Write-FoodChainJson $contradictoryManifestValue $contradictoryManifest 100
    $contradictory = Invoke-FinalAudit @("-Mode","compliance","-Commit",$Commit,"-Plan",$planPath,"-Manifest",$contradictoryManifest) "contradictory-entry"
    Assert-FinalAuditFailure $contradictory "FINAL_COMPLIANCE_TASK_EVIDENCE_CONTRADICTORY:1:observable"
    $failure = Join-Path $output "F1-plan-compliance-failure.txt"
    [IO.File]::WriteAllText($failure, "rcSha=$Commit`n" + ([ordered]@{status="EXPECTED_FAILURE";runs=@($removed,$stale,$selfReport,$buildSelfReport,$studioSelfReport,$externalSelfReport,$producerOnly,$contradictoryStudio,$contradictory)} | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
    $audit = Get-ReleaseJson $auditReport
    $result = [ordered]@{schemaVersion=1;status="PASS";decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lane=$lane;plan=$planPath;planSha256=Get-FoodChainSha256 $planPath;manifest=$manifestPath;manifestSha256=$beforeManifest;mappedTaskCount=$audit.mappedTaskCount;requirementCount=$audit.requirementCount;mapping=$audit.mapping;negativeFixture=$failure;capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $result (Join-Path $output "F1-plan-compliance.json") 60
} elseif ($Suite -ceq "final-quality") {
    $checkReport = Join-Path $output "F2-check.json"
    $toolLink = Join-Path $root ".tools"
    $createdToolLink = $false
    if (-not (Test-Path -LiteralPath $toolLink)) {
        $originalRoot = (& git -C ([string](Get-ReleaseProperty $context.registry "originalCandidate")) rev-parse --show-toplevel 2>&1 | Out-String).Trim()
        $originalTools = Join-Path $originalRoot ".tools"
        if (-not (Test-Path -LiteralPath $originalTools -PathType Container)) { throw "FINAL_QUALITY_TOOLS_MISSING:$originalTools" }
        New-Item -ItemType $(if ($IsWindows) { "Junction" } else { "SymbolicLink" }) -Path $toolLink -Target $originalTools | Out-Null
        $createdToolLink = $true
    }
    try {
        $check = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments @("-NoProfile","-NonInteractive","-File",(Join-Path $root "scripts/check.ps1")) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
    } finally {
        if ($createdToolLink -and (Test-Path -LiteralPath $toolLink)) { Remove-Item -LiteralPath $toolLink -Force }
    }
    if ($check.timedOut -or $check.exitCode -ne 0) { throw "FINAL_QUALITY_CHECK_FAILED:exit=$($check.exitCode):timeout=$($check.timedOut):stdout=$($check.stdout):stderr=$($check.stderr)" }
    try { $checkValue = $check.stdout | ConvertFrom-Json -Depth 40 } catch { throw "FINAL_QUALITY_CHECK_OUTPUT_MALFORMED:$($_.Exception.Message)" }
    if ((Get-ReleaseProperty $checkValue "status") -cne "PASS" -or @((Get-ReleaseProperty $checkValue "checks") | Where-Object { (Get-ReleaseProperty $_ "name") -ceq "KnownDiagnostic" -or -not [bool](Get-ReleaseProperty $_ "passed") }).Count -gt 0) { throw "FINAL_QUALITY_DIAGNOSTIC_REJECTED" }
    Write-FoodChainJson $checkValue $checkReport 30
    $testRuns = [System.Collections.Generic.List[object]]::new()
    $localTestRoot = Join-Path $root ".tmp/final-quality-tests"
    if (Test-Path -LiteralPath $localTestRoot) { throw "FINAL_QUALITY_LOCAL_TEST_ROOT_EXISTS:$localTestRoot" }
    New-Item -ItemType Directory -Path $localTestRoot | Out-Null
    $testSpecs = @(
        [ordered]@{name="catalog-validator";script="tests/Test-Todo23CatalogGuard.ps1";args=@("-ReportPath",(Join-Path $localTestRoot "catalog-validator.json"))},
        [ordered]@{name="integration-contract";script="tests/Test-Todo23Integration.ps1";args=@("-ReportPath",(Join-Path $localTestRoot "integration-contract.json"))},
        [ordered]@{name="release-security";script="tests/Test-Todo23Release.ps1";args=@("-ReportPath",(Join-Path $localTestRoot "release-security.json"))},
        [ordered]@{name="receipt-persistence-replay";script="tests/Test-Todo23Replay.ps1";args=@("-ReportPath",(Join-Path $localTestRoot "replay.json"))},
        [ordered]@{name="balance";script="tests/Test-Todo20Balance.ps1";args=@()},
        [ordered]@{name="adversarial-thresholds";script="tests/Test-Todo21Adversarial.ps1";args=@("-EvidenceDir",(Join-Path $localTestRoot "adversarial"))}
    )
    foreach ($spec in $testSpecs) {
        $run = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments (@("-NoProfile","-NonInteractive","-File",(Join-Path $root $spec.script)) + $spec.args) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
        $testRuns.Add([ordered]@{name=$spec.name;script=$spec.script;exitCode=$run.exitCode;timedOut=$run.timedOut;stdout=$run.stdout;stderr=$run.stderr})
        if ($run.timedOut -or $run.exitCode -ne 0) { throw "FINAL_QUALITY_PROJECT_TEST_FAILED:$($spec.name):exit=$($run.exitCode):stdout=$($run.stdout):stderr=$($run.stderr)" }
    }
    $projectTestEvidence = Join-Path $output "F2-project-tests"
    Copy-Item -LiteralPath $localTestRoot -Destination $projectTestEvidence -Recurse
    Remove-Item -LiteralPath $localTestRoot -Recurse -Force
    $metricSource = Get-Content -LiteralPath (Join-Path $root "tests/security/AdversarialSuite.luau") -Raw
    $limits = [ordered]@{}
    foreach ($match in [regex]::Matches($metricSource, '(?s)\{\s*name\s*=\s*"([^"]+)"\s*,\s*statistic\s*=\s*"([^"]+)"\s*,\s*unit\s*=\s*"([^"]+)"\s*,\s*threshold\s*=\s*([0-9.]+)\s*,?\s*\}')) { $limits[$match.Groups[1].Value] = [double]$match.Groups[4].Value }
    if ($limits.Count -ne 12) { throw "FINAL_QUALITY_METRIC_CONFIG_INVALID:$($limits.Count)" }
    $metricFixtureRoot = Join-Path $output "fixtures/F2-thresholds"
    New-Item -ItemType Directory -Path $metricFixtureRoot -Force | Out-Null
    $manifestValue = Get-ReleaseJson $manifestPath
    $studioRecord = Get-ReleaseProperty (Get-ReleaseProperty (Get-ReleaseProperty $manifestValue "hashDomain") "evidence") "studio"
    $studioEvidence = [string](Get-ReleaseProperty $studioRecord "path")
    $qualityAudit = Join-Path $output "F2-threshold-audit.json"
    $qualityPass = Invoke-FinalAudit @("-Mode","quality","-Commit",$Commit,"-SourceRoot",$root,"-Metrics",$studioEvidence,"-Manifest",$manifestPath,"-ReportPath",$qualityAudit) "quality-bound-studio-runtime"
    Assert-FinalAuditPass $qualityPass
    $budgetFixtures = [System.Collections.Generic.List[object]]::new()
    foreach ($name in $limits.Keys) {
        $fixtureMetrics = @($limits.Keys | ForEach-Object {
            $value = [double]$limits[$_]
            if ($_ -ceq $name) { $value += 1 }
            [ordered]@{name=$_;statistic=$(if ($_ -like "*_p99") { "p99" } elseif ($_ -in @("fixed_step_backlog","lua_memory_growth","total_memory_growth","instance_cleanup","combined_burst")) { "max" } else { "p95" });unit=$(if ($_ -in @("server_frame_p95","server_frame_p99","ack_50_p95","ack_150_p95","convergence_150_p99")){"ms"}elseif($_ -ceq "fixed_step_backlog"){"ticks"}elseif($_ -in @("lua_memory_growth","total_memory_growth")){"MiB"}elseif($_ -ceq "instance_cleanup"){"percent_over_warm_baseline_at_10s"}else{"KiB/s/player"});threshold=[double]$limits[$_];value=$value;samples=1800;minimumSamples=1000;passed=$true;diagnostic=$null;raw=@(1..1800|ForEach-Object{$value})}
        })
        $fixturePath = Join-Path $metricFixtureRoot "$name-over.json"
        Write-FoodChainJson ([ordered]@{fixturePurpose="validator-only; never candidate QA";status="PASS";injection="";configuration=[ordered]@{players=12;warmupSeconds=60;minutes=30;latencyMs=@(50,150)};workload=[ordered]@{postWarmupSeconds=1800};metrics=$fixtureMetrics;failures=@()}) $fixturePath 100
        $fixtureRun = Invoke-FinalAudit @("-Mode","quality","-Commit",$Commit,"-SourceRoot",$root,"-Metrics",$fixturePath,"-ValidatorFixture") "threshold-$name"
        Assert-FinalAuditFailure $fixtureRun "FINAL_QUALITY_BUDGET_EXCEEDED:validator-only:$name"
        $budgetFixtures.Add([ordered]@{metric=$name;limit=$limits[$name];fixture=$fixturePath;validatorExit=$fixtureRun.exitCode;observable=("$($fixtureRun.stdout)`n$($fixtureRun.stderr)").Trim()})
    }
    $failure = Join-Path $output "F2-code-quality-failure.txt"
    [IO.File]::WriteAllText($failure, "rcSha=$Commit`n" + ([ordered]@{status="EXPECTED_FAILURE";fixtures=@($budgetFixtures)} | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
    $detail = Join-Path $output "F2-code-quality.json"
    $result = [ordered]@{schemaVersion=2;status="PASS";decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lane=$lane;candidateRebuilt=$false;buildSha256=$beforeBuild;manifestSha256=$beforeManifest;checkReport=$checkReport;projectChecks=@($testRuns);projectTestEvidence=$projectTestEvidence;coverage=@("quality","security","receipts","persistence","balance","release","catalog");realPerformanceEvidence=$studioEvidence;thresholdValidator=$qualityAudit;thresholdFailureFixtures=@($budgetFixtures);negativeFixture=$failure;capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $result $detail 30
    Compress-Archive -LiteralPath @($detail,$checkReport,$failure) -DestinationPath (Join-Path $output "F2-code-quality.zip") -CompressionLevel Optimal
} elseif ($Suite -ceq "final-studio") {
    if ($Catalog -cne "full" -or $Players -cne "6,8" -or $Devices -cne "desktop,gamepad,phone,tablet" -or $Latency -cne "50,150") { throw "FINAL_STUDIO_MATRIX_INVALID" }
    $runtimeOutput = Join-Path $output "runtime"
    & (Join-Path $root "scripts/run-studio-multiplayer.ps1") -Place (Join-Path $candidate "food-chain.rbxlx") -Commit $Commit -Lane F3 -Players @(6,8) -Devices @("desktop","gamepad","phone","tablet") -Latency @(50,150) -OutputDir $runtimeOutput
    if ($LASTEXITCODE -ne 0) { throw "FINAL_STUDIO_RUNTIME_FAILED" }
    $runtimeReport = Join-Path $runtimeOutput "studio-catalog.json"
    $studioAudit = Join-Path $output "F3-studio-audit.json"
    $studioPass = Invoke-FinalAudit @("-Mode","studio","-Commit",$Commit,"-StudioReport",$runtimeReport,"-ReportPath",$studioAudit) "studio-exact-sha-full-catalog"
    Assert-FinalAuditPass $studioPass
    $studio = Get-ReleaseJson $runtimeReport
    $missing = $studio | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $missing.runtimeWitnesses = @($missing.runtimeWitnesses | Select-Object -First 7)
    $missingPath = Join-Path $output "fixtures/F3-missing-coordinate.json"
    Write-FoodChainJson $missing $missingPath 100
    $missingRun = Invoke-FinalAudit @("-Mode","studio","-Commit",$Commit,"-StudioReport",$missingPath) "missing-runtime-coordinate"
    Assert-FinalAuditFailure $missingRun "RELEASE_STUDIO_CATALOG_RUNTIME_MATRIX_COUNT_INVALID:7"
    $failureText = Join-Path $output "F3-studio-manual-failure.txt"
    [IO.File]::WriteAllText($failureText, "rcSha=$Commit`n" + ([ordered]@{status="EXPECTED_FAILURE";run=$missingRun} | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
    $summary = Join-Path $output "F3-studio-manual.json"
    $result = [ordered]@{schemaVersion=1;status="PASS";decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lane=$lane;catalog="full";players=@(6,8);devices=@("desktop","gamepad","phone","tablet");latencyMs=@(50,150);runtimeWitnessCount=8;studioReport=$runtimeReport;candidateRebuilt=$false;capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $result $summary 30
    $studioChildren = @(Get-ReleaseStudioEvidencePaths -Report $studio -StudioPath $runtimeReport -Root $runtimeOutput)
    Compress-Archive -LiteralPath (@($summary,$studioAudit) + $studioChildren) -DestinationPath (Join-Path $output "F3-studio-manual.zip") -CompressionLevel Optimal
    Compress-Archive -LiteralPath $failureText -DestinationPath (Join-Path $output "F3-studio-manual-failure.zip") -CompressionLevel Optimal
} else {
    if (-not $Plan) { throw "FINAL_SCOPE_PLAN_REQUIRED" }
    $planPath = Assert-FoodChainDescendant -Root $root -Path $Plan -FailureName "FINAL_SCOPE_PLAN_OUTSIDE_LANE"
    $scopeAudit = Join-Path $output "F4-scope-audit.json"
    $scopePass = Invoke-FinalAudit @("-Mode","scope","-Commit",$Commit,"-Plan",$planPath,"-Manifest",$manifestPath,"-SourceRoot",$root,"-ReportPath",$scopeAudit) "scope-positive"
    Assert-FinalAuditPass $scopePass
    $fixtureRoot = Join-Path $output "fixtures/F4-paid-phase2"
    foreach ($directory in @("src","config","assets")) { Copy-Item -LiteralPath (Join-Path $root $directory) -Destination (Join-Path $fixtureRoot $directory) -Recurse -Force }
    $forbiddenPath = Join-Path $fixtureRoot "src/ReplicatedStorage/Shared/Config/PaidPhase2DamageSku.luau"
    [IO.File]::WriteAllText($forbiddenPath, 'return { PaidPhase2DamageSku = 1 }', [Text.UTF8Encoding]::new($false))
    $forbidden = Invoke-FinalAudit @("-Mode","scope","-Commit",$Commit,"-Plan",$planPath,"-Manifest",$manifestPath,"-SourceRoot",$fixtureRoot) "PaidPhase2DamageSku"
    Assert-FinalAuditFailure $forbidden "FINAL_SCOPE_FORBIDDEN_CONTRACT:PaidPhase2DamageSku"
    $failure = Join-Path $output "F4-scope-fidelity-failure.txt"
    [IO.File]::WriteAllText($failure, "rcSha=$Commit`n" + ([ordered]@{status="EXPECTED_FAILURE";run=$forbidden} | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
    $scope = Get-ReleaseJson $scopeAudit
    $result = [ordered]@{schemaVersion=1;status="PASS";decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lane=$lane;plan=$planPath;manifest=$manifestPath;commerceEnabled=$false;phase1IndirectAdvantage=$scope.phase1IndirectAdvantage;directPhase2Power=$scope.directPhase2Power;randomMonetization=$scope.randomMonetization;copiedAssets=$scope.copiedAssets;unapprovedAction=$scope.unapprovedAction;negativeFixture=$failure;capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $result (Join-Path $output "F4-scope-fidelity.json") 30
}

if ((Get-FoodChainSha256 (Join-Path $candidate "food-chain.rbxlx")) -cne $beforeBuild -or (Get-FoodChainSha256 $manifestPath) -cne $beforeManifest) { throw "FINAL_LANE_CANDIDATE_MUTATION_DETECTED:$lane" }
$result | ConvertTo-Json -Depth 60
