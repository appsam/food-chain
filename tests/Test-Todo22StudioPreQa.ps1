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
$runtimeOutput = $null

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
                    warmupSeconds = 60
                    lifecycleSeconds = 440
                    observedLifecycleSeconds = 440
                    phaseTrace = $trace
                    scenarioStatus = "OK"
                    cleanupStatus = "OK"
                }
                processSeconds = 504.5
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
                    warmupSeconds = 60
                    lifecycleSeconds = 420
                    observedLifecycleSeconds = 420
                    phaseTrace = @($trace | Where-Object { $_.phase -ne "WAITING_FOR_6" })
                    scenarioStatus = "OK"
                    cleanupStatus = "OK"
                }
                processSeconds = 484.5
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
                    warmupSeconds = 60
                    lifecycleSeconds = 440
                    observedLifecycleSeconds = 440
                    phaseTrace = $trace
                    scenarioStatus = "OK"
                    cleanupStatus = "OK"
                }
                processSeconds = 560.1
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
                    warmupSeconds = 60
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
    }
    $probePath = Join-Path ([IO.Path]::GetDirectoryName($resolvedReport)) "todo22-contract-probe-input.json"
    Write-FoodChainJson -Value $probe -Path $probePath -Depth 30
    try {
        $luau = (Get-Command "luau" -CommandType Application -ErrorAction Stop).Source
        $seamTest = Join-Path $root "tests\bootstrap\Task22ReadinessContract.spec.luau"
        $seamOutput = & $luau $seamTest 2>&1
        $seamExit = $LASTEXITCODE
        $seamText = $seamOutput | Out-String
        $expectedCases = @(
            "malformed-structured-event",
            "duplicate-event",
            "post-barrier-extra-event",
            "late-post-barrier-duplicate",
            "continuous-lifecycle-malformed",
            "inner-readiness-timeout",
            "lifecycle-timeout",
            "lifecycle-player-isolation"
        )
        $missingCases = @($expectedCases | Where-Object { $seamText -notmatch [regex]::Escape($_) })
        $seamPassed = $seamExit -eq 0 -and $seamText -match "TODO22_LUAU_SEAM_GREEN" -and $missingCases.Count -eq 0
        Add-Check "task22-production-luau-seam-primary" $seamPassed "exit=$seamExit missing=$($missingCases -join ',') trace=$($seamText.Trim())"
    } catch {
        Add-Check "task22-production-luau-seam-primary" $false $_.Exception.Message
    }
    try {
        $runnerOutput = & (Join-Path $root "scripts\run-studio-multiplayer.ps1") -ContractProbePath $probePath 2>&1
        $runnerExit = $LASTEXITCODE
        $runnerResult = $runnerOutput | Out-String | ConvertFrom-Json -Depth 50
        Add-Check "task22-runner-contract-probe-secondary" ($runnerExit -eq 0 -and $runnerResult.status -ceq "PASS") "secondary PowerShell output-classification coverage only"
        foreach ($case in @($runnerResult.cases)) {
            Add-Check $case.name ([bool]$case.passed) ([string]$case.observable)
        }
    } catch {
        Add-Check "task22-runner-contract-probe-available" $false $_.Exception.Message
    }
    try {
        $commit = (& git -C $root rev-parse HEAD).Trim()
        $place = Join-Path $root "build\food-chain.rbxlx"
        if (-not (Test-Path -LiteralPath $place -PathType Leaf)) { throw "TASK22_RUNTIME_PLACE_MISSING: $place" }
        $runtimeOutput = & (Join-Path $root "scripts\run-studio-multiplayer.ps1") -Place $place -Commit $commit -Lane "task-22" -ReadinessContractOnly 2>&1
        $runtimeExit = $LASTEXITCODE
        $runtimeResult = $runtimeOutput | Out-String | ConvertFrom-Json -Depth 50
        $runtimePassed = $runtimeExit -eq 0 -and $runtimeResult.status -ceq "PASS" -and
            $runtimeResult.readinessContract.result.status -ceq "FOOD_CHAIN_TASK22_READINESS_CONTRACT_OK" -and
            @($runtimeResult.readinessContract.result.results | Where-Object { -not $_.passed }).Count -eq 0
        Add-Check "task22-production-readiness-runtime" $runtimePassed "shared Luau seam executed by StudioMultiplayerHarness through readiness-contract fixture"
    } catch {
        Add-Check "task22-production-readiness-runtime" $false "BLOCKED_RUNTIME_PREREQUISITES: $($_.Exception.Message)"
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
        readinessRuntime = if (@($checks | Where-Object { $_.name -ceq "task22-production-readiness-runtime" -and -not $_.passed }).Count -eq 0) { "PASS" } else { "BLOCKED_MCP_UNAVAILABLE" }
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
