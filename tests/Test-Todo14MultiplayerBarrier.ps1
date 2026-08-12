[CmdletBinding()]
param(
    [ValidateSet("Production", "EarlyRoster")][string]$Fixture = "Production",
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$suitePath = Join-Path $root "tests/active/ActiveSuite.luau"
$suite = if ($Fixture -ceq "EarlyRoster") {
    @'
local function awaitStudioPlayers(): { Player }
    return Players:GetPlayers()
end
local studioPlayers = awaitStudioPlayers()
'@
} else {
    Get-Content -LiteralPath $suitePath -Raw
}

$failures = [System.Collections.Generic.List[string]]::new()
$helperStart = $suite.IndexOf('local function awaitStudioPlayers(): { Player }', [StringComparison]::Ordinal)
$waitIndex = $suite.IndexOf('waitUntil(60, function()', [Math]::Max(0, $helperStart), [StringComparison]::Ordinal)
$sixIndex = $suite.IndexOf('#Players:GetPlayers() == 6', [Math]::Max(0, $helperStart), [StringComparison]::Ordinal)
$sortIndex = $suite.IndexOf('table.sort(result, function(left: Player, right: Player): boolean', [Math]::Max(0, $helperStart), [StringComparison]::Ordinal)
$returnIndex = $suite.IndexOf('return result', [Math]::Max(0, $helperStart), [StringComparison]::Ordinal)
if ($helperStart -lt 0) { $failures.Add("TODO14_SIX_PLAYER_HELPER_MISSING") }
if ($waitIndex -lt $helperStart -or $sixIndex -lt $waitIndex -or $sortIndex -lt $sixIndex -or $returnIndex -lt $sortIndex) {
    $failures.Add("TODO14_SIX_PLAYER_BARRIER_ORDERING")
}
foreach ($name in @(
    "production-bridge-all-ten-authoritative-mutations",
    "production-bridge-active-spawn-protection-and-pressure-order",
    "production-bridge-rejection-interruption-death-respawn-round-reset",
    "fixed-build-duel-ttk-and-dominant-pair-thresholds"
)) {
    $testIndex = $suite.IndexOf('name = "' + $name + '"', [StringComparison]::Ordinal)
    $nextTestIndex = $suite.IndexOf('table.insert(tests, {', $testIndex + 1, [StringComparison]::Ordinal)
    $testLength = if ($nextTestIndex -lt 0) { $suite.Length - $testIndex } else { $nextTestIndex - $testIndex }
    $testSource = if ($testIndex -lt 0) { "" } else { $suite.Substring($testIndex, $testLength) }
    if (-not $testSource.Contains('local studioPlayers = awaitStudioPlayers()', [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_TEST_BARRIER_MISSING:$name")
    }
    if ($testSource.Contains('local studioPlayers = Players:GetPlayers()', [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_EARLY_ROSTER_SAMPLE:$name")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    fixture = $Fixture
    helperStart = $helperStart
    waitIndex = $waitIndex
    sixPlayerIndex = $sixIndex
    sortIndex = $sortIndex
    returnIndex = $returnIndex
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO14_BARRIER_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
