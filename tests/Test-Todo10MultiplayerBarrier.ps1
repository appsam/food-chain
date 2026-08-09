[CmdletBinding()]
param(
    [ValidateSet("Production", "EarlyEnd")][string]$Fixture = "Production",
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$serverPath = Join-Path $root "tests/inventory/CraftingStudioProductionCase.luau"
$clientPath = Join-Path $root "tests/bootstrap/Todo10CraftingStudioClient.client.luau"
$serverSource = if ($Fixture -ceq "EarlyEnd") {
    'local result = StudioTestService:ExecuteMultiplayerTestAsync(4, "todo10:crafting:happy:10010:studio-four-client-production-crafting-boundary"); return result; waitUntil("four players", 60, ready)'
} elseif (Test-Path -LiteralPath $serverPath -PathType Leaf) {
    Get-Content -LiteralPath $serverPath -Raw
} else { "" }
$clientSource = if (Test-Path -LiteralPath $clientPath -PathType Leaf) {
    Get-Content -LiteralPath $clientPath -Raw
} else { "" }

$failures = [System.Collections.Generic.List[string]]::new()
$playersIndex = $serverSource.IndexOf('local clients = players()', [StringComparison]::Ordinal)
$listenersIndex = $serverSource.IndexOf('waitUntil("four client listeners ready"', [StringComparison]::Ordinal)
$ackIndex = $serverSource.IndexOf('waitUntil("four client intents"', [StringComparison]::Ordinal)
$fireIndex = $serverSource.IndexOf('command:FireClient(player, {', [StringComparison]::Ordinal)
$returnIndex = $serverSource.IndexOf('return {', [Math]::Max(0, $ackIndex), [StringComparison]::Ordinal)
if ($playersIndex -lt 0) { $failures.Add("TODO10_SERVER_FOUR_PLAYER_BARRIER_MISSING") }
if ($listenersIndex -lt 0) { $failures.Add("TODO10_CLIENT_LISTENER_BARRIER_MISSING") }
if ($ackIndex -lt 0) { $failures.Add("TODO10_UNIQUE_CLIENT_READY_BARRIER_MISSING") }
if (
    $returnIndex -lt 0 -or
    $playersIndex -gt $returnIndex -or
    $listenersIndex -gt $fireIndex -or
    $fireIndex -gt $ackIndex -or
    $ackIndex -gt $returnIndex
) {
    $failures.Add("TODO10_EARLY_END_ORDERING")
}
foreach ($token in @(
    '#Players:GetPlayers() == 4',
    'readyClients[player.UserId]',
    'acknowledgements[player.UserId]',
    'results[player.UserId]',
    'count == 4'
)) {
    if (-not $serverSource.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_SERVER_BARRIER_TOKEN_MISSING:$token")
    }
}
foreach ($token in @(
    'command:FireServer("ready")',
    'command:FireServer("sent")',
    'command:FireServer("result", payload)',
    'request:FireServer(payload)'
)) {
    if (-not $clientSource.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_CLIENT_READY_TOKEN_MISSING:$token")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    fixture = $Fixture
    playersBarrierIndex = $playersIndex
    clientListenersBarrierIndex = $listenersIndex
    fireClientIndex = $fireIndex
    clientReadyBarrierIndex = $ackIndex
    returnIndex = $returnIndex
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO10_BARRIER_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
