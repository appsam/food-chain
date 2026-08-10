[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$matrix = Get-Content -LiteralPath (Join-Path $root "tests/inventory/CraftingFirstFailMatrix.luau") -Raw
$studio = Get-Content -LiteralPath (Join-Path $root "tests/inventory/CraftingStudioProductionCase.luau") -Raw
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/CraftingService.luau") -Raw
$client = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo10CraftingStudioClient.client.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

foreach ($scenario in @(
    "four-faces-channel-for-exactly-150-ticks-with-no-queue",
    "phase1-last-start-tick-12419-completes-12569-and-12420-rejects",
    "craft-cancel-restores-byte-identical-input-identities-and-versions",
    "phase1-void-cancels-no-death-preserves-cooldowns-and-relocates-at-plus-one-second",
    "hostile-cancel-token-protects-next-channel-only-for-eight-seconds",
    "all-ten-visible-recipes-require-exact-inputs-and-duplicate-does-not-lease",
    "face-lease-and-voluntary-reacquire-deadlines-are-exact",
    "pending-choice-all-branches-timeout-transition-and-disconnect-order",
    "production-clock-choice-sequence-preserves-two-active-and-destroys-one",
    "ordered-production-transition-observers-preserve-first-raw-conversion"
)) {
    if (-not $matrix.Contains($scenario, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_MATRIX_SCENARIO_MISSING:$scenario")
    }
}
foreach ($token in @(
    "FoodChainCraftRequest",
    "FoodChainCraftCancel",
    "FoodChainCraftChoice",
    "decodeCraftRequest",
    "decodeCraftChoiceRequest",
    "Players.PlayerRemoving",
    "KillPlane",
    "notifyHostileDisplacement"
)) {
    if (-not $service.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_PRODUCTION_BOUNDARY_MISSING:$token")
    }
}
foreach ($token in @(
    'local clients = players()',
    'waitUntil("four client listeners ready"',
    'waitUntil("four client intents"',
    'waitUntil("four production choices"',
    'productionBoundaryCalls'
)) {
    if (-not $studio.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_STUDIO_OBSERVABLE_MISSING:$token")
    }
}
foreach ($token in @('command:FireServer("ready")', 'request:FireServer(payload)', 'choice:FireServer(')) {
    if (-not $client.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_CLIENT_ORIGIN_MISSING:$token")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    matrixScenarioCount = 10
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO10_COMPLETENESS_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
