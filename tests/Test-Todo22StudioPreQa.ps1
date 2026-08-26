[CmdletBinding()]
param(
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()
$probePath = $null
$resolvedReport = $null

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Observable)
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

function Get-PhaseTrace {
    $phases = @("Intermission", "Phase1Opening", "Phase1Main", "Phase1Frenzy", "Transition", "Phase2", "Results", "WAITING_FOR_6")
    $starts = @(0, 20, 50, 200, 230, 240, 420, 440)
    $trace = [System.Collections.Generic.List[object]]::new()
    for ($index = 0; $index -lt $phases.Count; $index++) {
        $trace.Add([ordered]@{
            phase = $phases[$index]
            startedAtSeconds = $starts[$index]
            durationSeconds = if ($index -lt $starts.Count - 1) { $starts[$index + 1] - $starts[$index] } else { 0 }
        })
    }
    return @($trace)
}

try {
    $resolvedReport = if ($ReportPath) {
        Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO22_REPORT_OUTSIDE_ROOT"
    } else {
        Join-Path $root ".omo\evidence\todo22-final\remediation\task22-contract.json"
    }
    $trace = Get-PhaseTrace
    $probe = [ordered]@{
        schemaVersion = 1
        bootstrapCases = @(
            [ordered]@{
                name = "bootstrap-preserves-60-75-one-end-cleanup"
                expectedPass = $true
                expectedPlayers = 6
                result = [ordered]@{
                    status = "FOOD_CHAIN_BOOTSTRAP_OK"
                    case = "bootstrap-6"
                    expectedPlayers = 6
                    serverPlayers = 6
                    readyClients = 6
                    uniqueUserIds = 6
                    projectErrors = 0
                }
                readinessSeconds = 60
                watchdogSeconds = 75
                endTestCount = 1
                cleanupSeconds = 15
                editModeActive = $true
                childProcessCount = 0
            },
            [ordered]@{
                name = "bootstrap-rejects-readiness-over-60"
                expectedPass = $false
                expectedReason = "readiness-timeout"
                expectedPlayers = 6
                result = [ordered]@{
                    status = "FOOD_CHAIN_BOOTSTRAP_OK"
                    case = "bootstrap-6"
                    expectedPlayers = 6
                    serverPlayers = 6
                    readyClients = 6
                    uniqueUserIds = 6
                    projectErrors = 0
                }
                readinessSeconds = 60.1
                watchdogSeconds = 75
                endTestCount = 1
                cleanupSeconds = 15
                editModeActive = $true
                childProcessCount = 0
            }
        )
        task22Cases = @(
            [ordered]@{
                name = "task22-complete-measured-lifecycle"
                expectedPass = $true
                expectedPlayers = 6
                result = [ordered]@{
                    status = "FOOD_CHAIN_STUDIO_CASE_OK"
                    case = "task22-round-6"
                    expectedPlayers = 6
                    serverPlayers = 6
                    readyClients = 6
                    uniqueUserIds = 6
                    projectErrors = 0
                    readinessSeconds = 4.5
                    warmupSeconds = 20
                    lifecycleSeconds = 440
                    observedLifecycleSeconds = 440
                    phaseTrace = $trace
                    scenarioStatus = "OK"
                    cleanupStatus = "OK"
                }
                processSeconds = 440.5
                watchdogSeconds = 600
                endTestCount = 1
                cleanupSeconds = 15
                editModeActive = $true
                childProcessCount = 0
            },
            [ordered]@{
                name = "task22-rejects-first-results-observation"
                expectedPass = $false
                expectedReason = "scenario-duration"
                expectedPlayers = 6
                result = [ordered]@{
                    status = "FOOD_CHAIN_STUDIO_CASE_OK"
                    case = "task22-round-6"
                    expectedPlayers = 6
                    serverPlayers = 6
                    readyClients = 6
                    uniqueUserIds = 6
                    projectErrors = 0
                    readinessSeconds = 4.5
                    warmupSeconds = 20
                    lifecycleSeconds = 420
                    observedLifecycleSeconds = 420
                    phaseTrace = @($trace | Where-Object { $_.phase -ne "WAITING_FOR_6" })
                    scenarioStatus = "OK"
                    cleanupStatus = "OK"
                }
                processSeconds = 420.5
                watchdogSeconds = 600
                endTestCount = 1
                cleanupSeconds = 15
                editModeActive = $true
                childProcessCount = 0
            },
            [ordered]@{
                name = "task22-rejects-invented-lifecycle-duration"
                expectedPass = $false
                expectedReason = "scenario-duration"
                expectedPlayers = 6
                result = [ordered]@{
                    status = "FOOD_CHAIN_STUDIO_CASE_OK"
                    case = "task22-round-6"
                    expectedPlayers = 6
                    serverPlayers = 6
                    readyClients = 6
                    uniqueUserIds = 6
                    projectErrors = 0
                    readinessSeconds = 4.5
                    warmupSeconds = 60
                    lifecycleSeconds = 440
                    observedLifecycleSeconds = 0.1
                    phaseTrace = $trace
                    scenarioStatus = "OK"
                    cleanupStatus = "OK"
                }
                processSeconds = 440.5
                watchdogSeconds = 600
                endTestCount = 1
                cleanupSeconds = 15
                editModeActive = $true
                childProcessCount = 0
            },
            [ordered]@{
                name = "task22-distinguishes-readiness-from-process-watchdog"
                expectedPass = $false
                expectedReason = "readiness-timeout"
                expectedPlayers = 6
                result = [ordered]@{
                    status = "FOOD_CHAIN_STUDIO_CASE_OK"
                    case = "task22-round-6"
                    expectedPlayers = 6
                    serverPlayers = 6
                    readyClients = 6
                    uniqueUserIds = 6
                    projectErrors = 0
                    readinessSeconds = 60.1
                    warmupSeconds = 20
                    lifecycleSeconds = 440
                    observedLifecycleSeconds = 440
                    phaseTrace = $trace
                    scenarioStatus = "OK"
                    cleanupStatus = "OK"
                }
                processSeconds = 440.5
                watchdogSeconds = 600
                endTestCount = 1
                cleanupSeconds = 15
                editModeActive = $true
                childProcessCount = 0
            },
            [ordered]@{
                name = "task22-rejects-process-over-615"
                expectedPass = $false
                expectedReason = "process-timeout"
                expectedPlayers = 6
                result = [ordered]@{
                    status = "FOOD_CHAIN_STUDIO_CASE_OK"
                    case = "task22-round-6"
                    expectedPlayers = 6
                    serverPlayers = 6
                    readyClients = 6
                    uniqueUserIds = 6
                    projectErrors = 0
                    readinessSeconds = 4.5
                    warmupSeconds = 20
                    lifecycleSeconds = 440
                    observedLifecycleSeconds = 440
                    phaseTrace = $trace
                    scenarioStatus = "OK"
                    cleanupStatus = "OK"
                }
                processSeconds = 615.1
                watchdogSeconds = 600
                endTestCount = 1
                cleanupSeconds = 15
                editModeActive = $true
                childProcessCount = 0
            }
        )
        readinessScenarios = @(
            [ordered]@{ name = "late-duplicate-ready"; expectedReason = "duplicate-ready"; expectedPlayers = 2; events = @(@{ playerUserId = 1; reportedUserId = 1 }, @{ playerUserId = 2; reportedUserId = 2 }, @{ playerUserId = 1; reportedUserId = 1 }) },
            [ordered]@{ name = "late-extra-ready"; expectedReason = "extra-ready"; expectedPlayers = 2; events = @(@{ playerUserId = 1; reportedUserId = 1 }, @{ playerUserId = 2; reportedUserId = 2 }, @{ playerUserId = 3; reportedUserId = 3 }) },
            [ordered]@{ name = "late-malformed-ready"; expectedReason = "malformed-ready"; expectedPlayers = 2; events = @(@{ playerUserId = 1; reportedUserId = 1 }, @{ playerUserId = 2; reportedUserId = 2 }, @{ playerUserId = 1; reportedUserId = "not-a-user-id" }) }
        )
    }
    $probePath = Join-Path ([IO.Path]::GetDirectoryName($resolvedReport)) "todo22-contract-probe-input.json"
    Write-FoodChainJson -Value $probe -Path $probePath -Depth 30
    try {
        $runnerOutput = & (Join-Path $root "scripts\run-studio-multiplayer.ps1") -ContractProbePath $probePath 2>&1
        $runnerExit = $LASTEXITCODE
        $runnerResult = $runnerOutput | Out-String | ConvertFrom-Json -Depth 50
        Add-Check "task22-runner-contract-probe-exits-green" ($runnerExit -eq 0 -and $runnerResult.status -ceq "PASS") "runner pure seam exercised adversarial result objects"
        foreach ($case in @($runnerResult.cases)) {
            Add-Check $case.name ([bool]$case.passed) ([string]$case.observable)
        }
        foreach ($scenario in @($runnerResult.readinessScenarios)) {
            Add-Check $scenario.name ([bool]$scenario.passed) ([string]$scenario.observable)
        }
    } catch {
        Add-Check "task22-runner-contract-probe-available" $false $_.Exception.Message
    }
} finally {
    $cleanup = [ordered]@{ probeInputRemoved = $false; probePath = $probePath }
    if ($probePath -and (Test-Path -LiteralPath $probePath)) {
        Remove-Item -LiteralPath $probePath -Force
        $cleanup.probeInputRemoved = -not (Test-Path -LiteralPath $probePath)
    } elseif ($probePath) {
        $cleanup.probeInputRemoved = $true
    }
    $failed = @($checks | Where-Object { -not $_.passed })
    $result = [ordered]@{
        schemaVersion = 1
        status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
        studioCompletion = "NOT_CLAIMED"
        checks = @($checks)
        cleanup = $cleanup
        capturedAt = [DateTimeOffset]::Now.ToString("o")
    }
    if ($resolvedReport) {
        Write-FoodChainJson -Value $result -Path $resolvedReport -Depth 30
    }
    $result | ConvertTo-Json -Depth 30
    if ($failed.Count -gt 0) { exit 1 }
}
