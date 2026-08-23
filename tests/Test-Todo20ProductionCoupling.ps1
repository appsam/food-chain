[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$pwsh = Join-Path $root ".tools/pwsh/pwsh"
$configPath = Join-Path $root "src/ReplicatedStorage/Shared/Config/Gadgets.luau"
$originalBytes = [IO.File]::ReadAllBytes($configPath)
$runRoot = Join-Path $root (".tmp/todo20-production-coupling-" + [Guid]::NewGuid().ToString("N"))

try {
    $baselineDir = Join-Path $runRoot "baseline"
    & $pwsh -NoProfile -File (Join-Path $root "scripts/qa.ps1") -Suite balance -Seed 7302026 -OutputDir $baselineDir | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TODO20_COUPLING_BASELINE_FAILED" }

    $source = [Text.Encoding]::UTF8.GetString($originalBytes)
    $overtuned = $source.Replace(
        'entry("PushPlate", 45, 3600, { armTicks = 60, pushDistance = 8, damage = 0 })',
        'entry("PushPlate", 45, 3600, { armTicks = 60, pushDistance = 8, damage = 200 })'
    )
    if ($overtuned -ceq $source) { throw "TODO20_COUPLING_FIXTURE_STALE" }
    [IO.File]::WriteAllText($configPath, $overtuned, [Text.UTF8Encoding]::new($false))

    $mutatedDir = Join-Path $runRoot "mutated"
    & $pwsh -NoProfile -File (Join-Path $root "scripts/qa.ps1") -Suite balance -Seed 7302026 -OutputDir $mutatedDir | Out-Null
    if ($LASTEXITCODE -eq 0) {
        throw "TODO20_PRODUCTION_CONFIG_DISCONNECTED: overtuned PushPlate damage still passed"
    }
    $failureText = Get-Content -LiteralPath (Join-Path $mutatedDir "task-20-roblox-food-chain-failure.txt") -Raw
    if (-not $failureText.Contains("PREMIUM_DAMAGE_OVERTUNED")) {
        throw "TODO20_PRODUCTION_CONFIG_DIAGNOSTIC_MISSING"
    }
    [ordered]@{ status = "PASS"; productionMutation = "PushPlate.damage:0->200"; diagnostic = "PREMIUM_DAMAGE_OVERTUNED" } | ConvertTo-Json
} finally {
    [IO.File]::WriteAllBytes($configPath, $originalBytes)
    if (Test-Path -LiteralPath $runRoot) { Remove-Item -LiteralPath $runRoot -Recurse -Force }
}
