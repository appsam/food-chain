[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$clientPath = Join-Path $root "tests/bootstrap/Todo14ActiveStudioClient.client.luau"
$client = Get-Content -LiteralPath $clientPath -Raw
$failures = [System.Collections.Generic.List[string]]::new()

if ($client -match 'StudioTestService:GetTestArgs\(\)[\s\S]{0,240}return') {
    $failures.Add("TODO14_INGRESS_CLIENT_BOOTSTRAP_GATED_BY_TEST_ARGS")
}
foreach ($marker in @(
    'local nonce = player:GetAttribute("Todo14ActiveIngressNonce")',
    'local input = ReplicatedStorage:WaitForChild("FoodChainInputIntent") :: RemoteEvent',
    'input:FireServer("Active1", "Begin", sequence, clientTick, 0, "Phase2")',
    'player:SetAttribute("Todo14ActiveIngressClientAck", nonce)',
    'player:GetAttributeChangedSignal("Todo14ActiveIngressNonce"):Connect(submit)',
    'submit()'
)) {
    if (-not $client.Contains($marker, [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_INGRESS_CLIENT_BOOTSTRAP_MISSING:$marker")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    observable = "nonce listener is live independently of StudioTestService:GetTestArgs and only emits the real Active1 intent after a server-issued nonce"
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -gt 0) { exit 1 }
