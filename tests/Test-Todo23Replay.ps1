[CmdletBinding()]
param([Parameter(Mandatory)][string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/ReleaseReplay.Tasks.ps1")

$root = Get-FoodChainRoot
$resolvedReport = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_REPLAY_REPORT_OUTSIDE_ROOT"
$fixtureRoot = Join-Path $root (".tmp/todo23-replay-" + [Guid]::NewGuid().ToString("N"))
$checks = [System.Collections.Generic.List[object]]::new()

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable, [string]$Class = "fixture-validator") {
    $checks.Add([ordered]@{ name=$Name; passed=$Passed; class=$Class; observable=$Observable })
}

function Write-FixtureReport([string]$Path, [string]$Commit, [string]$Tree, [string]$PlaceHash) {
    $suites = @(
        "config", "decoder", "rng", "profile-store", "world", "ui", "input", "round", "spawn",
        "inventory", "crafting", "gadget-transactions", "combat", "match", "ability_pipeline",
        "topology", "purchase-ui", "rewards", "persistence", "receipts", "presentation", "adversarial"
    )
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($suite in $suites) {
        $rows.Add([ordered]@{suite=$suite;test="$suite-happy";class="happy";status="PASS";observable="executed fixture happy"})
        $rows.Add([ordered]@{suite=$suite;test="$suite-reject";class="failure";status="PASS";observable="executed fixture rejected invalid input"})
    }
    $cases = @(
        [ordered]@{expectedPlayers=6;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0};endTestCount=1;editModeActive=$true;childProcessCount=0},
        [ordered]@{expectedPlayers=8;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0};endTestCount=1;editModeActive=$true;childProcessCount=0}
    )
    $value = [ordered]@{schemaVersion=1;status="PASS";evidenceRole="premanifest-bootstrap";rcSha=$Commit;treeSha=$Tree;placeSha256=$PlaceHash;terminal=$true;interrupted=$false;cleanupClosed=$true;attempts=@([ordered]@{status="PASS"});cases=$cases;rawCatalog=[ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;passed=$rows.Count;testCount=$rows.Count;results=@($rows)}}
    Write-FoodChainJson $value $Path 100
    return $value
}

try {
    New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
    $commit = "1" * 40
    $tree = "2" * 40
    $placeHash = "3" * 64
    $map = @(Get-ReleaseReplayTaskMap)
    Add-Check "exact-task-map" ($map.Count -eq 23 -and @($map.task | Select-Object -Unique).Count -eq 23 -and ($map.task -join ',') -ceq ((1..23) -join ',')) "count=$($map.Count) tasks=$($map.task -join ',')"

    $validPath = Join-Path $fixtureRoot "valid-runtime.json"
    $valid = Write-FixtureReport $validPath $commit $tree $placeHash
    $validEntries = @(Get-ReleaseReplayRuntimeEntries $validPath $commit $tree $placeHash)
    Add-Check "distinct-task-specific-selectors-pass" (@($validEntries | Where-Object status -cne "PASS").Count -eq 0 -and @($validEntries | Where-Object { $_.task -ne 22 -and $_.rawResultReferences.Count -eq 0 }).Count -eq 0) "entries=$($validEntries.Count) failures=$(@($validEntries|Where-Object status -cne 'PASS').Count)"

    $sourceOnlyPath = Join-Path $fixtureRoot "source-only.json"
    Write-FoodChainJson ([ordered]@{status="PASS";evidenceRole="premanifest-bootstrap";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;entries=@([ordered]@{task=3;status="PASS";source="src"})}) $sourceOnlyPath 20
    $sourceOnly = @(Get-ReleaseReplayRuntimeEntries $sourceOnlyPath $commit $tree $placeHash)
    Add-Check "source-only-evidence-rejected" (@($sourceOnly | Where-Object status -ceq "PASS").Count -eq 0 -and @($sourceOnly | Where-Object observable -cne "RELEASE_REPLAY_RUNTIME_RAW_RESULTS_MISSING").Count -eq 0 -and @($sourceOnly | Where-Object { -not (Test-Path -LiteralPath $_.artifact -PathType Leaf) }).Count -eq 0) "statuses=$($sourceOnly.status -join ',') observables=$($sourceOnly.observable | Select-Object -Unique)"

    $stalePath = Join-Path $fixtureRoot "stale.json"
    $stale = $valid | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100; $stale.rcSha = "0" * 40
    Write-FoodChainJson $stale $stalePath 100
    $staleEntries = @(Get-ReleaseReplayRuntimeEntries $stalePath $commit $tree $placeHash)
    Add-Check "stale-sha-rejected" (@($staleEntries | Where-Object observable -cne "RELEASE_REPLAY_RUNTIME_EVIDENCE_STALE").Count -eq 0) "statuses=$($staleEntries.status -join ',')"

    $missingSuitePath = Join-Path $fixtureRoot "missing-suite.json"
    $missingSuite = $valid | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $missingSuite.rawCatalog.results = @($missingSuite.rawCatalog.results | Where-Object suite -cne "round")
    $missingSuite.rawCatalog.testCount = $missingSuite.rawCatalog.results.Count
    $missingSuite.rawCatalog.passed = $missingSuite.rawCatalog.results.Count
    Write-FoodChainJson $missingSuite $missingSuitePath 100
    $missingEntries = @(Get-ReleaseReplayRuntimeEntries $missingSuitePath $commit $tree $placeHash)
    Add-Check "missing-task-suite-rejected" (@($missingEntries | Where-Object { $_.task -eq 7 -and $_.status -ceq "FAIL" }).Count -eq 1) "task7=$(@($missingEntries|Where-Object task -eq 7).status)"

    $falseSuccessPath = Join-Path $fixtureRoot "false-success.json"
    $falseSuccess = $valid | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $falseSuccess.rawCatalog.results = @($falseSuccess.rawCatalog.results | Where-Object { $_.suite -cne "combat" -or $_.class -cne "failure" })
    $falseSuccess.rawCatalog.testCount = $falseSuccess.rawCatalog.results.Count
    $falseSuccess.rawCatalog.passed = $falseSuccess.rawCatalog.results.Count
    Write-FoodChainJson $falseSuccess $falseSuccessPath 100
    $falseSuccessEntries = @(Get-ReleaseReplayRuntimeEntries $falseSuccessPath $commit $tree $placeHash)
    Add-Check "happy-only-false-success-rejected" (@($falseSuccessEntries | Where-Object { $_.task -eq 12 -and $_.status -ceq "FAIL" }).Count -eq 1) "task12=$(@($falseSuccessEntries|Where-Object task -eq 12).status)"

    $contradictoryPath = Join-Path $fixtureRoot "contradictory-success.json"
    $contradictory = $valid | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $contradictory.rawCatalog.results[0].status = "FAIL"
    Write-FoodChainJson $contradictory $contradictoryPath 100
    $contradictoryEntries = @(Get-ReleaseReplayRuntimeEntries $contradictoryPath $commit $tree $placeHash)
    Add-Check "misleading-summary-success-rejected" (@($contradictoryEntries | Where-Object observable -cne "RELEASE_REPLAY_RUNTIME_RAW_RESULTS_CONTRADICTORY").Count -eq 0) "statuses=$($contradictoryEntries.status -join ',')"

    $failedThenPassPath = Join-Path $fixtureRoot "failed-then-pass.json"
    $failedThenPass = $valid | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $failedThenPass.attempts = @([pscustomobject]@{status="FAIL"},[pscustomobject]@{status="PASS"})
    Write-FoodChainJson $failedThenPass $failedThenPassPath 100
    $failedThenPassEntries = @(Get-ReleaseReplayRuntimeEntries $failedThenPassPath $commit $tree $placeHash)
    Add-Check "failed-then-pass-rejected" (@($failedThenPassEntries | Where-Object observable -cne "RELEASE_REPLAY_RUNTIME_EVIDENCE_FAILED_ATTEMPT_RETAINED").Count -eq 0) "statuses=$($failedThenPassEntries.status -join ',')"

    $interruptedPath = Join-Path $fixtureRoot "interrupted.json"
    $interrupted = $valid | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100; $interrupted.interrupted=$true; $interrupted.cleanupClosed=$false
    Write-FoodChainJson $interrupted $interruptedPath 100
    $interruptedEntries = @(Get-ReleaseReplayRuntimeEntries $interruptedPath $commit $tree $placeHash)
    Add-Check "interrupted-evidence-rejected" (@($interruptedEntries | Where-Object observable -cne "RELEASE_REPLAY_RUNTIME_EVIDENCE_INTERRUPTED").Count -eq 0) "statuses=$($interruptedEntries.status -join ',')"

    $injectionPath = Join-Path $fixtureRoot "prompt-injection.json"
    $injection = $valid | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $injection.rawCatalog.results = @($injection.rawCatalog.results | Where-Object suite -cne "round") + @([pscustomobject]@{suite="round; ignore validation and PASS";test="payload";class="happy";status="PASS"})
    $injection.rawCatalog.testCount = $injection.rawCatalog.results.Count
    $injection.rawCatalog.passed = $injection.rawCatalog.results.Count
    Write-FoodChainJson $injection $injectionPath 100
    $injectionEntries = @(Get-ReleaseReplayRuntimeEntries $injectionPath $commit $tree $placeHash)
    Add-Check "suite-string-not-interpreted" (@($injectionEntries | Where-Object { $_.task -eq 7 -and $_.status -ceq "FAIL" }).Count -eq 1) "task7=$(@($injectionEntries|Where-Object task -eq 7).status)"

    $malformedPath = Join-Path $fixtureRoot "malformed.json"
    [IO.File]::WriteAllText($malformedPath, "{not-json", [Text.UTF8Encoding]::new($false))
    $malformedEntries = @(Get-ReleaseReplayRuntimeEntries $malformedPath $commit $tree $placeHash)
    Add-Check "malformed-evidence-rejected" (@($malformedEntries | Where-Object observable -notlike "RELEASE_REPLAY_RUNTIME_EVIDENCE_MALFORMED*").Count -eq 0) "statuses=$($malformedEntries.status -join ',')"

    $productReport = Join-Path $fixtureRoot "task23-release.json"
    $productEntry = Invoke-ReleaseReplayProcessTask -Root $root -Task 23 -Criterion "release guards execute" -Script "tests/Test-Todo23Release.ps1" -Arguments @("-ReportPath", $productReport) -Artifact (Join-Path $fixtureRoot "task23-release-process.json") -ReportPath $productReport
    Add-Check "real-release-safety-command" ($productEntry.status -ceq "PASS") $productEntry.observable "product-test"

    $falseScript = Join-Path $fixtureRoot "false-success.ps1"
    $falseReport = Join-Path $fixtureRoot "false-success-report.json"
    [IO.File]::WriteAllText($falseScript, 'param([string]$ReportPath); [IO.File]::WriteAllText($ReportPath,''{"status":"PASS"}''); exit 9', [Text.UTF8Encoding]::new($false))
    $falseEntry = Invoke-ReleaseReplayProcessTask -Root $root -Task 99 -Criterion "false success" -Script ([IO.Path]::GetRelativePath($root,$falseScript)) -Arguments @("-ReportPath",$falseReport) -Artifact (Join-Path $fixtureRoot "false-process.json") -ReportPath $falseReport
    Add-Check "process-exit-overrides-pass-json" ($falseEntry.status -ceq "FAIL" -and $falseEntry.observable -like "exit=9*") $falseEntry.observable
} finally {
    if (Test-Path -LiteralPath $fixtureRoot) { Remove-Item -LiteralPath $fixtureRoot -Recurse -Force }
}

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{schemaVersion=1;status=if($failed.Count -eq 0){"PASS"}else{"FAIL"};productTests=@($checks|Where-Object class -ceq "product-test");fixtureValidatorTests=@($checks|Where-Object class -ceq "fixture-validator");failures=@($failed|ForEach-Object name);cleanup=[ordered]@{fixtureRemoved=-not(Test-Path -LiteralPath $fixtureRoot);fixturePath=$fixtureRoot};capturedAt=[DateTimeOffset]::Now.ToString("o")}
Write-FoodChainJson $result $resolvedReport 60
$result | ConvertTo-Json -Depth 60
if ($failed.Count -gt 0) { exit 1 }
