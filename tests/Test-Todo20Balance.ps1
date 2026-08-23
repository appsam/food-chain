[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$pwsh = Join-Path $root ".tools/pwsh/pwsh"
$runRoot = Join-Path $root (".tmp/todo20-contract-" + [Guid]::NewGuid().ToString("N"))
try {
    $first = Join-Path $runRoot "first"
    $second = Join-Path $runRoot "second"
    & $pwsh -NoProfile -File (Join-Path $root "scripts/qa.ps1") -Suite balance -Seed 7302026 -OutputDir $first | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TODO20_HAPPY_FAILED" }
    & $pwsh -NoProfile -File (Join-Path $root "scripts/qa.ps1") -Suite balance -Seed 7302026 -OutputDir $second | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TODO20_REPEAT_FAILED" }
    $firstBytes = [IO.File]::ReadAllBytes((Join-Path $first "task-20-roblox-food-chain.json"))
    $secondBytes = [IO.File]::ReadAllBytes((Join-Path $second "task-20-roblox-food-chain.json"))
    if (-not [Linq.Enumerable]::SequenceEqual($firstBytes, $secondBytes)) { throw "TODO20_NONDETERMINISTIC" }
    $report = Get-Content -LiteralPath (Join-Path $first "task-20-roblox-food-chain.json") -Raw | ConvertFrom-Json
    if ($report.status -cne "PASS" -or $report.activePairCount -ne 45 -or $report.utilityCountPerPair -ne 5 -or $report.scenarioCount -ne 225 -or $report.gadgetExperimentCount -ne 4 -or $report.seedCountPerGadget -ne 10000) { throw "TODO20_COVERAGE_INVALID" }
    if ($report.productionConfig.sources.Count -lt 7 -or $report.productionConfig.aggregateSha256.Length -ne 64) { throw "TODO20_PRODUCTION_CONFIG_UNBOUND" }
    foreach ($gate in $report.gates) {
        if (-not $gate.passed -or $null -eq $gate.value) { throw "TODO20_COMPUTED_GATE_INVALID:$($gate.name)" }
    }
    & $pwsh -NoProfile -File (Join-Path $root "scripts/BalanceSimulation.ps1") -Seed 7302026 -ExpectedSeed 1 -OutputDir (Join-Path $runRoot "stale-seed") 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { throw "TODO20_STALE_SEED_ACCEPTED" }
    $report.seed = 1
    $staleReport = Join-Path $runRoot "stale-report.json"
    $report | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $staleReport -Encoding utf8NoBOM
    & $pwsh -NoProfile -File (Join-Path $root "scripts/BalanceSimulation.ps1") -Seed 7302026 -VerifyReportPath $staleReport -OutputDir (Join-Path $runRoot "stale-report-output") 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { throw "TODO20_STALE_REPORT_ACCEPTED" }
    $failure = Join-Path $runRoot "failure"
    & $pwsh -NoProfile -File (Join-Path $root "scripts/qa.ps1") -Suite balance -Seed 7302026 -Inject overtuned_premium_gadget,pii_field,zero_denominator -OutputDir $failure | Out-Null
    if ($LASTEXITCODE -eq 0) { throw "TODO20_FAILURE_LANE_PASSED" }
    $failureText = Get-Content -LiteralPath (Join-Path $failure "task-20-roblox-food-chain-failure.txt") -Raw
    foreach ($marker in @("PREMIUM_DAMAGE_OVERTUNED", "ANALYTICS_PII_FIELD", "ZERO_DENOMINATOR")) {
        if (-not $failureText.Contains($marker)) { throw "TODO20_DIAGNOSTIC_MISSING:$marker" }
    }
    [ordered]@{ status = "PASS"; deterministicBytes = $firstBytes.Length; activePairs = 45; utilitiesPerPair = 5; gadgets = 4; seedsPerGadget = 10000; failureDiagnostics = 3 } | ConvertTo-Json
} finally {
    if (Test-Path -LiteralPath $runRoot) { Remove-Item -LiteralPath $runRoot -Recurse -Force }
}
