[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/ActiveAbilityService.luau") -Raw
$suite = Get-Content -LiteralPath (Join-Path $root "tests/active/ActiveSuite.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

if ($service -notmatch 'if todo14Studio then\s*runtime\.model\.resetRound\("Phase2", RoundService\.getFixedTick\(\)\)\s*end') {
    $failures.Add("TODO14_STARTUP_FIXED_TICK_BASELINE_MISSING")
}
foreach ($marker in @(
    'large-initial-fixed-tick-is-adopted-without-replaying-or-timing-drift',
    'local initialFixedTick = 900000',
    'model.resetRound("Phase2", initialFixedTick)',
    'model.step(initialFixedTick + 60)',
    '"large fixed tick channel timing"',
    '"large fixed tick cooldown timing"'
)) {
    if ($suite -notmatch [regex]::Escape($marker)) {
        $failures.Add("TODO14_FIXED_TICK_SEAM_MISSING:$marker")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    startupBaseline = 'if todo14Studio then runtime.model.resetRound("Phase2", RoundService.getFixedTick()) end'
    seam = "large-initial-fixed-tick-is-adopted-without-replaying-or-timing-drift"
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -gt 0) { exit 1 }
