[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$model = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Crafting/CraftingModel.luau") -Raw
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/CraftingService.luau") -Raw
$matrix = Get-Content -LiteralPath (Join-Path $root "tests/inventory/CraftingFirstFailMatrix.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

foreach ($token in @(
    'name = "production-clock-choice-sequence-preserves-two-active-and-destroys-one"',
    'inventory.step(phaseStartedAt + 250 / 60)',
    'pending survives production heartbeat',
    'destroys exactly one',
    'no refund'
)) {
    if (-not $matrix.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_PRODUCTION_CLOCK_REGRESSION_MISSING:$token")
    }
}
if (-not $model.Contains("local function inventoryTime", [StringComparison]::Ordinal)) {
    $failures.Add("TODO10_CRAFT_INVENTORY_CLOCK_MISSING")
}
if ([regex]::Matches($model, "tick / Crafting.TickRate").Count -ne 1) {
	$failures.Add("TODO10_CRAFT_LOCAL_TIME_LEAK")
}
if (-not $service.Contains("runtime.model.beginRound(snapshot.roundId, snapshot.activeRosterUserIds, startedAt)", [StringComparison]::Ordinal)) {
    $failures.Add("TODO10_CRAFT_ABSOLUTE_ORIGIN_MISSING")
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO10_CLOCK_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
