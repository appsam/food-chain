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
local function awaitStudioPlayers(minimumPlayers: number): { Player }
    local result = Players:GetPlayers()
    return result
end
local studioPlayers = awaitStudioPlayers(2)
'@
} else {
    Get-Content -LiteralPath $suitePath -Raw
}

$failures = [System.Collections.Generic.List[string]]::new()
$helperStart = $suite.IndexOf('local function awaitStudioPlayers(minimumPlayers: number): { Player }', [StringComparison]::Ordinal)
$helperEnd = if ($helperStart -lt 0) { -1 } else { $suite.IndexOf('local function fixture', $helperStart, [StringComparison]::Ordinal) }
$helperSource = if ($helperStart -ge 0 -and $helperEnd -gt $helperStart) {
    $suite.Substring($helperStart, $helperEnd - $helperStart)
} else { "" }
$waitIndex = $helperSource.IndexOf('waitUntil(60, function()', [StringComparison]::Ordinal)
$minimumIndex = $helperSource.IndexOf('#Players:GetPlayers() >= minimumPlayers', [StringComparison]::Ordinal)
$sortIndex = $helperSource.IndexOf('table.sort(result, function(left: Player, right: Player): boolean', [StringComparison]::Ordinal)
$userIdSortIndex = $helperSource.IndexOf('return left.UserId < right.UserId', [StringComparison]::Ordinal)
$returnIndex = $helperSource.IndexOf('return result', [StringComparison]::Ordinal)
$truthyIndex = $helperSource.IndexOf('truthy(', [StringComparison]::Ordinal)
$timeoutIndex = $helperSource.IndexOf('"production bridge roster timeout"', [StringComparison]::Ordinal)
$exactSixIndex = $helperSource.IndexOf('== 6', [StringComparison]::Ordinal)
if ($helperStart -lt 0) { $failures.Add("TODO14_MINIMUM_PLAYER_HELPER_MISSING") }
if (
    $waitIndex -lt 0 -or
    $minimumIndex -lt $waitIndex -or
    $truthyIndex -lt 0 -or
    $timeoutIndex -lt $waitIndex -or
    $sortIndex -lt $timeoutIndex -or
    $userIdSortIndex -lt $sortIndex -or
    $returnIndex -lt $userIdSortIndex -or
    $exactSixIndex -ge 0
) {
    $failures.Add("TODO14_MINIMUM_PLAYER_BARRIER_ORDERING")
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
    if (-not $testSource.Contains('local studioPlayers = awaitStudioPlayers(2)', [StringComparison]::Ordinal)) {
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
    helperEnd = $helperEnd
    waitIndex = $waitIndex
    minimumPlayerIndex = $minimumIndex
    sortIndex = $sortIndex
    userIdSortIndex = $userIdSortIndex
    returnIndex = $returnIndex
    timeoutIndex = $timeoutIndex
    exactSixIndex = $exactSixIndex
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO14_BARRIER_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
