[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$suite = Get-Content -LiteralPath (Join-Path $root "tests/active/ActiveSuite.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

$caseStart = $suite.IndexOf('name = "isolated-harness-teardown-preserves-real-client-production-ingress"', [StringComparison]::Ordinal)
$caseEnd = $suite.IndexOf('name = "catalog-exact-and-no-passive"', $caseStart, [StringComparison]::Ordinal)
$case = if ($caseStart -lt 0 -or $caseEnd -lt $caseStart) { "" } else { $suite.Substring($caseStart, $caseEnd - $caseStart) }

foreach ($marker in @(
    'local sourcePosition = Vector3.new(0, 20, 0)',
    'local targetPosition = Vector3.new(0, 20, 6)',
    'then sourcePosition',
    'elseif index == 2 then targetPosition',
    'CFrame.lookAt(position, targetPosition)'
)) {
    if (-not $case.Contains($marker, [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_INGRESS_TARGET_FACING_MISSING:$marker")
    }
}
if ($case.Contains('baseRoot.CFrame = CFrame.new(position)', [StringComparison]::Ordinal)) {
    $failures.Add("TODO14_INGRESS_SOURCE_FACES_AWAY_FROM_TARGET")
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    observable = "the production ingress source root explicitly faces the asserted sweep target before client RemoteEvent activation"
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -gt 0) { exit 1 }
