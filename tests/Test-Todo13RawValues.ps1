[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$suite = Get-Content -LiteralPath (Join-Path $root "tests/match/MatchSuite.luau") -Raw
$staleReceipt = Get-Content -LiteralPath (Join-Path $root ".omo/evidence/todo-13/routing-fix/studio-exact-match-happy-0d4b71f.json") -Raw | ConvertFrom-Json

function Test-RawRuntimeRows {
    param([object[]]$Rows)

    $byName = @{}
    foreach ($row in $Rows) {
        $byName[$row.test] = $row.observable
    }
    $required = @(
        @{ test = "initial_spawn_batch"; field = "spawnPositions" },
        @{ test = "utilities_respawn_pressure_protection"; field = "respawn" },
        @{ test = "utilities_respawn_pressure_protection"; field = "loadout" },
        @{ test = "utilities_respawn_pressure_protection"; field = "dashCooldown" },
        @{ test = "utilities_respawn_pressure_protection"; field = "pressure" },
        @{ test = "five_free_utilities_exact_values"; field = "utilities" }
    )
    return $null -eq @($required | Where-Object {
        $observable = $byName[$_.test]
        $null -eq $observable -or $null -eq $observable.PSObject.Properties[$_.field]
    })[0]
}

$requiredSuitePatterns = @(
    'spawnPositions\s*=',
    'position\s*=\s*\{\s*allocation\.position\.X,\s*allocation\.position\.Y,\s*allocation\.position\.Z,?\s*\}',
    'respawn\s*=\s*\{',
    'protectionTicks\s*=\s*after\.spawnProtectionEndTick\s*-\s*respawnTick',
    'loadout\s*=\s*\{\s*before\s*=\s*before\.loadout,\s*after\s*=\s*after\.loadout\s*\}',
    'dashCooldown\s*=\s*\{',
    'pressure\s*=\s*\{',
    'hpPerSecond\s*=\s*pressureHealthDelta\s*/\s*10',
    'utilities\s*=\s*utilities',
    'effect\s*=\s*effect',
    'slowMultiplier\s*=\s*config\.Values\.slowMultiplier',
    'speedMultiplier\s*=\s*config\.Values\.speedMultiplier',
    'deadlineTick\s*=\s*deadlineTick',
    'protectionEndTick\s*=\s*snapshot\.spawnProtectionEndTick'
)

$checks = foreach ($pattern in $requiredSuitePatterns) {
    [ordered]@{
        name = "raw-observable:$pattern"
        passed = $suite -match $pattern
        observable = "MatchSuite return contract contains $pattern"
    }
}
$staleRejected = -not (Test-RawRuntimeRows @($staleReceipt.endTest.results))
$checks += [ordered]@{
    name = "stale-raw-receipt-rejected"
    passed = $staleRejected
    observable = "the prior exact match-happy receipt lacks the new raw observable schema"
}
$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    scenario = "todo13-runtime-raw-values"
    checks = $checks
    failures = @($failed | ForEach-Object { $_.name })
}
$result | ConvertTo-Json -Depth 10
if ($failed.Count -gt 0) { exit 1 }
