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
    'local function awaitAuthoritativeIngress(player: Player, sourceId: number): string',
    'CombatService.getTodo14IngressDiagnosticsForStudioTests(player)',
    'activeStatus.cooldowns.Predator ~= nil',
    'player:SetAttribute("Todo14ActiveIngressNonce", nonce)'
)) {
    if (-not $suite.Contains($marker, [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_INGRESS_AUTHORITATIVE_SEAM_MISSING:$marker")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    observable = "the test treats only CombatService's server-side cooldown mutation as ingress acknowledgement"
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -gt 0) { exit 1 }
