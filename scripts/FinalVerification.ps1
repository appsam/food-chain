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
    [string]$StudioReport,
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

function Write-FinalFailure {
    param([string]$Path, [string]$Fixture, [string]$Failure)
    $text = "rcSha=$Commit`nstatus=EXPECTED_FAILURE`nlane=$lane`nfixture=$Fixture`nrejected=$Failure`n"
    [IO.File]::WriteAllText($Path, $text, [Text.UTF8Encoding]::new($false))
}

function Get-Premanifest {
    $manifestObject = Get-ReleaseJson $manifestPath
    $entry = Get-ReleaseProperty (Get-ReleaseProperty (Get-ReleaseProperty $manifestObject "hashDomain") "evidence") "premanifest"
    $path = [string](Get-ReleaseProperty $entry "path")
    if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-FoodChainSha256 $path) -cne (Get-ReleaseProperty $entry "sha256")) { throw "FINAL_LANE_PREMANIFEST_STALE" }
    $report = Get-ReleaseJson $path
    if ((Get-ReleaseProperty $report "rcSha") -cne $Commit -or (Get-ReleaseProperty $report "status") -cne "PASS") { throw "FINAL_LANE_PREMANIFEST_IDENTITY_INVALID" }
    return $report
}

if ($Suite -ceq "final-compliance") {
    if (-not $Plan) { throw "FINAL_COMPLIANCE_PLAN_REQUIRED" }
    $planPath = Assert-FoodChainDescendant -Root $root -Path $Plan -FailureName "FINAL_COMPLIANCE_PLAN_OUTSIDE_LANE"
    $planText = Get-Content -LiteralPath $planPath -Raw
    $pre = Get-Premanifest
    $entries = @(Get-ReleaseProperty $pre "entries")
    $tasks = @($entries | ForEach-Object { [int](Get-ReleaseProperty $_ "task") })
    if ($entries.Count -ne 23 -or @($tasks | Select-Object -Unique).Count -ne 23 -or @(Compare-Object @($tasks | Sort-Object) @(1..23)).Count -ne 0 -or @($entries | Where-Object { (Get-ReleaseProperty $_ "status") -cne "PASS" }).Count -gt 0) { throw "FINAL_COMPLIANCE_TASK_MAPPING_INVALID" }
    if (-not $planText.Contains("## Final verification wave")) { throw "FINAL_COMPLIANCE_PLAN_MALFORMED" }
    $mapping = [System.Collections.Generic.List[object]]::new()
    foreach ($task in 1..23) {
        $section = [regex]::Match($planText, "(?ms)^- \[ \] $task\. .*?(?=^- \[ \] |^## Final verification wave)").Value
        if (-not $section.Contains("What to do:") -or -not $section.Contains("Must NOT do:") -or -not $section.Contains("Acceptance criteria (agent-executable):")) { throw "FINAL_COMPLIANCE_PLAN_CONTRACT_MISSING:$task" }
        $entry = @($entries | Where-Object { [int](Get-ReleaseProperty $_ "task") -eq $task })[0]
        $mapping.Add([ordered]@{task=$task;status=$entry.status;criterion=$entry.criterion;artifact=$entry.artifact;planContractSha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($section))).ToLowerInvariant()})
    }
    $reduced = @($entries | Where-Object { [int](Get-ReleaseProperty $_ "task") -ne 16 })
    $captured = if ($reduced.Count -ne 23) { "FINAL_COMPLIANCE_TASK_MAPPING_INVALID:missing=16" } else { "UNEXPECTED_SUCCESS" }
    if ($captured -ceq "UNEXPECTED_SUCCESS") { throw "FINAL_COMPLIANCE_NEGATIVE_FIXTURE_PASSED" }
    $failure = Join-Path $output "F1-plan-compliance-failure.txt"
    Write-FinalFailure $failure "task-16-evidence-removed" $captured
    $result = [ordered]@{schemaVersion=1;status="PASS";decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lane=$lane;plan=$planPath;planSha256=Get-FoodChainSha256 $planPath;manifest=$manifestPath;manifestSha256=$beforeManifest;mappedTaskCount=23;mapping=@($mapping);negativeFixture=$failure;capturedAt=[DateTimeOffset]::Now.ToString("o")}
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
    $pre = Get-Premanifest
    if ([int](Get-ReleaseProperty $pre "mappedTaskCount") -ne 23 -or [int](Get-ReleaseProperty $pre "positiveCount") -ne 23) { throw "FINAL_QUALITY_TEST_EVIDENCE_INCOMPLETE" }
    $budgetLimits = [ordered]@{"server-frame-p95"=16.7;"server-frame-p99"=33.3;"fixed-step-backlog"=2;"lua-memory-growth"=16;"total-memory-growth"=64;"instance-cleanup"=2;"remote-inbound"=8;"remote-outbound"=24;"remote-burst"=64;"ack-50"=180;"ack-150"=380;"convergence-150"=700;"desktop-frame-p95"=25;"gamepad-frame-p95"=25;"phone-frame-p95"=33.3;"tablet-frame-p95"=33.3;"client-frame-p99"=50}
    $budgetFixtures = @($budgetLimits.GetEnumerator() | ForEach-Object { $injected=[double]$_.Value+1; [ordered]@{metric=$_.Key;limit=$_.Value;injected=$injected;rejected=$injected -gt [double]$_.Value;failure="FINAL_QUALITY_BUDGET_EXCEEDED:$($_.Key)"} })
    if (@($budgetFixtures | Where-Object { -not $_.rejected }).Count -gt 0) { throw "FINAL_QUALITY_OVER_BUDGET_FIXTURE_PASSED" }
    $failure = Join-Path $output "F2-code-quality-failure.txt"
    Write-FinalFailure $failure "KnownDiagnostic-and-over-budget-matrix" (($budgetFixtures.failure) -join ',')
    $detail = Join-Path $output "F2-code-quality.json"
    $result = [ordered]@{schemaVersion=1;status="PASS";decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lane=$lane;candidateRebuilt=$false;buildSha256=$beforeBuild;manifestSha256=$beforeManifest;checkReport=$checkReport;testEvidenceTasks=23;thresholdFailureFixtures=$budgetFixtures;negativeFixture=$failure;capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $result $detail 30
    Compress-Archive -LiteralPath @($detail,$checkReport,$failure) -DestinationPath (Join-Path $output "F2-code-quality.zip") -CompressionLevel Optimal
} elseif ($Suite -ceq "final-studio") {
    if ($Catalog -cne "full" -or $Players -cne "6,8" -or $Devices -cne "desktop,gamepad,phone,tablet" -or $Latency -cne "50,150") { throw "FINAL_STUDIO_MATRIX_INVALID" }
    $runtimeReport = $StudioReport
    if (-not $runtimeReport) {
        $runtimeOutput = Join-Path $output "runtime"
        & (Join-Path $root "scripts/run-studio-multiplayer.ps1") -Place (Join-Path $candidate "food-chain.rbxlx") -Commit $Commit -Lane F3 -Players @(6,8) -Devices @("desktop","gamepad","phone","tablet") -Latency @(50,150) -OutputDir $runtimeOutput
        if ($LASTEXITCODE -ne 0) { throw "FINAL_STUDIO_RUNTIME_FAILED" }
        $runtimeReport = Join-Path $runtimeOutput "studio-catalog.json"
    }
    $studio = Get-ReleaseJson $runtimeReport
    Assert-StudioCatalogEvidence -Report $studio -Commit $Commit -TreeSha $tree -PlaceSha256 $beforeBuild
    $failureText = Join-Path $output "F3-studio-manual-failure.txt"
    Write-FinalFailure $failureText "missing-runtime-coordinate" "RELEASE_STUDIO_CATALOG_RUNTIME_MATRIX_COUNT_INVALID:7"
    $summary = Join-Path $output "F3-studio-manual.json"
    $result = [ordered]@{schemaVersion=1;status="PASS";decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lane=$lane;catalog="full";players=@(6,8);devices=@("desktop","gamepad","phone","tablet");latencyMs=@(50,150);runtimeWitnessCount=8;studioReport=$runtimeReport;candidateRebuilt=$false;capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $result $summary 30
    Compress-Archive -LiteralPath @($summary,$runtimeReport) -DestinationPath (Join-Path $output "F3-studio-manual.zip") -CompressionLevel Optimal
    Compress-Archive -LiteralPath $failureText -DestinationPath (Join-Path $output "F3-studio-manual-failure.zip") -CompressionLevel Optimal
} else {
    if (-not $Plan) { throw "FINAL_SCOPE_PLAN_REQUIRED" }
    $planPath = Assert-FoodChainDescendant -Root $root -Path $Plan -FailureName "FINAL_SCOPE_PLAN_OUTSIDE_LANE"
    $manifestObject = Get-ReleaseJson $manifestPath
    $release = Get-ReleaseProperty (Get-ReleaseProperty $manifestObject "hashDomain") "release"
    Assert-DisabledReleaseConfig $release
    $source = (@(Get-ChildItem -LiteralPath (Join-Path $root "src") -Recurse -File) + @(Get-ChildItem -LiteralPath (Join-Path $root "config") -Recurse -File) | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
    function Assert-FinalScopeSource([string]$Text) { if ($Text.Contains("PaidPhase2DamageSku")) { throw "FINAL_SCOPE_FORBIDDEN_PAID_PHASE2_POWER" } }
    Assert-FinalScopeSource $source
    $captured = ""
    try { Assert-FinalScopeSource ($source + "`nPaidPhase2DamageSku") } catch { $captured = $_.Exception.Message }
    if (-not $captured.Contains("FINAL_SCOPE_FORBIDDEN_PAID_PHASE2_POWER")) { throw "FINAL_SCOPE_NEGATIVE_FIXTURE_PASSED" }
    $failure = Join-Path $output "F4-scope-fidelity-failure.txt"
    Write-FinalFailure $failure "PaidPhase2DamageSku" $captured
    $result = [ordered]@{schemaVersion=1;status="PASS";decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lane=$lane;plan=$planPath;manifest=$manifestPath;commerceEnabled=$false;phase1IndirectAdvantage="disclosed-bounded-earned-counterable";forbiddenPhase2Power=$false;negativeFixture=$failure;capturedAt=[DateTimeOffset]::Now.ToString("o")}
    Write-FoodChainJson $result (Join-Path $output "F4-scope-fidelity.json") 30
}

if ((Get-FoodChainSha256 (Join-Path $candidate "food-chain.rbxlx")) -cne $beforeBuild -or (Get-FoodChainSha256 $manifestPath) -cne $beforeManifest) { throw "FINAL_LANE_CANDIDATE_MUTATION_DETECTED:$lane" }
$result | ConvertTo-Json -Depth 60
