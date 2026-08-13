[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$suite = Get-Content -LiteralPath (Join-Path $root "tests/active/ActiveSuite.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

if ($suite -match 'Todo14ActiveIngressClientAck') {
    $failures.Add("TODO14_INGRESS_CLIENT_ATTRIBUTE_ACK_STILL_TRUSTED")
}
foreach ($marker in @(
    'local function awaitAuthoritativeIngress(',
    'CombatService.getTodo14IngressDiagnosticsForStudioTests(player)',
    'CombatService.getTodo14IngressDiagnosticsForStudioTests(targetPlayer)',
    'activeStatus.cooldowns.Predator ~= nil',
    'source.position ~= sourcePosition',
    'target.healthUnits < targetHealth',
    'player:SetAttribute("Todo14ActiveIngressNonce", nonce)'
)) {
    if (-not $suite.Contains($marker, [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_INGRESS_AUTHORITATIVE_SEAM_MISSING:$marker")
    }
}
if ($suite -match 'local function awaitAuthoritativeIngress\(player: Player, sourceId: number\): string') {
    $failures.Add("TODO14_INGRESS_COOLDOWN_ONLY_ACK_STILL_TRUSTED")
}
$helperStart = $suite.IndexOf('local function awaitAuthoritativeIngress(', [StringComparison]::Ordinal)
$helperEnd = $suite.IndexOf('local function fixture(', $helperStart, [StringComparison]::Ordinal)
$helper = if ($helperStart -lt 0 -or $helperEnd -lt $helperStart) { "" } else { $suite.Substring($helperStart, $helperEnd - $helperStart) }
foreach ($marker in @(
    'CombatService.getTodo14IngressDiagnosticsForStudioTests(targetPlayer)',
    'target.healthUnits < targetHealth'
)) {
    if (-not $helper.Contains($marker, [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_INGRESS_TARGET_HEALTH_WAIT_MISSING:$marker")
    }
}
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    observable = "the acknowledgement waits for source cooldown and movement plus authoritative selected-target health mutation"
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -gt 0) { exit 1 }
