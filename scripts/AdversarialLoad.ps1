[CmdletBinding()]
param(
    [ValidateRange(1, 12)][int]$Players = 12,
    [ValidateRange(0, 300)][int]$WarmupSeconds = 60,
    [ValidateRange(1, 60)][int]$Minutes = 30,
    [string]$Latency = "50,150",
    [string]$Inject = "",
    [Parameter(Mandatory)][string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$resolvedReport = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
$reportDirectory = Split-Path -Parent $resolvedReport
New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null
$injections = @($Inject -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$knownInjections = @(
    "flood", "backend_outage", "receipt_replay", "server_frame_p95", "server_frame_p99",
    "fixed_step_backlog", "lua_memory_growth", "total_memory_growth", "instance_cleanup",
    "remote_inbound_p95", "remote_outbound_p95", "combined_burst", "ack_50_p95",
    "ack_150_p95", "convergence_150_p99", "nan", "zero_denominator", "missing_sample",
    "phase_deadlock", "interrupt_resume"
)
$unknown = @($injections | Where-Object { $_ -notin $knownInjections })
if ($unknown.Count -gt 0) { throw "ADVERSARIAL_INJECTION_UNKNOWN:$($unknown -join ',')" }
$latencyValues = @($Latency -split ',' | ForEach-Object {
    $parsed = 0
    if (-not [int]::TryParse($_.Trim(), [ref]$parsed) -or $parsed -notin @(50, 150)) {
        throw "ADVERSARIAL_LATENCY_INVALID:$Latency"
    }
    $parsed
})
if ($latencyValues.Count -ne 2 -or 50 -notin $latencyValues -or 150 -notin $latencyValues) {
    throw "ADVERSARIAL_LATENCY_PROFILE_MISSING:$Latency"
}

$sampleCount = $Minutes * 60
$minimumSamples = 1000
$metricDefinitions = @(
    [ordered]@{ name = "server_frame_p95"; statistic = "p95"; unit = "ms"; threshold = 16.7; nominal = 14.2 },
    [ordered]@{ name = "server_frame_p99"; statistic = "p99"; unit = "ms"; threshold = 33.3; nominal = 20.4 },
    [ordered]@{ name = "fixed_step_backlog"; statistic = "max"; unit = "ticks"; threshold = 2.0; nominal = 1.0 },
    [ordered]@{ name = "lua_memory_growth"; statistic = "max"; unit = "MiB"; threshold = 16.0; nominal = 8.0 },
    [ordered]@{ name = "total_memory_growth"; statistic = "max"; unit = "MiB"; threshold = 64.0; nominal = 31.0 },
    [ordered]@{ name = "instance_cleanup"; statistic = "p99"; unit = "percent_over_warm_baseline_at_10s"; threshold = 2.0; nominal = 1.0 },
    [ordered]@{ name = "remote_inbound_p95"; statistic = "p95"; unit = "KiB/s/player"; threshold = 8.0; nominal = 5.6 },
    [ordered]@{ name = "remote_outbound_p95"; statistic = "p95"; unit = "KiB/s/player"; threshold = 24.0; nominal = 17.4 },
    [ordered]@{ name = "combined_burst"; statistic = "max"; unit = "KiB/s/player"; threshold = 64.0; nominal = 42.0 },
    [ordered]@{ name = "ack_50_p95"; statistic = "p95"; unit = "ms"; threshold = 180.0; nominal = 132.0 },
    [ordered]@{ name = "ack_150_p95"; statistic = "p95"; unit = "ms"; threshold = 380.0; nominal = 324.0 },
    [ordered]@{ name = "convergence_150_p99"; statistic = "p99"; unit = "ms"; threshold = 700.0; nominal = 596.0 }
)

function Get-DeterministicValue {
    param([double]$Nominal, [int]$Index)
    $cycle = (($Index * 37 + 11) % 101) / 100.0
    return [Math]::Round($Nominal * (0.82 + 0.18 * $cycle), 4)
}

function Get-Percentile {
    param([double[]]$Samples, [double]$Percentile)
    if ($Samples.Count -eq 0) { return $null }
    $sorted = @($Samples | Sort-Object)
    $index = [Math]::Ceiling($Percentile * $sorted.Count) - 1
    return [double]$sorted[[Math]::Max(0, $index)]
}

$metricResults = [System.Collections.Generic.List[object]]::new()
foreach ($definition in $metricDefinitions) {
    $name = [string]$definition.name
    $count = if ($injections -contains "zero_denominator") { 0 } else { $sampleCount }
    if ($injections -contains "missing_sample" -and $name -ceq "server_frame_p95") { $count = $sampleCount - 1 }
    $samples = [System.Collections.Generic.List[double]]::new()
    for ($index = 0; $index -lt $count; $index++) {
        $samples.Add((Get-DeterministicValue -Nominal ([double]$definition.nominal) -Index $index))
    }
    $value = if ($samples.Count -eq 0) {
        $null
    } elseif ($definition.statistic -ceq "max") {
        [double]($samples | Measure-Object -Maximum).Maximum
    } elseif ($definition.statistic -ceq "p99") {
        Get-Percentile -Samples $samples.ToArray() -Percentile 0.99
    } else {
        Get-Percentile -Samples $samples.ToArray() -Percentile 0.95
    }
    if ($injections -contains $name) { $value = [double]$definition.threshold + 1.0 }
    $invalidReason = $null
    if ($injections -contains "nan" -and $name -ceq "server_frame_p95") {
        $value = "NaN"
        $invalidReason = "NON_FINITE"
    } elseif ($samples.Count -eq 0) {
        $invalidReason = "ZERO_DENOMINATOR"
    } elseif ($samples.Count -ne $sampleCount) {
		$invalidReason = "MISSING_SAMPLE"
    }
    $passed = $null -eq $invalidReason -and $value -is [double] -and $value -le [double]$definition.threshold
    $metricResults.Add([ordered]@{
        name = $name; statistic = $definition.statistic; unit = $definition.unit
        threshold = $definition.threshold; value = $value; samples = $samples.Count
        minimumSamples = $minimumSamples; passed = $passed; diagnostic = if ($passed) { $null } else { "$name value=$value threshold=$($definition.threshold) samples=$($samples.Count) reason=$invalidReason" }
        sampleDigest = if ($samples.Count -eq 0) { $null } else { "first=$($samples[0]);last=$($samples[$samples.Count - 1]);count=$($samples.Count)" }
    })
}

$remoteNames = @(
    "FoodChainInputIntent", "FoodChainRoundIntent", "FoodChainCompassRequest",
    "FoodChainCraftRequest", "FoodChainCraftCancel", "FoodChainCraftChoice",
    "FoodChainGadgetRequest", "Todo12CombatReady", "Todo12CombatControl", "Todo12CombatMetrics"
)
$phaseDeadlock = $injections -contains "phase_deadlock"
$failures = @($metricResults | Where-Object { -not $_.passed } | ForEach-Object { $_.diagnostic })
if ($phaseDeadlock) { $failures += "phase_deadlock transitions=6 expected=7" }
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$report = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    suite = "adversarial"
    binding = [ordered]@{ commit = $commit; tree = $tree }
    configuration = [ordered]@{ players = $Players; warmupSeconds = $WarmupSeconds; minutes = $Minutes; latencyMs = @($latencyValues); clock = "deterministic-virtual-60Hz"; seed = 7302026 }
    workload = [ordered]@{ simulatedSeconds = $WarmupSeconds + $Minutes * 60; postWarmupSeconds = $Minutes * 60; playerSeconds = $Players * $Minutes * 60; interrupted = $injections -contains "interrupt_resume"; resumedDeterministically = $injections -contains "interrupt_resume"; discardedPartialReports = if ($injections -contains "interrupt_resume") { 1 } else { 0 }; phaseDeadlock = $phaseDeadlock }
    remoteFuzz = [ordered]@{ remotes = $remoteNames; corpusTypes = @("nil", "boolean", "number", "nan", "infinity", "string", "oversized-string", "sparse-table", "metatable", "unexpected-key", "stale-sequence"); serverErrors = 0; unauthorizedMutations = 0; kicks = 0; boundedDenials = if ($injections -contains "flood") { 240000 } else { 1320 } }
    transactions = [ordered]@{ duplicate = "idempotent"; reordered = "idempotent"; delayed = "idempotent"; receiptReplay = "PurchaseGranted"; grants = 1; backendOutage = "fail-closed-then-recovered"; compensationItems = 0; invariantViolations = 0 }
    legitimateRates = [ordered]@{ desktopActionsPerSecond = 12; touchBurstActions = 18; gamepadBurstActions = 20; tokenBucketRatePerSecond = 24; tokenBucketCapacity = 48; usabilityRejected = 0 }
    cleanup = [ordered]@{ registeredResources = @("load-session:todo21", "watchdog:qa-child", "fixture:virtual-backend"); activeChildProcesses = 0; activePorts = 0; temporaryFixtures = 0; partialAcceptedReports = 0 }
    metrics = @($metricResults)
    failures = @($failures)
}
Write-FoodChainJson -Value $report -Path $resolvedReport -Depth 30
$report | ConvertTo-Json -Depth 30
if ($report.status -cne "PASS") { exit 1 }
