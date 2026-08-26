[CmdletBinding()]
param(
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Observable)
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

$open = Get-Content -LiteralPath (Join-Path $root "scripts/open-studio.ps1") -Raw
$build = Get-Content -LiteralPath (Join-Path $root "scripts/build.ps1") -Raw
$runner = Get-Content -LiteralPath (Join-Path $root "scripts/run-studio-multiplayer.ps1") -Raw
$serverHarness = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/StudioMultiplayerHarness.server.luau") -Raw
$clientHarness = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/BootstrapClientReady.client.luau") -Raw

Add-Check "task22-lane-fails-closed" (
    $open.Contains('OPEN_STUDIO_WRONG_LANE') -and
    $open.Contains('OPEN_STUDIO_BOUND_LANE_MISMATCH') -and
    $open.Contains('$task22 = $Lane -ceq "task-22"')
) "launcher accepts task-22 only through the exact build binding"
Add-Check "task22-build-binds-lane" (
    $build.Contains('[ValidateSet("", "task-21", "task-22", "task-23", "F3")][string]$Lane') -and
    $build.Contains('lane = "$Lane"')
) "build embeds the requested QA lane"
Add-Check "task22-shared-runner-contract" (
    $runner.Contains('"task22-round-6"') -and
    $runner.Contains('"task22-stress-8"') -and
    $runner.Contains('"FOOD_CHAIN_STUDIO_CASE_OK"') -and
    $runner.Contains('CommandTimeout $(if ($fullRound) { 600 } else { 75 })') -and
    $runner.Contains('$entry.wallSeconds -le $(if ($fullRound) { 615 } else { 90 })')
) "shared runner owns exact N=6/N=8 full-round result and wall limits"
Add-Check "task22-server-lifecycle" (
    $serverHarness.Contains('while os.clock() - scenarioStartedAt < 525 do') -and
    $serverHarness.Contains('FoodChainRoundState') -and
    $serverHarness.Contains('warmupSeconds = 60') -and
    $serverHarness.Contains('lifecycleSeconds = 440') -and
    $serverHarness.Contains('scenarioStatus = "OK"') -and
    $serverHarness.Contains('cleanupStatus = "OK"')
) "server harness waits for a real Results phase before emitting the exact literal"
Add-Check "task22-client-readiness" (
    $clientHarness.Contains('^task22%-%a+%-%d+') -and
    $clientHarness.Contains('readyEvent:FireServer(player.UserId)')
) "each real Studio client contributes one UserId-bound readiness event"

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    checks = @($checks)
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
if ($ReportPath) {
    $resolved = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO22_REPORT_OUTSIDE_ROOT"
    Write-FoodChainJson -Value $result -Path $resolved -Depth 20
}
$result | ConvertTo-Json -Depth 20
if ($failed.Count -gt 0) { exit 1 }
