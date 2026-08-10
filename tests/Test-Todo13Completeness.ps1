[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

$files = @(
    "src/ReplicatedStorage/Shared/Score/RespawnModel.luau",
    "src/ReplicatedStorage/Shared/Score/ScoreModel.luau",
    "src/ReplicatedStorage/Shared/Score/UtilityModel.luau",
    "src/ServerScriptService/Services/ScoreService.luau",
    "src/ServerScriptService/World/ArenaSpawnQuery.luau",
    "tests/match/MatchSuite.luau",
    "tests/bootstrap/Todo13MatchStudioClient.client.luau",
    "scripts/run-todo13-studio-qa.ps1"
)
$missing = @($files | Where-Object { -not (Test-Path -LiteralPath (Join-Path $root $_) -PathType Leaf) })
$runner = Get-Content -LiteralPath (Join-Path $root "scripts/run-todo13-studio-qa.ps1") -Raw
$project = Get-Content -LiteralPath (Join-Path $root "default.project.json") -Raw
$testRunner = Get-Content -LiteralPath (Join-Path $root "tests/TestRunner.server.luau") -Raw
$checks = @(
    [ordered]@{ name = "todo13-files"; passed = $missing.Count -eq 0; observable = "missing=$($missing -join ',')" },
    [ordered]@{ name = "six-client-runner"; passed = $runner.Contains("ExecuteMultiplayerTestAsync(6") -and $runner.Contains("TODO13_QA_TRACKED_SOURCE_DIRTY"); observable = "exact six-client committed-place guard" },
    [ordered]@{ name = "project-mapping"; passed = $project.Contains('"Match"') -and $project.Contains('"Todo13MatchStudioClient"'); observable = "match suite and client mapped" },
    [ordered]@{ name = "test-runner-routing"; passed = $testRunner.Contains('"todo13:"') -and $testRunner.Contains('name = "match"'); observable = "todo13 identity and suite routing" }
)
$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{ schemaVersion = 1; status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }; checks = $checks; failures = @($failed | ForEach-Object { $_.name }) }
$result | ConvertTo-Json -Depth 10
if ($failed.Count -gt 0) { exit 1 }
