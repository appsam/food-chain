[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$matrixPath = Join-Path $root "tests/inventory/InventoryTransitionMatrix.luau"
$qaPath = Join-Path $root "tests/Invoke-Todo9StudioQa.ps1"
$failures = [System.Collections.Generic.List[string]]::new()

if (-not (Test-Path -LiteralPath $matrixPath -PathType Leaf)) {
    $failures.Add("TODO9_MATRIX_MISSING")
}
if (-not (Test-Path -LiteralPath $qaPath -PathType Leaf)) {
    $failures.Add("TODO9_QA_WRAPPER_MISSING")
}

$matrixSource = if (Test-Path -LiteralPath $matrixPath -PathType Leaf) {
    Get-Content -LiteralPath $matrixPath -Raw
} else { "" }
$qaSource = if (Test-Path -LiteralPath $qaPath -PathType Leaf) {
    Get-Content -LiteralPath $qaPath -Raw
} else { "" }

$requiredCoverage = @(
    "target-claimed-no-mutation",
    "target-moved-no-mutation",
    "target-expired-no-mutation",
    "target-pickup-version-changed-no-mutation",
    "replacement-duplicate-stable",
    "replacement-out-of-order-no-mutation",
    "pending-active1",
    "pending-active2",
    "pending-new",
    "pending-timeout",
    "craft-cancel-identity-restored",
    "gadget-boundary-failures",
    "transition-cleanup",
    "disconnect-cleanup",
    "end-round-cleanup"
)
foreach ($coverageId in $requiredCoverage) {
    if (-not $matrixSource.Contains("coverageId = `"$coverageId`"", [StringComparison]::Ordinal)) {
        $failures.Add("TODO9_MATRIX_COVERAGE_MISSING:$coverageId")
    }
}

foreach ($token in @(
    'ValidateSet("happy", "failure")',
    'ExecuteMultiplayerTestAsync(2,',
    'expectedPlayers = 2',
    'serverPlayers',
    'readyClients',
    'uniqueUserIds',
    'endTestCount',
    'editModeActive',
    'childProcessCount',
    'projectErrors'
)) {
    if (-not $qaSource.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO9_QA_CONTRACT_MISSING:$token")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    requiredCoverageCount = $requiredCoverage.Count
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
