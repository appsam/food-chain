[CmdletBinding()]
param([Parameter(Mandatory)][string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "..\scripts\Project.Common.ps1")
. (Join-Path $PSScriptRoot "..\scripts\Release.Common.ps1")

$sourceRoot = Get-FoodChainRoot
$pwsh = Get-FoodChainPowerShellPath
$fixture = Join-Path $sourceRoot (".tmp/final-lane-integration-" + [Guid]::NewGuid().ToString("N"))
$checks = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name,[bool]$Passed,[string]$Observable) { $script:checks.Add([ordered]@{name=$Name;passed=$Passed;observable=$Observable}) }
function Invoke-Script([string]$Root,[string[]]$Arguments,[int]$Timeout=360) { Invoke-FoodChainProcess -FileName $pwsh -Arguments $Arguments -WorkingDirectory $Root -TimeoutSeconds $Timeout }
function Set-FixtureReadOnly([string]$Path,[switch]$Directory) { if ($IsWindows) { (Get-Item $Path -Force).IsReadOnly=$true } else { & chmod $(if($Directory){"555"}else{"444"}) $Path } }

try {
    & git clone --quiet --no-hardlinks $sourceRoot $fixture
    if ($LASTEXITCODE -ne 0) { throw "FINAL_TEST_CLONE_FAILED" }
    foreach ($path in @("scripts/qa.ps1","scripts/check.ps1","scripts/FinalVerification.ps1","scripts/prepare-final-lanes.ps1","scripts/run-final-lanes.ps1","scripts/open-studio.ps1","scripts/run-studio-multiplayer.ps1","scripts/Release.Common.ps1","tests/TestRunner.server.luau")) {
        Copy-Item -LiteralPath (Join-Path $sourceRoot $path) -Destination (Join-Path $fixture $path)
    }
    if (Test-Path (Join-Path $sourceRoot ".tools")) { New-Item -ItemType SymbolicLink -Path (Join-Path $fixture ".tools") -Target (Join-Path $sourceRoot ".tools") | Out-Null }
    if (Test-Path (Join-Path $sourceRoot ".cache")) { New-Item -ItemType SymbolicLink -Path (Join-Path $fixture ".cache") -Target (Join-Path $sourceRoot ".cache") | Out-Null }
    Copy-Item -LiteralPath (Join-Path $sourceRoot "roblox.yml") -Destination (Join-Path $fixture "roblox.yml")
    & git -C $fixture add scripts tests/TestRunner.server.luau
    & git -C $fixture diff --cached --quiet
    if ($LASTEXITCODE -ne 0) {
        & git -C $fixture -c user.name=fixture -c user.email=fixture@example.invalid commit -m "test: fixture final lanes" --quiet
        if ($LASTEXITCODE -ne 0) { throw "FINAL_TEST_COMMIT_FAILED" }
    }
    $commit = (& git -C $fixture rev-parse HEAD).Trim()
    $tree = (& git -C $fixture rev-parse 'HEAD^{tree}').Trim()

    $premanifest = Join-Path $fixture ".omo/evidence/source/premanifest-positive.json"
    $positive = @(1..23 | ForEach-Object { [ordered]@{task=$_;status="PASS";criterion="task-$_ contract";artifact=$premanifest} })
    $pre = [ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;mappedTaskCount=23;positiveCount=23;entries=$positive}
    Write-FoodChainJson $pre $premanifest 30
    $candidate = Join-Path $fixture ".omo/evidence/source/frozen-candidate"
    New-Item -ItemType Directory -Path $candidate -Force | Out-Null
    $build = Join-Path $candidate "food-chain.rbxlx"
    [IO.File]::WriteAllBytes($build,[byte[]](1,3,3,7,23))
    $manifest = Join-Path $candidate "release-manifest.json"
    $release = Get-Content (Join-Path $fixture "config/release.json") -Raw | ConvertFrom-Json -Depth 20
    $manifestValue = [ordered]@{schemaVersion=1;status="UNPUBLISHED_RELEASE_CANDIDATE";rcSha=$commit;treeSha=$tree;lane="task-23";hashDomain=[ordered]@{exclusions=@("release-manifest.json","verifier-attestation","F1","F2","F3","F4");buildSha256=Get-FoodChainSha256 $build;evidence=[ordered]@{premanifest=[ordered]@{path=$premanifest;sha256=Get-FoodChainSha256 $premanifest}};release=$release}}
    Write-FoodChainJson $manifestValue $manifest 40
    Set-FixtureReadOnly $build; Set-FixtureReadOnly $manifest; Set-FixtureReadOnly $candidate -Directory

    $dirtyFile = Join-Path $fixture "README.md"
    [IO.File]::AppendAllText($dirtyFile,"dirty")
    $dirty = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",$commit,"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",(Join-Path $fixture ".omo/evidence/dirty"))
    Add-Check "dirty-worktree-refused" ($dirty.exitCode -ne 0 -and ($dirty.stdout+$dirty.stderr).Contains("FINAL_LANE_SOURCE_DIRTY")) "exit=$($dirty.exitCode)"
    & git -C $fixture checkout -- README.md
    $wrong = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",("0"*40),"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",(Join-Path $fixture ".omo/evidence/wrong"))
    Add-Check "wrong-sha-refused" ($wrong.exitCode -ne 0) "exit=$($wrong.exitCode)"

    $attempt = Join-Path $fixture ".omo/evidence/attempt"
    $prepare = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",$commit,"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",$attempt)
    if ($prepare.exitCode -ne 0) { throw "FINAL_TEST_PREPARE_FAILED:$($prepare.stdout)$($prepare.stderr)" }
    $registry = Get-Content (Join-Path $attempt "lane-registry.json") -Raw | ConvertFrom-Json -Depth 40
    $observed = @($registry.lanes | ForEach-Object { $head=(& git -C $_.worktree rev-parse HEAD).Trim(); & git -C $_.worktree symbolic-ref -q HEAD *> $null; [ordered]@{lane=$_.lane;exact=$head -ceq $commit;detached=$LASTEXITCODE -ne 0;clean=-not ((& git -C $_.worktree status --porcelain|Out-String).Trim());hash=(Get-FoodChainSha256 (Join-Path $_.candidate "food-chain.rbxlx")) -ceq $registry.originalBuildSha256;readOnly=(([IO.File]::GetUnixFileMode((Join-Path $_.candidate "food-chain.rbxlx")) -band [IO.UnixFileMode]::UserWrite) -eq 0)} })
    Add-Check "four-exact-detached-clean-immutable-lanes" ($observed.Count -eq 4 -and @($observed|Where-Object{-not $_.exact -or -not $_.detached -or -not $_.clean -or -not $_.hash -or -not $_.readOnly}).Count -eq 0 -and @($registry.lanes.output|Select-Object -Unique).Count -eq 4) ($observed|ConvertTo-Json -Compress)

    $catalogNames = @("gadgets","recipes","abilities","utilities","combat_trade_rewind","transition_atomic","ability_pipeline","spawn_fallback","score_ledger","persistence","receipts","reconnect","late-join","localization","accessibility","console","performance","critical-injections")
    $rawResults = @([ordered]@{suite="gadget-transactions";test="gadget";class="happy";status="PASS"},[ordered]@{suite="crafting";test="recipe";class="happy";status="PASS"},[ordered]@{suite="ability_pipeline";test="ability";class="happy";status="PASS"},[ordered]@{suite="match";test="utilities";class="happy";status="PASS"},[ordered]@{suite="combat";test="combat-trade-rewind-current-veto-and-ledger-expiry";class="happy";status="PASS"},[ordered]@{suite="persistence";test="save";class="happy";status="PASS"},[ordered]@{suite="receipts";test="receipt";class="happy";status="PASS"},[ordered]@{suite="adversarial";test="critical";class="failure";status="PASS"},[ordered]@{suite="match";test="transition";class="happy";status="PASS"},[ordered]@{suite="match";test="spawn_fallback";class="happy";status="PASS"},[ordered]@{suite="match";test="score_ledger";class="happy";status="PASS"},[ordered]@{suite="match";test="reconnect";class="happy";status="PASS"},[ordered]@{suite="match";test="late-join";class="happy";status="PASS"},[ordered]@{suite="match";test="localization";class="happy";status="PASS"},[ordered]@{suite="match";test="accessibility";class="happy";status="PASS"},[ordered]@{suite="match";test="performance";class="happy";status="PASS"})
    $indexes=@{gadgets=0;recipes=1;abilities=2;utilities=3;combat_trade_rewind=4;transition_atomic=8;ability_pipeline=2;spawn_fallback=9;score_ledger=10;persistence=5;receipts=6;reconnect=11;"late-join"=12;localization=13;accessibility=14;performance=15;"critical-injections"=7}
    $entries=@($catalogNames|ForEach-Object{if($_ -ceq "console"){[ordered]@{name=$_;status="PASS";rawResultIndexes=@()}}else{[ordered]@{name=$_;status="PASS";rawResultIndexes=@($indexes[$_])}}})
    $witnesses = @(
        @("desktop", "gamepad", "phone", "tablet") | ForEach-Object {
            $device = $_
            @(50, 150) | ForEach-Object {
                $latency = $_
                [ordered]@{device=$device;latencyMs=$latency;status="PASS";runtimeWitnessed=$true;result=[ordered]@{status="FOOD_CHAIN_TESTS_OK";device=$device;latencyMs=$latency;runtimeWitnessed=$true;failed=0;testCount=1}}
            }
        }
    )
    $studioReport = Join-Path $fixture ".omo/evidence/source/studio-report.json"
    Write-FoodChainJson ([ordered]@{status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=(Get-FoodChainSha256 $build);cases=@([ordered]@{expectedPlayers=6;processSeconds=1;result=[ordered]@{projectErrors=0}},[ordered]@{expectedPlayers=8;processSeconds=1;result=[ordered]@{projectErrors=0}});rawCatalog=[ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;testCount=$rawResults.Count;results=$rawResults};runtimeWitnesses=$witnesses;catalogEntries=$entries}) $studioReport 50

    $f3Record = @($registry.lanes | Where-Object lane -ceq "F3")[0]
    $openF3 = Invoke-Script $f3Record.worktree @("-NoProfile","-NonInteractive","-File",(Join-Path $f3Record.worktree "scripts/open-studio.ps1"),"-Place",(Join-Path $f3Record.candidate "food-chain.rbxlx"),"-Commit",$commit,"-Lane","F3","-ValidateOnly")
    Add-Check "f3-frozen-candidate-launch-validation" ($openF3.exitCode -eq 0 -and -not $openF3.timedOut) "exit=$($openF3.exitCode) stderr=$($openF3.stderr)"

    $run = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/run-final-lanes.ps1"),"-Registry",(Join-Path $attempt "lane-registry.json"),"-Commit",$commit,"-F3StudioReport",$studioReport,"-TimeoutSeconds","420") 450
    $runReport = if ($run.exitCode -eq 0) { $run.stdout | ConvertFrom-Json -Depth 40 } else { $null }
    foreach ($lane in @("F1","F2","F3","F4")) {
        $laneResult = @($runReport.lanes | Where-Object lane -ceq $lane)
        Add-Check "dispatcher-$lane-writes-contract-artifacts" ($laneResult.Count -eq 1 -and $laneResult[0].status -ceq "PASS" -and -not $laneResult[0].timedOut) "orchestratorExit=$($run.exitCode) stderr=$($run.stderr)"
    }
    Add-Check "parallel-orchestrator-completes" ($run.exitCode -eq 0 -and $runReport.status -ceq "PASS" -and @($runReport.lanes).Count -eq 4) "exit=$($run.exitCode) wall=$($runReport.wallSeconds)"
    $required=@("F1/F1-plan-compliance.json","F1/F1-plan-compliance-failure.txt","F2/F2-code-quality.zip","F2/F2-code-quality-failure.txt","F3/F3-studio-manual.zip","F3/F3-studio-manual-failure.zip","F4/F4-scope-fidelity.json","F4/F4-scope-fidelity-failure.txt")
    Add-Check "exact-final-artifacts-and-rcsha-headers" (@($required|Where-Object{-not(Test-Path(Join-Path $attempt $_))}).Count -eq 0 -and (Get-Content (Join-Path $attempt "F1/F1-plan-compliance-failure.txt") -Raw).Contains("rcSha=$commit") -and (Get-Content (Join-Path $attempt "F4/F4-scope-fidelity-failure.txt") -Raw).Contains("rcSha=$commit")) ($required -join ',')
    $repeat=Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",$commit,"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",$attempt)
    Add-Check "repeated-invocation-preserves-prepared-output" ($repeat.exitCode -ne 0 -and (Test-Path (Join-Path $attempt "lane-registry.json"))) "exit=$($repeat.exitCode)"
} catch { Add-Check "test-exception" $false $_.Exception.Message } finally {
    if (Test-Path $fixture) {
        if (-not $IsWindows) { & chmod -R u+w $fixture *> $null }
        & git -C $fixture worktree list --porcelain | Select-String '^worktree ' | ForEach-Object { $path=$_.Line.Substring(9); if($path -cne $fixture){ if(-not $IsWindows){& chmod -R u+w $path *> $null}; & git -C $fixture worktree remove --force $path *> $null } }
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
    Add-Check "fixture-cleanup" (-not(Test-Path $fixture)) "fixture=$fixture"
}
$failed=@($checks|Where-Object{-not $_.passed})
$result=[ordered]@{schemaVersion=1;status=if($failed.Count-eq 0){"PASS"}else{"FAIL"};checks=@($checks);failures=@($failed|ForEach-Object name);capturedAt=[DateTimeOffset]::Now.ToString("o")}
Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $sourceRoot -Path $ReportPath -FailureName "FINAL_INTEGRATION_REPORT_OUTSIDE_ROOT") 40
$result|ConvertTo-Json -Depth 40
if($failed.Count-gt 0){exit 1}
