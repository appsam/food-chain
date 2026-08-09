[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$worldSuite = Get-Content -LiteralPath (Join-Path $root "tests/integration/WorldSuite.luau") -Raw
$studioCase = Get-Content -LiteralPath (Join-Path $root "tests/inventory/CraftingStudioProductionCase.luau") -Raw
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/CraftingService.luau") -Raw
$queryPath = Join-Path $root "src/ServerScriptService/World/AltarWorldQuery.luau"
$failures = [System.Collections.Generic.List[string]]::new()

foreach ($token in @(
    'name = "rebuilt-world-resolves-all-altar-faces-by-authoritative-metadata"',
    'builder.rebuild()',
    'altarQuery().face(root, faceIndex)',
    'face:IsDescendantOf(root)',
    'face:GetAttribute("SpatialKind")',
    'face:GetAttribute("FaceIndex")'
)) {
    if (-not $worldSuite.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_ALTAR_WORLD_REGRESSION_MISSING:$token")
    }
}
if (-not (Test-Path -LiteralPath $queryPath -PathType Leaf)) {
    $failures.Add("TODO10_ALTAR_QUERY_MISSING")
}
if ($studioCase.Contains(".CentralAltar", [StringComparison]::Ordinal)) {
    $failures.Add("TODO10_STUDIO_FRAGILE_ALTAR_PATH")
}
if (-not $studioCase.Contains("AltarWorldQuery.face(", [StringComparison]::Ordinal)) {
    $failures.Add("TODO10_STUDIO_METADATA_QUERY_MISSING")
}
if (-not $service.Contains("AltarWorldQuery.face(", [StringComparison]::Ordinal)) {
    $failures.Add("TODO10_SERVICE_METADATA_QUERY_MISSING")
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO10_ALTAR_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
