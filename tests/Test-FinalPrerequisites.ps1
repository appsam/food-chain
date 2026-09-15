[CmdletBinding()]
param([Parameter(Mandatory)][string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "..\scripts\Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Observable)
    $script:checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

function Invoke-BoundedPowerShell {
    param([string[]]$Arguments, [int]$TimeoutSeconds = 30)
    return Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments $Arguments -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
}

try {
    $prepare = Join-Path $root "scripts/prepare-final-lanes.ps1"
    Add-Check "lane-preparer-present" (Test-Path -LiteralPath $prepare -PathType Leaf) "path=$prepare"

    $qa = Get-Content -LiteralPath (Join-Path $root "scripts/qa.ps1") -Raw
    foreach ($suite in @("final-compliance", "final-quality", "final-studio", "final-scope")) {
        Add-Check "qa-dispatch-$suite" $qa.Contains('"' + $suite + '"') "suite=$suite"
    }
    Add-Check "qa-forwards-runtime-matrix" ($qa.Contains("-Devices @(") -and $qa.Contains("-Latency @(")) "studio-catalog forwards parsed device and latency matrices"
    $runner = Get-Content -LiteralPath (Join-Path $root "scripts/run-studio-multiplayer.ps1") -Raw
    Add-Check "runner-executes-eight-runtime-coordinates" ($runner.Contains('foreach ($device in @("desktop","gamepad","phone","tablet"))') -and $runner.Contains('foreach ($latencyMs in @(50,150))') -and $runner.Contains('runtimeWitnessed=[bool]$capture.result.runtimeWitnessed')) "runner uses nested 4x2 runtime capture and derives witness state"
    Add-Check "runner-does-not-force-child-pass" (-not $runner.Contains('$entry["status"] = "PASS"') -and -not $runner.Contains('status="PASS";kind="raw-catalog"')) "case/raw child status is derived from runtime results"
    Add-Check "f3-synthetic-report-bypass-absent" (-not $qa.Contains("StudioReport")) "qa has no externally supplied final Studio report parameter"
    $prepareSource = Get-Content -LiteralPath (Join-Path $root "scripts/prepare-final-lanes.ps1") -Raw
    Add-Check "full-worktree-cleanliness-enforced" (-not $prepareSource.Contains("--untracked-files=no")) "preparer includes non-ignored untracked files in cleanliness gate"
    $finalSource = Get-Content -LiteralPath (Join-Path $root "scripts/FinalVerification.ps1") -Raw
    Add-Check "negative-artifacts-use-executed-validator" ($finalSource.Contains("FinalAudit.ps1") -and -not $finalSource.Contains("function Write-FinalFailure")) "F1/F2/F3/F4 failures come from child validator execution"

    $badOutput = Join-Path $root ".omo/evidence/final-prerequisite-missing-registry/F1"
    $dispatch = Invoke-BoundedPowerShell @(
        "-NoProfile", "-NonInteractive", "-File", (Join-Path $root "scripts/qa.ps1"),
        "-Suite", "final-compliance", "-Commit", (Get-FoodChainHead $root),
        "-Plan", (Join-Path $root ".omo/plans/roblox-food-chain.md"),
        "-Manifest", (Join-Path $root "missing-release-manifest.json"),
        "-OutputDir", $badOutput
    )
    $dispatchObservable = $dispatch.stdout + $dispatch.stderr
    Add-Check "final-dispatch-fails-closed" ($dispatch.exitCode -ne 0 -and -not $dispatch.timedOut -and $dispatchObservable.Contains("FINAL_LANE_")) "exit=$($dispatch.exitCode) timedOut=$($dispatch.timedOut) output=$dispatchObservable"
} catch {
    Add-Check "test-exception" $false $_.Exception.Message
}

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    checks = @($checks)
    failures = @($failed | ForEach-Object { $_.name })
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "FINAL_PREREQUISITE_TEST_REPORT_OUTSIDE_ROOT") 20
$result | ConvertTo-Json -Depth 20
if ($result.status -cne "PASS") { exit 1 }
