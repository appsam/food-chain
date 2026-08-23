[CmdletBinding()]
param([string]$EvidencePath = ".omo/evidence/todo21-repair/studio-load/pin-red-green-contract.json")

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

$oldLoad = ""
foreach ($revision in @(& git -C $root rev-list --all -- scripts/AdversarialLoad.ps1)) {
    $candidate = (& git -C $root show "${revision}:scripts/AdversarialLoad.ps1" 2>$null | Out-String)
    if ($candidate -match 'Get-DeterministicValue') { $oldLoad = $candidate; break }
}
$load = Get-Content -LiteralPath (Join-Path $root "scripts/AdversarialLoad.ps1") -Raw
$runner = Get-Content -LiteralPath (Join-Path $root "scripts/run-todo21-studio-load.ps1") -Raw
$qa = Get-Content -LiteralPath (Join-Path $root "scripts/qa.ps1") -Raw
$open = Get-Content -LiteralPath (Join-Path $root "scripts/open-studio.ps1") -Raw
$suite = Get-Content -LiteralPath (Join-Path $root "tests/security/AdversarialSuite.luau") -Raw
$testRunner = Get-Content -LiteralPath (Join-Path $root "tests/TestRunner.server.luau") -Raw

Add-Check "pin-task1-open-studio" ($open -match 'bootstrap-smoke\.rbxlx' -and $open -match 'task-1') "Task1 path/lane remains present"
Add-Check "red-old-arithmetic-oracle" ($oldLoad -match 'Get-DeterministicValue' -and $oldLoad -notmatch 'StudioTestService|Invoke-RobloxMcp') "prior committed revision generated nominal samples and had zero Studio invocation"
Add-Check "green-thin-loader" ($load -match 'run-todo21-studio-load\.ps1' -and $load -notmatch 'Get-DeterministicValue|nominal') "public loader delegates without synthesizing values"
Add-Check "green-studio-execution" ($runner -match 'ExecuteMultiplayerTestAsync' -and $runner -match 'Invoke-RobloxMcp\.ps1') "runner executes through exact selected Studio"
Add-Check "green-production-witness-gates" ($runner -match 'ADVERSARIAL_PRODUCTION_WITNESS_MISSING' -and $suite -match 'InputService\.newHarness' -and $suite -match 'DataService\.new' -and $suite -match 'processReceipt') "handler/backend/receipt witnesses are mandatory"
Add-Check "green-raw-series" ($suite -match 'raw = samples' -and $runner -match 'RAW_PARSED_MISMATCH' -and $runner -match 'studio-server-samples\.json') "raw samples are imported and independently recomputed"
Add-Check "green-exact-binding" ($runner -match 'BootstrapBuildBinding' -and $runner -match 'placeSha256' -and $runner -match 'studioId') "commit/tree/place/Studio identity bound"
Add-Check "green-public-surface" ($qa -match 'AdversarialLoad\.ps1' -and $qa -match 'Players' -and $qa -match 'WarmupSeconds' -and $qa -match 'Minutes' -and $qa -match 'Latency') "qa adversarial surface preserved"
Add-Check "green-suite-registration" ($testRunner -match 'todo21:' -and $testRunner -match 'AdversarialSuite') "Todo21 exact-identity suite registered"
Add-Check "green-task1-compatible-open" ($open -match '\$task1' -and $open -match 'bootstrap-smoke\.binding\.json' -and $open -match '\$task21' -and $open -match 'food-chain\.rbxlx') "Task1 route preserved and Task21 route added"

$failed = @($checks | Where-Object { -not $_.passed })
$report = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    commit = (& git -C $root rev-parse HEAD).Trim()
    scenarios = @($checks)
    failures = @($failed | ForEach-Object { $_.name })
}
$resolvedEvidence = Assert-FoodChainDescendant -Root $root -Path $EvidencePath -FailureName "TODO21_CONTRACT_EVIDENCE_OUTSIDE_ROOT"
Write-FoodChainJson -Value $report -Path $resolvedEvidence -Depth 20
$report | ConvertTo-Json -Depth 20
if ($failed.Count -gt 0) { exit 1 }
