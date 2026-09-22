[CmdletBinding()]
param(
    [string]$ReportPath,
    [string]$CapturedN6Path = ".omo/evidence/todo23-bootstrap-v4/studio-task23-round-6.json",
    [string]$CapturedN8Path = ".omo/evidence/todo23-bootstrap-v4/studio-task23-stress-8.json"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()
$fixtureRoot = $null

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

try {
    $luau = (Get-Command "luau" -CommandType Application -ErrorAction Stop).Source
    $gateOutput = & $luau (Join-Path $root "tests/bootstrap/StudioFullRoundGate.spec.luau") 2>&1
    $gateExit = $LASTEXITCODE
    Add-Check "real-gate-controlled-clock-ordered-joins" (
        $gateExit -eq 0 -and ($gateOutput | Out-String).Contains("STUDIO_FULL_ROUND_GATE_GREEN")
    ) "exit=$gateExit output=$(($gateOutput | Out-String).Trim())"
    $fixtureRoot = Join-Path $root ".tmp/full-round-warmup-$([Guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
    $roundSource = (Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/RoundService.luau") -Raw).
        Replace("--!strict`n", "").Replace("export type ", "type ")
    $roundConfig = (Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Config/Round.luau") -Raw).
        Replace("--!strict`n", "").Replace("export type ", "type ")
    $gateSource = (Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Net/StudioFullRoundGate.luau") -Raw).
        Replace("--!strict`n", "").Replace("export type ", "type ")
    $roundSource = $roundSource.
        Replace('local RoundConfig = require(ReplicatedStorage.Shared.Config.Round)', "local RoundConfig = (function()`n$roundConfig`nend)()").
        Replace('local RoundIntentContract = require(ReplicatedStorage.Shared.Net.RoundIntentContract)', 'local RoundIntentContract = { decode = function() return { ok = false, forged = false, reason = "unused" } end }').
        Replace('local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)', 'local SecurityBoundary = { newIngressBoundary = function() return { admit = function() return { ok = false, reason = "unused" } end, resetPlayer = function() end, resetAll = function() end } end }').
        Replace('local StudioFullRoundGate = require(ReplicatedStorage.Shared.Net.StudioFullRoundGate)', "local StudioFullRoundGate = (function()`n$gateSource`nend)()").
        Replace('local Todo13RoundRoute = require(ReplicatedStorage.Shared.Net.Todo13RoundRoute)', 'local Todo13RoundRoute = { parse = function() return false end }').
        Replace('local DeterministicRng = require(ReplicatedStorage.Shared.Random.DeterministicRng)', 'local DeterministicRng = { new = function() return { nextInteger = function(_self, minimum) return minimum end } end }').
        Replace('local Types = require(ReplicatedStorage.Shared.Types)', 'local Types = {}').
        Replace('local AnalyticsRuntime = require(script.Parent.AnalyticsRuntime)', 'local AnalyticsRuntime = { recordForPlayer = function() end }')
    if ($roundSource.Contains("require(")) { throw "FULL_ROUND_REAL_SERVICE_REQUIRE_REPLACEMENT_INCOMPLETE" }
    $coordinationTemplate = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/StudioRoundServiceCoordinationHarness.template.txt") -Raw
    $bundlePath = Join-Path $fixtureRoot "round-service-coordination.luau"
    [IO.File]::WriteAllText(
        $bundlePath,
        $coordinationTemplate.Replace("`t-- __ROUND_SERVICE_SOURCE__", $roundSource),
        [Text.UTF8Encoding]::new($false)
    )
    $roundOutput = & $luau $bundlePath 2>&1
    $roundExit = $LASTEXITCODE
    Add-Check "real-round-service-start-stop-coordination" (
        $roundExit -eq 0 -and ($roundOutput | Out-String).Contains("STUDIO_ROUND_SERVICE_COORDINATION_GREEN")
    ) "exit=$roundExit output=$(($roundOutput | Out-String).Trim())"
    $runnerSource = Get-Content -LiteralPath (Join-Path $root "scripts/run-studio-multiplayer.ps1") -Raw
    $readinessSource = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Task22ReadinessContract.luau") -Raw
    $budgetsPinned = $runnerSource.Contains('watchdogSeconds") -ne 75', [StringComparison]::Ordinal) -and
        $runnerSource.Contains('watchdogSeconds") -ne 600', [StringComparison]::Ordinal) -and
        $runnerSource.Contains('processSeconds") -gt 615', [StringComparison]::Ordinal) -and
        $runnerSource.Contains('cleanupSeconds") -gt 15', [StringComparison]::Ordinal) -and
        $readinessSource.Contains("local INNER_TIMEOUT_SECONDS = 60", [StringComparison]::Ordinal) -and
        $readinessSource.Contains("local TASK22_SCENARIO_TIMEOUT_SECONDS = 525", [StringComparison]::Ordinal)
    Add-Check "original-readiness-watchdog-scenario-cleanup-budgets-pinned" $budgetsPinned "readiness=60 bootstrap=75 scenario=525 watchdog=600 cleanup=15 total=615"

    $cases = [System.Collections.Generic.List[object]]::new()
    foreach ($item in @(
        @{ name = "captured-v4-n6-rejected"; path = $CapturedN6Path; players = 6 },
        @{ name = "captured-v4-n8-rejected"; path = $CapturedN8Path; players = 8 }
    )) {
        $capturedPath = Assert-FoodChainDescendant -Root $root -Path $item.path -FailureName "FULL_ROUND_CAPTURE_OUTSIDE_ROOT"
        $captured = Get-Content -LiteralPath $capturedPath -Raw | ConvertFrom-Json -Depth 50
        $capturedResult = $captured.result
        $cases.Add([ordered]@{
            name = $item.name
            expectedPass = $false
            expectedReason = "warmup-duration"
            expectedPlayers = $item.players
            result = $capturedResult
            processSeconds = $captured.processSeconds
            watchdogSeconds = $captured.watchdogSeconds
            endTestCount = $captured.endTestCount
            cleanupSeconds = $captured.cleanupSeconds
            editModeActive = $captured.editModeActive
            childProcessCount = $captured.childProcessCount
        })
    }
    $valid = $cases[0] | ConvertTo-Json -Depth 50 | ConvertFrom-Json -Depth 50
    $valid.name = "separate-60-warmup-plus-full-440-lifecycle"
    $valid.expectedPass = $true
    $valid.expectedReason = $null
    $valid.result.warmupSeconds = 60
    $valid.result.lifecycleSeconds = 440
    $valid.result.observedLifecycleSeconds = 440
    $valid.processSeconds = 505
    $cases.Add($valid)
    foreach ($malformedTiming in @(
        @{ name = "nan-warmup-rejected"; field = "warmupSeconds"; value = "NaN"; remove = $false },
        @{ name = "infinite-warmup-rejected"; field = "warmupSeconds"; value = "Infinity"; remove = $false },
        @{ name = "nan-lifecycle-rejected"; field = "lifecycleSeconds"; value = "NaN"; remove = $false },
        @{ name = "infinite-lifecycle-rejected"; field = "lifecycleSeconds"; value = "Infinity"; remove = $false },
        @{ name = "nan-observed-lifecycle-rejected"; field = "observedLifecycleSeconds"; value = "NaN"; remove = $false },
        @{ name = "infinite-observed-lifecycle-rejected"; field = "observedLifecycleSeconds"; value = "-Infinity"; remove = $false },
        @{ name = "missing-warmup-rejected"; field = "warmupSeconds"; value = $null; remove = $true },
        @{ name = "missing-lifecycle-rejected"; field = "lifecycleSeconds"; value = $null; remove = $true },
        @{ name = "missing-observed-lifecycle-rejected"; field = "observedLifecycleSeconds"; value = $null; remove = $true }
    )) {
        $malformed = $valid | ConvertTo-Json -Depth 50 | ConvertFrom-Json -Depth 50
        $malformed.name = $malformedTiming.name
        $malformed.expectedPass = $false
        $malformed.expectedReason = "timing-value"
        if ($malformedTiming.remove) {
            $malformed.result.PSObject.Properties.Remove($malformedTiming.field)
        } else {
            $malformed.result.($malformedTiming.field) = $malformedTiming.value
        }
        $cases.Add($malformed)
    }

    $probePath = Join-Path $fixtureRoot "contract-probe.json"
    Write-FoodChainJson -Value ([ordered]@{ bootstrapCases = @(); task22Cases = @($cases) }) -Path $probePath -Depth 50
    $validatorOutput = & (Join-Path $root "scripts/run-studio-multiplayer.ps1") -ContractProbePath $probePath 2>&1
    $validatorExit = $LASTEXITCODE
    $validator = $validatorOutput | Out-String | ConvertFrom-Json -Depth 50
    $failedCases = @($validator.cases | Where-Object { -not $_.passed })
    Add-Check "validator-rejects-captured-v4-and-accepts-original-contract" (
        $validatorExit -eq 0 -and $validator.status -ceq "PASS" -and $failedCases.Count -eq 0
    ) "exit=$validatorExit cases=$($validator.cases | ConvertTo-Json -Compress -Depth 20)"
} catch {
    Add-Check "focused-warmup-execution" $false $_.Exception.Message
} finally {
    $cleanup = [ordered]@{ fixtureRemoved = $false; fixtureRoot = $fixtureRoot }
    if ($fixtureRoot -and (Test-Path -LiteralPath $fixtureRoot)) {
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
        $cleanup.fixtureRemoved = -not (Test-Path -LiteralPath $fixtureRoot)
    } elseif ($fixtureRoot) {
        $cleanup.fixtureRemoved = $true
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
    if ($ReportPath) {
        Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "FULL_ROUND_REPORT_OUTSIDE_ROOT") -Depth 30
    }
    $result | ConvertTo-Json -Depth 30
    if ($failed.Count -gt 0) { exit 1 }
}
