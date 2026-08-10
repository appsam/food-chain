[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/GadgetService.luau") -Raw
$client = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo11GadgetStudioClient.client.luau") -Raw
$bootstrap = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/BootstrapClientReady.client.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

foreach ($token in @(
    'FoodChainGadgetClientReady',
    'FoodChainGadgetStart',
    'readyRemote.OnServerEvent:Connect',
    'startRemote:FireClient',
    'runtime.readyUsers[player.UserId]',
    'runtime.readyCount == 6'
)) {
    if (-not $service.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO11_SEQUENTIAL_SERVER_BARRIER_MISSING:$token")
    }
}
foreach ($token in @(
    'then pads[if index == 2 then 1 else 5]',
    'then Vector3.new(5, 3, 0)'
)) {
    if (-not $service.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO11_HAPPY_TRIGGER_GEOMETRY_MISSING:$token")
    }
}

$listenerIndex = $client.IndexOf('startRemote.OnClientEvent:Connect', [StringComparison]::Ordinal)
$readyIndex = $client.IndexOf('readyRemote:FireServer()', [StringComparison]::Ordinal)
$startGateIndex = $client.IndexOf('while not started do', [StringComparison]::Ordinal)
$scheduleIndex = $client.IndexOf('if mode == "failure" then', [StringComparison]::Ordinal)
if ($listenerIndex -lt 0 -or $readyIndex -lt 0 -or $startGateIndex -lt 0 -or $scheduleIndex -lt 0) {
	$failures.Add('TODO11_SEQUENTIAL_CLIENT_BARRIER_MISSING')
} elseif ($listenerIndex -gt $readyIndex -or $readyIndex -gt $startGateIndex -or $startGateIndex -gt $scheduleIndex) {
	$failures.Add('TODO11_SEQUENTIAL_LISTENER_ORDER_INVALID')
}

$bootstrapScopeGate = $bootstrap.IndexOf('string.match(args, "^bootstrap%-%d+") == nil', [StringComparison]::Ordinal)
$waitIndex = $bootstrap.IndexOf('WaitForChild("FoodChainBootstrapReady", 30)', [StringComparison]::Ordinal)
if ($bootstrapScopeGate -lt 0 -or $waitIndex -lt 0 -or $bootstrapScopeGate -gt $waitIndex) {
    $failures.Add('TODO11_BOOTSTRAP_WRAPPER_SCOPE_MISSING')
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { 'PASS' } else { 'FAIL' }
    regression = 'failure-pass-then-happy-readiness'
    clientListenerIndex = $listenerIndex
    clientReadyIndex = $readyIndex
    startGateIndex = $startGateIndex
    scheduleIndex = $scheduleIndex
    bootstrapScopeGateIndex = $bootstrapScopeGate
    bootstrapWaitIndex = $waitIndex
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName 'TODO11_READINESS_REPORT_OUTSIDE_ROOT')
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
