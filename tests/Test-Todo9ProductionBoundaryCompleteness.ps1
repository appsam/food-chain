[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$inventorySuite = Get-Content -LiteralPath (Join-Path $root "tests/inventory/InventorySuite.luau") -Raw
$productionCases = Get-Content -LiteralPath (Join-Path $root "tests/inventory/InventoryStudioProductionCases.luau") -Raw
$scenarioSource = $inventorySuite + $productionCases
$targetMatrix = Get-Content -LiteralPath (Join-Path $root "tests/inventory/InventoryTargetMatrix.luau") -Raw
$inventoryService = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/InventoryService.luau") -Raw
$spawnService = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/SpawnService.luau") -Raw
$clientPath = Join-Path $root "tests/bootstrap/Todo9InventoryStudioClient.client.luau"
$clientSource = if (Test-Path -LiteralPath $clientPath -PathType Leaf) {
    Get-Content -LiteralPath $clientPath -Raw
} else { "" }
$failures = [System.Collections.Generic.List[string]]::new()

if ($inventorySuite.Contains("SpawnModel.new(", [StringComparison]::Ordinal)) {
    $failures.Add("TODO9_HAPPY_DIRECT_SPAWN_MODEL")
}
foreach ($token in @(
    "InventoryStudioProductionCases",
    "clientOriginatedTraceIds",
    "measuredReplaySeconds",
    "playerRemovingObserved",
    "Enum.PlayerExitReason.CreatorKick"
)) {
    if (-not $scenarioSource.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO9_SUITE_OBSERVABLE_MISSING:$token")
    }
}
foreach ($token in @("RemoteEvent", "FireServer", "StudioTestService:GetTestArgs")) {
    if (-not $clientSource.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO9_CLIENT_ORIGIN_MISSING:$token")
    }
}
foreach ($token in @(
    "studio-client-intent",
    "inventory-prepare",
    "spawn-claim",
    "inventory-commit",
    "replacement-prepare",
    "replacement-commit",
    "player-removing"
)) {
    if (-not $inventoryService.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO9_INVENTORY_TRACE_MISSING:$token")
    }
}
foreach ($token in @("todo9:inventory:", "CLAIM_VERSION_STALE", "expirePickupForStudioTests")) {
    if (-not $spawnService.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO9_SPAWN_LIVE_SEAM_MISSING:$token")
    }
}
foreach ($token in @("InventoryService", "SpawnService", "actualReason", "serverSequenceBefore", "serverSequenceAfter")) {
    if (-not $targetMatrix.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO9_TARGET_OBSERVABLE_MISSING:$token")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
