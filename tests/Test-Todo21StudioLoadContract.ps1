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
$rejectedStudioLoadCommit = "e740f02357993e5b1f9700447c077b4bc9ba42ce"
$oldSuite = (& git -C $root show "${rejectedStudioLoadCommit}:tests/security/AdversarialSuite.luau" 2>$null | Out-String)
$load = Get-Content -LiteralPath (Join-Path $root "scripts/AdversarialLoad.ps1") -Raw
$runner = Get-Content -LiteralPath (Join-Path $root "scripts/run-todo21-studio-load.ps1") -Raw
$qa = Get-Content -LiteralPath (Join-Path $root "scripts/qa.ps1") -Raw
$open = Get-Content -LiteralPath (Join-Path $root "scripts/open-studio.ps1") -Raw
$suite = Get-Content -LiteralPath (Join-Path $root "tests/security/AdversarialSuite.luau") -Raw
$testRunner = Get-Content -LiteralPath (Join-Path $root "tests/TestRunner.server.luau") -Raw
. (Join-Path $root "scripts/Todo21.AdversarialReport.ps1")

$remoteCalls = [ordered]@{}
foreach ($remoteName in @(
    "FoodChainInputIntent", "FoodChainRoundIntent", "FoodChainCompassRequest",
    "FoodChainTodo9InventoryIntent", "FoodChainCraftChoice", "FoodChainCraftRequest",
    "FoodChainCraftCancel", "FoodChainGadgetClientReady", "FoodChainGadgetRequest",
    "FoodChainCombatClientReady", "FoodChainCombatScenarioControl", "FoodChainCombatMetrics"
)) { $remoteCalls[$remoteName] = 1 }
$metricFixture = 1..12 | ForEach-Object { [ordered]@{ name = "metric-$_"; raw = [double[]](1..1800); samples = 1800; minimumSamples = 1000; diagnostic = $null } }
$rateKeys = [ordered]@{}
$sequenceKeys = [ordered]@{}
foreach ($principalId in 2100001..2100012) { $rateKeys[[string]$principalId] = 1; $sequenceKeys[[string]$principalId] = 1 }
$reportFixture = [ordered]@{
    schemaVersion = 3
    configuration = [ordered]@{ players = 12; launchedClients = 1; warmupSeconds = 60; minutes = 30; latencyMs = @(50, 150) }
    witnesses = [ordered]@{ handlerCalls = 1; backendReads = 1; backendUpdates = 1; receiptCalls = 1; receiptGranted = 1 }
    productionCallbacks = [ordered]@{ callbackCount = 12; allCallbacksObserved = $true; remoteCalls = $remoteCalls }
    syntheticPrincipals = [ordered]@{ ids = @(2100001..2100012); distinctIds = 12; rateKeys = $rateKeys; sequenceKeys = $sequenceKeys; transactionKeys = @(2100001..2100012) }
    metrics = $metricFixture
    failures = @()
}
$validReportAccepted = $true
try { Assert-Todo21StudioReport -Report $reportFixture } catch { $validReportAccepted = $false }
$reportFixture.configuration.launchedClients = 12
$unsupportedClientsRejected = $false
try { Assert-Todo21StudioReport -Report $reportFixture } catch { $unsupportedClientsRejected = $_.Exception.Message -ceq "ADVERSARIAL_UNSUPPORTED_CLIENT_COUNT:12" }
$reportFixture.configuration.launchedClients = 1
$reportFixture.productionCallbacks.remoteCalls.FoodChainCombatMetrics = 0
$missingCallbackRejected = $false
try { Assert-Todo21StudioReport -Report $reportFixture } catch { $missingCallbackRejected = $_.Exception.Message -ceq "ADVERSARIAL_PRODUCTION_CALLBACK_MISSING:FoodChainCombatMetrics" }
$reportFixture.productionCallbacks.remoteCalls.FoodChainCombatMetrics = 1
$reportFixture.failures = @("metric-1:ZERO_DENOMINATOR")
$reportFixture.metrics[0].raw = @()
$reportFixture.metrics[0].samples = 0
$reportFixture.metrics[0].diagnostic = "metric-1:ZERO_DENOMINATOR"
$namedZeroDenominatorAccepted = $true
try { Assert-Todo21StudioReport -Report $reportFixture } catch { $namedZeroDenominatorAccepted = $false }
$reportFixture.metrics[0].diagnostic = $null
$unnamedZeroDenominatorRejected = $false
try { Assert-Todo21StudioReport -Report $reportFixture } catch { $unnamedZeroDenominatorRejected = $_.Exception.Message -ceq "ADVERSARIAL_SAMPLE_COUNT_INVALID:metric-1" }
$reportFixture.failures = @("phase_deadlock:PHASE_DEADLOCK")
foreach ($metric in $reportFixture.metrics) {
    $metric.raw = [double[]](1..500)
    $metric.samples = 500
    $metric.diagnostic = "$($metric.name):MISSING_SAMPLE expected=1800 actual=500"
}
$namedDeadlockAccepted = $true
try { Assert-Todo21StudioReport -Report $reportFixture } catch { $namedDeadlockAccepted = $false }

Add-Check "pin-task1-open-studio" ($open -match 'bootstrap-smoke\.rbxlx' -and $open -match 'task-1') "Task1 path/lane remains present"
Add-Check "red-old-arithmetic-oracle" ($oldLoad -match 'Get-DeterministicValue' -and $oldLoad -notmatch 'StudioTestService|Invoke-RobloxMcp') "prior committed CLI generated nominal samples and had zero Studio invocation"
Add-Check "red-old-derived-studio-samples" ($oldSuite -match 'acceptedThisTick \* 0\.04' -and $oldSuite -match '100 \+ frameMs' -and $oldSuite -notmatch 'invokeRemoteIngressForStudioTests') "committed Studio suite derived nominal telemetry and bypassed shared production callbacks"
Add-Check "green-thin-loader" ($load -match 'run-todo21-studio-load\.ps1' -and $load -notmatch 'Get-DeterministicValue|nominal') "public loader delegates without synthesizing values"
Add-Check "red-unsupported-twelve-client-runner" ($unsupportedClientsRejected -and $runner -notmatch 'ExecuteMultiplayerTestAsync\(12' -and $suite -notmatch 'waitForPlayers\(principalCount\)') "executable validator rejects 12 launched clients and Todo21 does not exceed Studio's eight-client limit"
Add-Check "green-studio-execution" ($runner -match 'ExecuteMultiplayerTestAsync\(1' -and $runner -match 'Invoke-RobloxMcp\.ps1') "runner executes the synthetic-principal server suite with one supported Studio client"
Add-Check "green-synthetic-principal-behavior" ($validReportAccepted -and $suite -match 'syntheticPrincipals' -and $suite -match 'distinctIds = #principals') "executable schema and suite bind exactly 12 distinct synthetic principal IDs without 12 real clients"
Add-Check "green-production-witness-gates" ($runner -match 'ADVERSARIAL_PRODUCTION_WITNESS_MISSING' -and $runner -match 'ADVERSARIAL_PRODUCTION_CALLBACK_MISSING' -and $suite -match 'DataService\.new' -and $suite -match 'processReceipt') "handler/backend/receipt and every production callback witness are mandatory"
Add-Check "green-report-schema-behavior" ($validReportAccepted -and $missingCallbackRejected -and $namedZeroDenominatorAccepted -and $unnamedZeroDenominatorRejected -and $namedDeadlockAccepted) "valid=$validReportAccepted missingCallback=$missingCallbackRejected namedZero=$namedZeroDenominatorAccepted unnamedZeroRejected=$unnamedZeroDenominatorRejected namedDeadlock=$namedDeadlockAccepted"
Add-Check "green-all-production-callbacks" (([regex]::Matches($suite, 'invokeRemoteIngressForStudioTests')).Count -ge 12 -and $suite -match 'callbackCount = #remotes') "all 12 remote requests execute the six services shared production callback implementations"
Add-Check "green-runtime-frame-memory" ($suite -match 'os\.clock\(\) - tickStarted' -and $suite -match 'GetMemoryUsageMbForTag' -and $suite -match 'GetTotalMemoryUsageMb' -and $suite -notmatch 'acceptedThisTick \* 0\.04') "frame and memory observations come from runtime instrumentation"
Add-Check "green-runtime-network-scheduler" ($suite -match 'requestBytes, responseBytes = bytes\(request\), bytes\(witness\)' -and $suite -match 'completed = tick \* 1000 \+ latency \+ callMs' -and $suite -notmatch '100 \+ frameMs|300 \+ frameMs') "wire bytes and completion timestamps drive network, acknowledgement, and convergence samples"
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
