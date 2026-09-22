[CmdletBinding()]
param(
    [ValidateSet("Enforce", "Pin")][string]$Mode = "Enforce",
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Release.Common.ps1")
. (Join-Path $PSScriptRoot "StudioCatalogEvidenceFixture.Common.ps1")

$root = Get-FoodChainRoot
if ([string]::IsNullOrWhiteSpace($ReportPath)) {
    $ReportPath = Join-Path $root ".omo/evidence/task23-clean-source-resume/green/Test-ReleaseCleanSource.json"
}
$report = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "RELEASE_CLEAN_SOURCE_REPORT_OUTSIDE_ROOT"
$checks = [System.Collections.Generic.List[object]]::new()
$commands = [System.Collections.Generic.List[object]]::new()

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name=$Name; passed=$Passed; observable=$Observable })
}

function Invoke-ReleaseCommand {
    param([string]$FixtureRoot, [string]$Action, [hashtable]$Arguments)

    $command = Join-Path $FixtureRoot "scripts/release.ps1"
    $parameters = @("-Action", $Action, "-Commit", ((& git -C $FixtureRoot rev-parse HEAD).Trim()))
    foreach ($name in @($Arguments.Keys | Sort-Object)) { $parameters += @("-$name", [string]$Arguments[$name]) }
    $stdout = ""
    $failure = ""
    try { $stdout = (& $command -Action $Action -Commit $parameters[3] @Arguments | Out-String).Trim() } catch { $failure = $_.Exception.Message }
    $record = [ordered]@{
        invocation = "pwsh -NoProfile -File scripts/release.ps1 " + ($parameters -join " ")
        action = $Action
        exitCode = if ($failure) { 1 } else { 0 }
        stdout = $stdout
        failure = $failure
    }
    $commands.Add($record)
    return $record
}

function New-ReleaseFixture {
    $fixture = Join-Path $root (".tmp/release-clean-source-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $fixture -Force | Out-Null
    foreach ($directory in @("scripts", "config", "src/ReplicatedStorage/Shared/Net")) { New-Item -ItemType Directory -Path (Join-Path $fixture $directory) -Force | Out-Null }
    foreach ($script in @("Bootstrap.Common.ps1", "Project.Common.ps1", "Release.Common.ps1", "release.ps1")) {
        Copy-Item -LiteralPath (Join-Path $root "scripts/$script") -Destination (Join-Path $fixture "scripts/$script")
    }
    foreach ($config in @("release.json", "user-qa-checklist.json")) {
        Copy-Item -LiteralPath (Join-Path $root "config/$config") -Destination (Join-Path $fixture "config/$config")
    }
    Copy-Item -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Net/StudioCatalogRouting.luau") -Destination (Join-Path $fixture "src/ReplicatedStorage/Shared/Net/StudioCatalogRouting.luau")
    [IO.File]::WriteAllText((Join-Path $fixture ".gitignore"), "build/`nevidence/`n", [Text.UTF8Encoding]::new($false))
    & git -C $fixture init --quiet
    & git -C $fixture config user.email "release-clean-source@example.invalid"
    & git -C $fixture config user.name "Release Clean Source Test"
    & git -C $fixture add .
    & git -C $fixture commit --quiet -m "fixture"
    return $fixture
}

function New-ValidGenerateInputs {
    param([string]$FixtureRoot)

    . (Join-Path $FixtureRoot "scripts/Project.Common.ps1")
    $commit = (& git -C $FixtureRoot rev-parse HEAD).Trim()
    $tree = (& git -C $FixtureRoot rev-parse 'HEAD^{tree}').Trim()
    $evidence = Join-Path $FixtureRoot "evidence"
    $buildDirectory = Join-Path $FixtureRoot "build"
    New-Item -ItemType Directory -Path $evidence, $buildDirectory -Force | Out-Null
    $build = Join-Path $buildDirectory "food-chain.rbxlx"
    [IO.File]::WriteAllText($build, '<roblox version="4"/>', [Text.UTF8Encoding]::new($false))
    $buildHash = Get-FoodChainSha256 $build

    $positive = [System.Collections.Generic.List[object]]::new()
    $negative = [System.Collections.Generic.List[object]]::new()
    foreach ($task in 1..23) {
        $positiveArtifact = Join-Path $evidence ("positive-{0:D2}.txt" -f $task)
        $negativeArtifact = Join-Path $evidence ("negative-{0:D2}.txt" -f $task)
        [IO.File]::WriteAllText($positiveArtifact, "positive-$task", [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText($negativeArtifact, "negative-$task", [Text.UTF8Encoding]::new($false))
        $positive.Add([ordered]@{task=$task;status="PASS";criterion="fixture";invocation="fixture-$task";observable="executed";artifact=$positiveArtifact})
        $negative.Add([ordered]@{task=$task;status="EXPECTED_FAILURE";fixture="fixture-$task";rejected=$true;expectedFailure="EXPECTED";capturedFailure="EXPECTED";invocation="fixture-$task";artifact=$negativeArtifact})
    }
    $premanifest = Join-Path $evidence "premanifest-positive.json"
    Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$buildHash;lane="task-23";phase="premanifest";manifestRead=$false;manifestPresent=$false;mappedTaskCount=23;positiveCount=23;failures=@();entries=@($positive)}) $premanifest 60
    Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$buildHash;lane="task-23";phase="premanifest";negativeCount=23;entries=@($negative)}) (Join-Path $evidence "premanifest-negative.json") 60

    $rawResults = @(
        [ordered]@{suite="gadget-transactions";test="gadgets";class="failure";status="PASS"}, [ordered]@{suite="crafting";test="recipes";class="happy";status="PASS"},
        [ordered]@{suite="ability_pipeline";test="abilities";class="happy";status="PASS"}, [ordered]@{suite="match";test="utilities";class="happy";status="PASS"},
        [ordered]@{suite="combat";test="combat-trade-rewind-current-veto-and-ledger-expiry";class="failure";status="PASS"}, [ordered]@{suite="round";test="transition_atomic";class="failure";status="PASS"},
        [ordered]@{suite="ability_pipeline";test="ability_pipeline";class="failure";status="PASS"}, [ordered]@{suite="match";test="spawn_fallback";class="failure";status="PASS"},
        [ordered]@{suite="match";test="score_ledger";class="failure";status="PASS"}, [ordered]@{suite="persistence";test="persistence";class="failure";status="PASS"},
        [ordered]@{suite="receipts";test="receipts";class="failure";status="PASS"}, [ordered]@{suite="round";test="reconnect";class="failure";status="PASS"},
        [ordered]@{suite="round";test="late-join";class="failure";status="PASS"}, [ordered]@{suite="ui";test="localization";class="happy";status="PASS"},
        [ordered]@{suite="ui";test="accessibility";class="failure";status="PASS"}, [ordered]@{suite="analytics";test="performance";class="happy";status="PASS"},
        [ordered]@{suite="adversarial";test="critical-injections";class="failure";status="PASS"}
    )
    $rawCatalog = [ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;passed=$rawResults.Count;testCount=$rawResults.Count;results=$rawResults}
    $witnesses = [System.Collections.Generic.List[object]]::new()
    $children = [System.Collections.Generic.List[object]]::new()
    foreach ($device in @("desktop", "gamepad", "phone", "tablet")) {
        foreach ($latency in @(50, 150)) {
            $result = [ordered]@{status="FOOD_CHAIN_TESTS_OK";device=$device;latencyMs=$latency;runtimeWitnessed=$true;failed=0;testCount=$rawResults.Count;results=$rawResults}
            $path = Join-Path $evidence "studio-catalog-raw-$device-$latency.json"
            Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";kind="raw-catalog";rcSha=$commit;treeSha=$tree;placeSha256=$buildHash;device=$device;latencyMs=$latency;runtimeWitnessed=$true;rawCatalog=$result}) $path 40
            $witnesses.Add([ordered]@{device=$device;latencyMs=$latency;status="PASS";runtimeWitnessed=$true;result=$result})
            $children.Add([ordered]@{kind="raw-catalog";device=$device;latencyMs=$latency;path=$path})
        }
    }
    $cases = @()
    foreach ($case in @(@("task23-round-6", 6), @("task23-stress-8", 8))) {
        $path = Join-Path $evidence "studio-$($case[0]).json"
        $record = [ordered]@{schemaVersion=1;status="PASS";kind="studio-case";rcSha=$commit;treeSha=$tree;placeSha256=$buildHash;case=$case[0];expectedPlayers=$case[1];processSeconds=1;result=[ordered]@{projectErrors=0}}
        Write-FoodChainJson $record $path 30
        $cases += $record
        $children.Add([ordered]@{kind="studio-case";case=$case[0];expectedPlayers=$case[1];path=$path})
    }
    $names = @("gadgets","recipes","abilities","utilities","combat_trade_rewind","transition_atomic","ability_pipeline","spawn_fallback","score_ledger","persistence","receipts","reconnect","late-join","localization","accessibility","console","performance","critical-injections")
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($name in $names) {
        $index = $names.IndexOf($name)
        $indexes = [int[]]@()
        if ($name -cne "console") { $indexes = [int[]]@($index - $(if ($index -gt 15) { 1 } else { 0 })) }
        $entries.Add([ordered]@{name=$name;status="PASS";rawResultIndexes=$indexes})
    }
    $studio = Join-Path $evidence "studio-catalog.json"
    $studioValue = [ordered]@{schemaVersion=1;status="PASS";producer="scripts/run-studio-multiplayer.ps1";studioProduced=$true;evidenceRole="candidate-catalog";rcSha=$commit;treeSha=$tree;placeSha256=$buildHash;lane="task-23";cases=$cases;rawCatalog=$rawCatalog;runtimeWitnesses=@($witnesses);catalogEntries=@($entries);evidenceChildren=@($children)}
    Add-StudioCatalogTargetedFixture -Report $studioValue -Children $children -Directory $evidence -Commit $commit -TreeSha $tree -PlaceSha256 $buildHash
    $studioValue.evidenceChildren = @($children)
    Write-FoodChainJson $studioValue $studio 100
    $freezeManifest = Join-Path $evidence "freeze-manifest.json"
    Write-FoodChainJson ([ordered]@{rcSha=$commit;treeSha=$tree;hashDomain=[ordered]@{buildSha256=$buildHash}}) $freezeManifest 20
    return [ordered]@{build=$build;premanifest=$premanifest;studio=$studio;manifest=(Join-Path $buildDirectory "release-manifest.json");freezeManifest=$freezeManifest;freezeCandidate=(Join-Path $buildDirectory "frozen-candidate")}
}

$fixture = $null
$cleanupClosed = $false
try {
    $fixture = New-ReleaseFixture
    $inputs = New-ValidGenerateInputs $fixture
    $cleanGenerate = Invoke-ReleaseCommand $fixture "GenerateManifest" @{BuildPath=$inputs.build;PremanifestPath=$inputs.premanifest;StudioPath=$inputs.studio;ManifestPath=$inputs.manifest}
    $cleanManifest = if (Test-Path -LiteralPath $inputs.manifest) { Get-ReleaseJson $inputs.manifest } else { $null }
    $commit = (& git -C $fixture rev-parse HEAD).Trim()
    $cleanManifestSha = if ($null -ne $cleanManifest -and $null -ne $cleanManifest.PSObject.Properties["rcSha"]) { [string]$cleanManifest.rcSha } else { "<missing>" }
    $sourceHashCount = if ($null -ne $cleanManifest -and $null -ne $cleanManifest.PSObject.Properties["hashDomain"]) { @($cleanManifest.hashDomain.sourceHashes).Count } else { 0 }
    Add-Check "clean-generate-manifest-succeeds" ($cleanGenerate.exitCode -eq 0 -and $cleanManifestSha -ceq $commit -and $sourceHashCount -gt 0) "exit=$($cleanGenerate.exitCode) manifest=$($inputs.manifest) rcSha=$cleanManifestSha sourceHashes=$sourceHashCount failure=$($cleanGenerate.failure)"
    Remove-Item -LiteralPath $inputs.manifest -Force -ErrorAction SilentlyContinue

    $cleanFreeze = Invoke-ReleaseCommand $fixture "Freeze" @{BuildPath=$inputs.build;ManifestPath=$inputs.freezeManifest;CandidatePath=$inputs.freezeCandidate}
    Add-Check "clean-freeze-succeeds" ($cleanFreeze.exitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $inputs.freezeCandidate "food-chain.rbxlx")) -and (Test-Path -LiteralPath (Join-Path $inputs.freezeCandidate "release-manifest.json"))) "exit=$($cleanFreeze.exitCode) candidate=$($inputs.freezeCandidate)"
    if (Test-Path -LiteralPath $inputs.freezeCandidate) { if (-not $IsWindows) { & chmod -R u+w $inputs.freezeCandidate }; Remove-Item -LiteralPath $inputs.freezeCandidate -Recurse -Force }

    [IO.File]::AppendAllText((Join-Path $fixture "config/release.json"), "`n")
    $dirtyStatus = (& git -C $fixture status --porcelain=v1 --untracked-files=all | Out-String).Trim()
    $dirtyGenerate = Invoke-ReleaseCommand $fixture "GenerateManifest" @{BuildPath=$inputs.build;PremanifestPath=$inputs.premanifest;StudioPath=$inputs.studio;ManifestPath=$inputs.manifest}
    $dirtyFreeze = Invoke-ReleaseCommand $fixture "Freeze" @{BuildPath=$inputs.build;ManifestPath=$inputs.freezeManifest;CandidatePath=$inputs.freezeCandidate}
    if ($Mode -ceq "Pin") {
        Add-Check "pin-dirty-tracked-generate-is-accepted" ($dirtyGenerate.exitCode -eq 0 -and (Test-Path -LiteralPath $inputs.manifest)) "gitStatus=$dirtyStatus exit=$($dirtyGenerate.exitCode) manifest=$($inputs.manifest)"
        Add-Check "pin-dirty-tracked-freeze-is-accepted" ($dirtyFreeze.exitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $inputs.freezeCandidate "food-chain.rbxlx"))) "gitStatus=$dirtyStatus exit=$($dirtyFreeze.exitCode) candidate=$($inputs.freezeCandidate)"
    } else {
        Add-Check "dirty-tracked-generate-refused-before-output" ($dirtyGenerate.exitCode -ne 0 -and $dirtyGenerate.failure.Contains("FOOD_CHAIN_DIRTY_WORKTREE") -and -not (Test-Path -LiteralPath $inputs.manifest)) "gitStatus=$dirtyStatus exit=$($dirtyGenerate.exitCode) failure=$($dirtyGenerate.failure) manifestExists=$(Test-Path -LiteralPath $inputs.manifest)"
        Add-Check "dirty-tracked-freeze-refused-before-output" ($dirtyFreeze.exitCode -ne 0 -and $dirtyFreeze.failure.Contains("FOOD_CHAIN_DIRTY_WORKTREE") -and -not (Test-Path -LiteralPath $inputs.freezeCandidate)) "gitStatus=$dirtyStatus exit=$($dirtyFreeze.exitCode) failure=$($dirtyFreeze.failure) candidateExists=$(Test-Path -LiteralPath $inputs.freezeCandidate)"
    }
} finally {
    if ($fixture -and (Test-Path -LiteralPath $fixture)) {
        if (-not $IsWindows) { & chmod -R u+w $fixture }
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
    $cleanupClosed = $true
}

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{schemaVersion=1;status=if($failed.Count -eq 0){"PASS"}else{"FAIL"};mode=$Mode;checks=@($checks);failures=@($failed|ForEach-Object name);commands=@($commands);cleanup=@{closed=$cleanupClosed;receipt="fixture removed=$fixture"};capturedAt=[DateTimeOffset]::Now.ToString("o")}
Write-FoodChainJson $result $report 60
$result | ConvertTo-Json -Depth 60
if ($failed.Count -gt 0) { exit 1 }
