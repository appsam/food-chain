[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Release.Common.ps1")

$root = Get-FoodChainRoot
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$checks = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) { $checks.Add([ordered]@{name=$Name;passed=$Passed;observable=$Observable}) }
function Expect-Failure([string]$Name, [scriptblock]$Action, [string]$Token) {
    $message = ""
    try { & $Action } catch { $message = $_.Exception.Message }
    Add-Check $Name ($message.Contains($Token)) "expected=$Token actual=$message"
}
function New-RuntimeWitnesses {
    $witnesses = [System.Collections.Generic.List[object]]::new()
    foreach ($device in @("desktop", "gamepad", "phone", "tablet")) {
        foreach ($latency in @(50, 150)) {
            $witnesses.Add([ordered]@{device=$device;latencyMs=$latency;status="PASS";runtimeWitnessed=$true;result=[ordered]@{status="FOOD_CHAIN_TESTS_OK";device=$device;latencyMs=$latency;runtimeWitnessed=$true;failed=0;testCount=1}})
        }
    }
    return @($witnesses)
}
function New-TargetedWitnesses {
    $witnesses = [System.Collections.Generic.List[object]]::new()
    foreach ($route in @(Get-StudioCatalogRouteDefinitions)) {
        $profiles = @($route.profiles)
        if ($profiles.Count -eq 0) { $profiles = @([string]::Empty) }
        foreach ($profileValue in $profiles) {
            $profile = [string]$profileValue
            $result = [ordered]@{
                status="FOOD_CHAIN_TESTS_OK";failed=0;testCount=1;runtimeWitnessed=$true;device=if($profile.Length -gt 0){$profile}else{$null}
                results=@([ordered]@{test=$route.test;suite=$route.suite;class=$route.mode;status="PASS"})
            }
            $profileSuffix = if($profile.Length -gt 0){":$profile"}else{""}
            $argument = "$($route.prefix):$($route.suite):$($route.mode):7302026:$($route.test):$commit`:$tree`:$('a' * 64):123:$commit.$tree.$('a' * 64).123$profileSuffix"
            $capture = [ordered]@{testArgument=$argument;launchedPlayers=$route.players;processSeconds=1;cleanupSeconds=1;editModeActive=$true;childProcessCount=0;terminalStatus="FOOD_CHAIN_TESTS_OK";terminalResultCount=1;result=$result}
            $witnesses.Add([ordered]@{
                test=$route.test;suite=$route.suite;mode=$route.mode;expectedPlayers=$route.players;profile=if($profile.Length -gt 0){$profile}else{$null}
                status="PASS";runtimeWitnessed=$true;networkProfile=if($profile.Length -gt 0){[ordered]@{readbackMatched=$true}}else{$null};capture=$capture;result=$result
            })
        }
    }
    return @($witnesses)
}
function New-Report([object[]]$Results, [object[]]$Entries, [object[]]$Witnesses = (New-RuntimeWitnesses), [object[]]$TargetedWitnesses = (New-TargetedWitnesses)) {
    return [ordered]@{
        status="PASS";evidenceRole="candidate-catalog";rcSha=$commit;treeSha=$tree;placeSha256=("a" * 64)
        catalogRoutingSchema=1;targetedRuntimeWitnesses=$TargetedWitnesses
        cases=@([ordered]@{expectedPlayers=6;processSeconds=1;result=[ordered]@{projectErrors=0}},[ordered]@{expectedPlayers=8;processSeconds=1;result=[ordered]@{projectErrors=0}})
        rawCatalog=[ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;testCount=$Results.Count;results=$Results}
        catalogEntries=$Entries
        runtimeWitnesses=$Witnesses
    } | ConvertTo-Json -Depth 40 | ConvertFrom-Json -Depth 40
}

$catalogNames = @("gadgets","recipes","abilities","utilities","combat_trade_rewind","transition_atomic","ability_pipeline","spawn_fallback","score_ledger","persistence","receipts","reconnect","late-join","localization","accessibility","console","performance","critical-injections")
$validResults = @(
    [ordered]@{suite="gadget-transactions";test="gadget";class="happy";status="PASS"},
    [ordered]@{suite="crafting";test="recipe";class="happy";status="PASS"},
    [ordered]@{suite="ability_pipeline";test="ability";class="happy";status="PASS"},
    [ordered]@{suite="match";test="utilities";class="happy";status="PASS"},
    [ordered]@{suite="combat";test="combat-trade-rewind-current-veto-and-ledger-expiry";class="happy";status="PASS"},
    [ordered]@{suite="match";test="phase-transition";class="happy";status="PASS"},
    [ordered]@{suite="match";test="spawn_fallback";class="happy";status="PASS"},
    [ordered]@{suite="match";test="score_ledger";class="happy";status="PASS"},
    [ordered]@{suite="persistence";test="save";class="happy";status="PASS"},
    [ordered]@{suite="receipts";test="receipt";class="happy";status="PASS"},
    [ordered]@{suite="match";test="player-reconnect";class="happy";status="PASS"},
    [ordered]@{suite="match";test="late-join";class="happy";status="PASS"},
    [ordered]@{suite="match";test="localization";class="happy";status="PASS"},
    [ordered]@{suite="match";test="accessibility";class="happy";status="PASS"},
    [ordered]@{suite="match";test="performance-budget";class="happy";status="PASS"},
    [ordered]@{suite="adversarial";test="critical";class="failure";status="PASS"}
)
$validIndexes = @{gadgets=0;recipes=1;abilities=2;utilities=3;combat_trade_rewind=4;transition_atomic=5;ability_pipeline=2;spawn_fallback=6;score_ledger=7;persistence=8;receipts=9;reconnect=10;"late-join"=11;localization=12;accessibility=13;performance=14;"critical-injections"=15}
$validEntries = @($catalogNames | ForEach-Object {
    if ($_ -ceq "console") { return [ordered]@{name=$_;status="PASS";rawResultIndexes=@()} }
    return [ordered]@{name=$_;status="PASS";rawResultIndexes=@($validIndexes[$_])}
})
$validReport = New-Report $validResults $validEntries
$validAccepted = $true
try { Assert-StudioCatalogEvidence -Report $validReport -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } catch { $validAccepted = $false }
Add-Check "runner-mapping-overlap-accepted" $validAccepted "ability_pipeline raw result is legitimately reused by abilities and ability_pipeline"

$missingSchema = New-Report $validResults $validEntries
$missingSchema.PSObject.Properties.Remove("catalogRoutingSchema")
Expect-Failure "missing-catalog-routing-schema-refused" { Assert-StudioCatalogEvidence -Report $missingSchema -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_ROUTING_SCHEMA_INVALID"
$unknownSchema = New-Report $validResults $validEntries
$unknownSchema.catalogRoutingSchema = 2
Expect-Failure "unknown-catalog-routing-schema-refused" { Assert-StudioCatalogEvidence -Report $unknownSchema -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_ROUTING_SCHEMA_INVALID"
$missingTargetedProperty = New-Report $validResults $validEntries
$missingTargetedProperty.PSObject.Properties.Remove("targetedRuntimeWitnesses")
Expect-Failure "missing-targeted-witness-property-refused" { Assert-StudioCatalogEvidence -Report $missingTargetedProperty -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_REQUIRED_FIELD_MISSING:targetedRuntimeWitnesses"

$missingTargeted = @((New-TargetedWitnesses) | Select-Object -Skip 1)
Expect-Failure "missing-targeted-route-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries (New-RuntimeWitnesses) $missingTargeted) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_TARGETED_ROUTE_MISSING"
$duplicateTargeted = @((New-TargetedWitnesses) + @((New-TargetedWitnesses)[0]))
Expect-Failure "duplicate-targeted-route-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries (New-RuntimeWitnesses) $duplicateTargeted) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_TARGETED_ROUTE_MISSING"
$misleadingTargeted = New-TargetedWitnesses
$misleadingTargeted[0].result.results[0].test = "misleading-aggregate-pass"
Expect-Failure "misleading-targeted-pass-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries (New-RuntimeWitnesses) $misleadingTargeted) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_TARGETED_ROUTE_INVALID"
$dirtyCleanupTargeted = New-TargetedWitnesses
$dirtyCleanupTargeted[0].capture.childProcessCount = 1
Expect-Failure "targeted-owned-child-cleanup-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries (New-RuntimeWitnesses) $dirtyCleanupTargeted) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_TARGETED_ROUTE_INVALID"
$wrongCountTargeted = New-TargetedWitnesses
$wrongCountTargeted[0].capture.launchedPlayers = 6
$wrongCountTargeted[0].capture.terminalResultCount = 0
Expect-Failure "targeted-launch-and-terminal-count-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries (New-RuntimeWitnesses) $wrongCountTargeted) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_TARGETED_ROUTE_INVALID"
$nonFiniteTargeted = New-TargetedWitnesses
$nonFiniteTargeted[0].capture.cleanupSeconds = [double]::NaN
Expect-Failure "targeted-nonfinite-cleanup-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries (New-RuntimeWitnesses) $nonFiniteTargeted) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_TARGETED_ROUTE_INVALID"

$missingWitness = @((New-RuntimeWitnesses) | Where-Object { -not ($_.device -ceq "tablet" -and $_.latencyMs -eq 150) })
Expect-Failure "missing-runtime-coordinate-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries $missingWitness) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_RUNTIME_MATRIX"
$duplicateWitness = @((New-RuntimeWitnesses) + @([ordered]@{device="desktop";latencyMs=50;status="PASS";runtimeWitnessed=$true;result=[ordered]@{status="FOOD_CHAIN_TESTS_OK";device="desktop";latencyMs=50;runtimeWitnessed=$true;failed=0;testCount=1}}))
Expect-Failure "duplicate-runtime-coordinate-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries $duplicateWitness) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_RUNTIME_MATRIX"
$mislabeledWitness = New-RuntimeWitnesses
$mislabeledWitness[0].result.device = "phone"
Expect-Failure "mislabeled-runtime-coordinate-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries $mislabeledWitness) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_RUNTIME_WITNESS"
$failedWitness = New-RuntimeWitnesses
$failedWitness[0].status = "FAIL"
Expect-Failure "failed-runtime-coordinate-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $validEntries $failedWitness) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_RUNTIME_WITNESS"

$wrongResult = @([ordered]@{suite="not-a-real-category";test="unrelated";class="happy";status="PASS"})
$wrongEntries = @($catalogNames | ForEach-Object {
    if ($_ -ceq "console") { return [ordered]@{name=$_;status="PASS";rawResultIndexes=@()} }
    return [ordered]@{name=$_;status="PASS";rawResultIndexes=@(0)}
})
$wrongReport = New-Report $wrongResult $wrongEntries
Expect-Failure "wrong-category-reused-index-refused" { Assert-StudioCatalogEvidence -Report $wrongReport -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_SOURCE_INELIGIBLE"
$missingEntries = @($validEntries | Where-Object { $_.name -cne "performance" })
Expect-Failure "missing-category-refused" { Assert-StudioCatalogEvidence -Report (New-Report $validResults $missingEntries) -Commit $commit -TreeSha $tree -PlaceSha256 ("a" * 64) } "RELEASE_STUDIO_CATALOG_ENTRY_COUNT_INVALID"

$fixtureRoot = Join-Path $root ".tmp/task23-catalog-guard-$([Guid]::NewGuid().ToString('N'))"
try {
    $candidate = Join-Path $fixtureRoot "studio-candidate"
    New-Item -ItemType Directory -Path $candidate -Force | Out-Null
    $candidateBuild = Join-Path $candidate "food-chain.rbxlx"
    $identityPath = Join-Path $candidate "identity.json"
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes("candidate-bytes")
    [IO.File]::WriteAllBytes($candidateBuild, $bytes)
    $identity = [ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;lane="task-23";placeSha256=Get-FoodChainSha256 $candidateBuild;placeBytes=$bytes.Length;manifestPresent=$false;isFrozenCandidate=$false}
    Write-FoodChainJson $identity $identityPath 20
    Set-ReleaseReadOnly $candidateBuild
    Expect-Failure "mutable-identity-refused" { Assert-StudioCandidateIdentity -CandidatePath $candidateBuild -Commit $commit -TreeSha $tree | Out-Null } "RELEASE_CANDIDATE_WRITABLE"
    Set-ReleaseReadOnly $identityPath
    Expect-Failure "mutable-candidate-directory-refused" { Assert-StudioCandidateIdentity -CandidatePath $candidateBuild -Commit $commit -TreeSha $tree | Out-Null } "RELEASE_CANDIDATE_DIRECTORY_WRITABLE"
    Set-ReleaseReadOnly $candidate -Directory
    $normal = Assert-StudioCandidateIdentity -CandidatePath $candidateBuild -Commit $commit -TreeSha $tree
    $normalPreserved = ([Convert]::ToBase64String([IO.File]::ReadAllBytes($candidateBuild)) -ceq [Convert]::ToBase64String($bytes)) -and $normal.placeSha256 -ceq (Get-FoodChainSha256 $candidateBuild) -and (Test-Path -LiteralPath $identityPath -PathType Leaf)
    Add-Check "immutable-candidate-bytes-identity-path-preserved" $normalPreserved "candidate bytes/hash and identity.json path retained after immutable validation"
} finally {
    if (Test-Path -LiteralPath $fixtureRoot) {
        if ($IsWindows) { & icacls.exe $fixtureRoot /reset /T /C | Out-Null } else { & chmod -R u+w $fixtureRoot }
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
    }
}

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{schemaVersion=1;status=if($failed.Count -eq 0){"PASS"}else{"FAIL"};rcSha=$commit;lane="task-23";checks=@($checks);failures=@($failed|ForEach-Object{$_.name});capturedAt=[DateTimeOffset]::Now.ToString("o")}
if ($ReportPath) { Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_REPORT_OUTSIDE_ROOT") 40 }
$result | ConvertTo-Json -Depth 40
if ($failed.Count -gt 0) { exit 1 }
