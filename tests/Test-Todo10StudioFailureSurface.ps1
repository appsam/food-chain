[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$caseSource = Get-Content -LiteralPath (Join-Path $root "tests/inventory/CraftingStudioProductionCase.luau") -Raw
$clientSource = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo10CraftingStudioClient.client.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

foreach ($token in @(
    'name = "studio-four-client-production-crafting-failure-surfaces"',
    'class = "failure"',
    'KillPlane',
    ':Kick(',
    'FoodChainCooldownDeadline',
    '12419',
    '12569',
    '12420',
    'leaseExpiresTick',
    'reacquireAt',
    'DISPLACEMENT_IGNORED',
    'destroyedCombinationCount',
    'convertedCoins',
    'phaseTransition',
    'cancelCompleteSpam'
)) {
    if (-not $caseSource.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_REAL_FAILURE_ASSERTION_MISSING:$token")
    }
}
foreach ($token in @(
    'FoodChainCraftCancel',
    'payload.kind == "move"',
    'payload.kind == "cancel"',
    'command:FireServer("moved"',
    'cancel:FireServer()'
)) {
    if (-not $clientSource.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_REAL_CLIENT_ACTION_MISSING:$token")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO10_FAILURE_SURFACE_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
