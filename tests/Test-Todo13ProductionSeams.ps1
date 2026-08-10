[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$requirements = @(
    [ordered]@{ path = "src/ReplicatedStorage/Shared/Score/RespawnModel.luau"; tokens = @("allocateInitialBatch", "allocateRespawnBatch", "projectRadius") },
    [ordered]@{ path = "src/ReplicatedStorage/Shared/Score/ScoreModel.luau"; tokens = @("recordDamage", "resolveDeath", "rank") },
    [ordered]@{ path = "src/ReplicatedStorage/Shared/Score/UtilityModel.luau"; tokens = @("activate", "applyPressure", "respawn") },
    [ordered]@{ path = "src/ServerScriptService/Services/ScoreService.luau"; tokens = @("RoundService.observeFixedStep", "CombatService") },
    [ordered]@{ path = "tests/match/MatchSuite.luau"; tokens = @("spawn_fallback", "score_ledger", "initial_spawn_batch", "simultaneous_respawn_batch") },
    [ordered]@{ path = "scripts/run-todo13-studio-qa.ps1"; tokens = @("ExecuteMultiplayerTestAsync(6", 'todo13:${Suite}') }
)

$checks = foreach ($requirement in $requirements) {
    $path = Join-Path $root $requirement.path
    $content = if (Test-Path -LiteralPath $path -PathType Leaf) { Get-Content -LiteralPath $path -Raw } else { "" }
    $missing = @($requirement.tokens | Where-Object { -not $content.Contains($_) })
    [ordered]@{
        name = "production-seam:$($requirement.path)"
        passed = (Test-Path -LiteralPath $path -PathType Leaf) -and $missing.Count -eq 0
        observable = "missing=$($missing -join ',')"
    }
}
$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    scenario = "todo13-production-seams"
    checks = $checks
    failures = @($failed | ForEach-Object { $_.name })
}
$result | ConvertTo-Json -Depth 10
if ($failed.Count -gt 0) { exit 1 }
