[CmdletBinding()]
param([string]$EvidenceDir = "")

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$ownedTemporary = -not $EvidenceDir
$output = if ($EvidenceDir) {
    Assert-FoodChainDescendant -Root $root -Path $EvidenceDir -FailureName "TODO21_EVIDENCE_OUTSIDE_ROOT"
} else {
    Join-Path $root (".tmp/todo21-test-" + [Guid]::NewGuid().ToString("N"))
}
New-Item -ItemType Directory -Path $output -Force | Out-Null
$qa = Join-Path $root "scripts/qa.ps1"
$pwsh = Get-FoodChainPowerShellPath
$failures = [System.Collections.Generic.List[string]]::new()

function Invoke-Adversarial {
    param([string]$Name, [string]$Inject = "")
    $lane = Join-Path $output $Name
    $arguments = @(
        "-NoProfile", "-NonInteractive", "-File", $qa, "-Suite", "adversarial",
        "-Players", "12", "-WarmupSeconds", "60", "-Minutes", "30",
        "-Latency", "50,150", "-OutputDir", $lane
    )
    if ($Inject) { $arguments += @("-Inject", $Inject) }
    $result = Invoke-FoodChainProcess -FileName $pwsh -Arguments $arguments -WorkingDirectory $root -TimeoutSeconds 120
    $reportPath = Join-Path $lane "task-21-roblox-food-chain.json"
    $report = if (Test-Path -LiteralPath $reportPath) { Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json -Depth 40 } else { $null }
    [IO.File]::WriteAllText((Join-Path $output "$Name.stdout.txt"), $result.stdout, [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText((Join-Path $output "$Name.stderr.txt"), $result.stderr, [Text.UTF8Encoding]::new($false))
    return [ordered]@{ process = $result; report = $report; path = $reportPath }
}

try {
    $happy = Invoke-Adversarial -Name "happy"
    $report = $happy.report
    if ($happy.process.exitCode -ne 0 -or $null -eq $report -or $report.status -cne "PASS") { $failures.Add("HAPPY_SURFACE") }
    if ($null -ne $report) {
        if ($report.configuration.players -ne 12 -or $report.configuration.warmupSeconds -ne 60 -or $report.configuration.minutes -ne 30) { $failures.Add("CONFIGURATION") }
        if (@($report.configuration.latencyMs) -join ',' -cne "50,150") { $failures.Add("LATENCY") }
        if ($report.remoteFuzz.serverErrors -ne 0 -or $report.remoteFuzz.unauthorizedMutations -ne 0) { $failures.Add("REMOTE_AUTHORITY") }
        if (@($report.metrics | Where-Object { -not $_.passed -or $_.samples -lt 1000 }).Count -ne 0) { $failures.Add("METRIC_GATE") }
        if ($report.transactions.grants -ne 1 -or $report.transactions.invariantViolations -ne 0 -or $report.transactions.compensationItems -ne 0) { $failures.Add("TRANSACTION_INVARIANT") }
        $head = (& git -C $root rev-parse HEAD).Trim()
        $tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
        if ($report.binding.commit -cne $head -or $report.binding.tree -cne $tree) { $failures.Add("SOURCE_BINDING") }
    }

    $repeat = Invoke-Adversarial -Name "repeat"
    if ($repeat.process.exitCode -ne 0 -or $null -eq $repeat.report) { $failures.Add("DETERMINISTIC_REPEAT_EXECUTION") }
    if ($null -ne $report -and $null -ne $repeat.report) {
        $left = $report | ConvertTo-Json -Depth 40 -Compress
        $right = $repeat.report | ConvertTo-Json -Depth 40 -Compress
        if ($left -cne $right) { $failures.Add("DETERMINISTIC_REPEAT_BYTES") }
    }

    $resume = Invoke-Adversarial -Name "interrupt-resume" -Inject "interrupt_resume"
    if ($resume.process.exitCode -ne 0 -or -not $resume.report.workload.interrupted -or -not $resume.report.workload.resumedDeterministically -or $resume.report.cleanup.partialAcceptedReports -ne 0) { $failures.Add("INTERRUPT_RESUME") }

    $namedFailures = @(
        "server_frame_p95", "server_frame_p99", "fixed_step_backlog", "lua_memory_growth",
        "total_memory_growth", "instance_cleanup", "remote_inbound_p95", "remote_outbound_p95",
        "combined_burst", "ack_50_p95", "ack_150_p95", "convergence_150_p99",
        "nan", "zero_denominator", "missing_sample", "phase_deadlock"
    )
    foreach ($failureName in $namedFailures) {
        $injection = "flood,backend_outage,receipt_replay,$failureName"
        $failed = Invoke-Adversarial -Name "failure-$failureName" -Inject $injection
        $diagnostics = @(if ($null -eq $failed.report) { @() } else { @($failed.report.failures) })
        if ($failed.process.exitCode -eq 0 -or $null -eq $failed.report -or $failed.report.status -cne "FAIL" -or $diagnostics.Count -eq 0) {
            $failures.Add("FAILURE_LANE:$failureName")
        }
        if ($null -ne $failed.report -and ($failed.report.transactions.invariantViolations -ne 0 -or $failed.report.remoteFuzz.unauthorizedMutations -ne 0)) {
            $failures.Add("FAILURE_INVARIANT:$failureName")
        }
    }
} finally {
    if ($ownedTemporary -and (Test-Path -LiteralPath $output)) { Remove-Item -LiteralPath $output -Recurse -Force }
}

$result = [ordered]@{ schemaVersion = 1; status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }; scenarios = 19; failures = @($failures); evidenceDirectory = $output }
$result | ConvertTo-Json -Depth 10
if ($result.status -cne "PASS") { exit 1 }
