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
    "isolated-harness-teardown-preserves-real-client-production-ingress",
    "fixed-build-duel-ttk-and-dominant-pair-thresholds"
)) {
    $testIndex = $suite.IndexOf('name = "' + $name + '"', [StringComparison]::Ordinal)
    $nextTestIndex = $suite.IndexOf('table.insert(tests, {', $testIndex + 1, [StringComparison]::Ordinal)
    $testLength = if ($nextTestIndex -lt 0) { $suite.Length - $testIndex } else { $nextTestIndex - $testIndex }
    $testSource = if ($testIndex -lt 0) { "" } else { $suite.Substring($testIndex, $testLength) }
    $usesMinimumBarrier = if ($name -ceq "isolated-harness-teardown-preserves-real-client-production-ingress") {
        $testSource.Contains('local studioPlayers = awaitCurrentStudioPlayersWithRoots(6)', [StringComparison]::Ordinal) -and
        $testSource.Contains('truthy(#studioPlayers == 6, "production ingress six-player roster")', [StringComparison]::Ordinal)
    } else {
        $testSource.Contains('local studioPlayers = awaitStudioPlayers(2)', [StringComparison]::Ordinal)
    }
    if (-not $usesMinimumBarrier) {
        $failures.Add("TODO14_TEST_BARRIER_MISSING:$name")
    }
    if ($testSource.Contains('local studioPlayers = Players:GetPlayers()', [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_EARLY_ROSTER_SAMPLE:$name")
    }
    if ($testSource.Contains('return #Players:GetPlayers() == 6', [StringComparison]::Ordinal)) {
        $failures.Add("TODO14_BRITTLE_EXACT_SIX_WAIT:$name")
    }
}

$ingressName = "isolated-harness-teardown-preserves-real-client-production-ingress"
$ingressIndex = $suite.IndexOf('name = "' + $ingressName + '"', [StringComparison]::Ordinal)
$ingressNextTestIndex = $suite.IndexOf('table.insert(tests, {', $ingressIndex + 1, [StringComparison]::Ordinal)
$ingressLength = if ($ingressIndex -lt 0) { 0 } elseif ($ingressNextTestIndex -lt 0) { $suite.Length - $ingressIndex } else { $ingressNextTestIndex - $ingressIndex }
$ingressSource = if ($ingressIndex -lt 0) { "" } else { $suite.Substring($ingressIndex, $ingressLength) }
$stableRosterIndex = $ingressSource.IndexOf('local studioPlayers = awaitCurrentStudioPlayersWithRoots(6)', [StringComparison]::Ordinal)
$stablePairIndex = $ingressSource.IndexOf('truthy(#studioPlayers == 6, "production ingress six-player roster")', [StringComparison]::Ordinal)
if ($stableRosterIndex -lt 0 -or $stablePairIndex -lt $stableRosterIndex) {
    $failures.Add("TODO14_INGRESS_STABLE_SIX_PLAYER_ROSTER_MISSING")
}

$scavengerName = "authoritative-scavenger-heal-and-strongest-speed-slow"
$scavengerIndex = $suite.IndexOf('name = "' + $scavengerName + '"', [StringComparison]::Ordinal)
$scavengerNextTestIndex = $suite.IndexOf('table.insert(tests, {', $scavengerIndex + 1, [StringComparison]::Ordinal)
$scavengerLength = if ($scavengerIndex -lt 0) { 0 } elseif ($scavengerNextTestIndex -lt 0) { $suite.Length - $scavengerIndex } else { $scavengerNextTestIndex - $scavengerIndex }
$scavengerSource = if ($scavengerIndex -lt 0) { "" } else { $suite.Substring($scavengerIndex, $scavengerLength) }
$combatDamageIndex = $scavengerSource.IndexOf('combat.applyExternalDamage(101, 0, 300, 0, "Fixture", 0)', [StringComparison]::Ordinal)
$activeSeedIndex = $scavengerSource.IndexOf('active.seedPlayer(101, Vector3.zero, 0, 1000, { "Scavenger", "Swift" })', [StringComparison]::Ordinal)
$activeHealthIndex = $scavengerSource.IndexOf('active.setHealth(101, 700)', [StringComparison]::Ordinal)
$healAssertionIndex = $scavengerSource.IndexOf('equal(combat.snapshot().players[101].healthUnits, 740, "authoritative heal")', [StringComparison]::Ordinal)
if ($combatDamageIndex -lt 0 -or $activeSeedIndex -lt $combatDamageIndex -or $activeHealthIndex -lt $activeSeedIndex -or $healAssertionIndex -lt $activeHealthIndex) {
    $failures.Add("TODO14_SCAVENGER_700_OF_1000_FIXTURE_MISSING")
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
    ingress = [ordered]@{
        exactSixWaitPresent = $ingressSource.Contains('return #Players:GetPlayers() == 6', [StringComparison]::Ordinal)
        stableRosterIndex = $stableRosterIndex
        stablePairIndex = $stablePairIndex
    }
    scavenger = [ordered]@{
        combatDamageIndex = $combatDamageIndex
        activeSeedIndex = $activeSeedIndex
        activeHealthIndex = $activeHealthIndex
        healAssertionIndex = $healAssertionIndex
    }
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO14_BARRIER_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
