[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$suite = Get-Content -LiteralPath (Join-Path $root "tests/active/ActiveSuite.luau") -Raw
$model = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Combat/ActiveAbilityModel.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

$caseStart = $suite.IndexOf('name = "isolated-harness-teardown-preserves-real-client-production-ingress"', [StringComparison]::Ordinal)
$caseEnd = $suite.IndexOf('name = "catalog-exact-and-no-passive"', $caseStart, [StringComparison]::Ordinal)
$case = if ($caseStart -lt 0 -or $caseEnd -lt $caseStart) { "" } else { $suite.Substring($caseStart, $caseEnd - $caseStart) }

if (-not $case.Contains('awaitCurrentStudioPlayersWithRoots(6)', [StringComparison]::Ordinal)) {
    $failures.Add("TODO14_INGRESS_SIX_PLAYER_ROSTER_NOT_ISOLATED")
}
if (-not $case.Contains('truthy(#studioPlayers == 6, "production ingress six-player roster")', [StringComparison]::Ordinal)) {
    $failures.Add("TODO14_INGRESS_SIX_PLAYER_BARRIER_MISSING")
}
if (-not $case.Contains('else Vector3.new(index * 100, 20, index * 100)', [StringComparison]::Ordinal)) {
    $failures.Add("TODO14_INGRESS_NON_TARGETS_NOT_EXCLUDED_FROM_SWEEP")
}
foreach ($marker in @(
    'baseRoot.Anchored = true',
    'production ingress source geometry timeout',
    'sourceRoot.Position == sourcePosition',
    'targetRoot.Position == targetPosition'
)) {
    if (-not $case.Contains($marker, [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_INGRESS_ROOT_PHYSICS_GUARD_MISSING:$marker")
    }
}
if (-not $model.Contains('for _, candidate in players do', [StringComparison]::Ordinal)) {
    $failures.Add("TODO14_SWEEP_SELECTOR_SCOPE_CHANGED")
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    observable = "the six-client native ingress fixture positions every sweep candidate, leaving only the asserted target inside Predator's volume"
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -gt 0) { exit 1 }
