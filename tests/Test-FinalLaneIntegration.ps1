[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ReportPath,
    [Parameter(Mandatory)][string]$ToolRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "..\scripts\Project.Common.ps1")
. (Join-Path $PSScriptRoot "..\scripts\Release.Common.ps1")
. (Join-Path $PSScriptRoot "..\scripts\ReleaseReplay.Tasks.ps1")

$sourceRoot = Get-FoodChainRoot
$pwsh = Get-FoodChainPowerShellPath
$fixture = Join-Path $sourceRoot (".tmp/final-lane-integration-" + [Guid]::NewGuid().ToString("N"))
$checks = [System.Collections.Generic.List[object]]::new()
$previousMcpPath = [Environment]::GetEnvironmentVariable("ROBLOX_MCP_PATH", "Process")
$previousMcpState = [Environment]::GetEnvironmentVariable("TODO21_MCP_FIXTURE_STATE", "Process")
$previousMcpCommit = [Environment]::GetEnvironmentVariable("TODO21_MCP_FIXTURE_COMMIT", "Process")
$previousMcpTree = [Environment]::GetEnvironmentVariable("TODO21_MCP_FIXTURE_TREE", "Process")
function Add-Check([string]$Name,[bool]$Passed,[string]$Observable) { $script:checks.Add([ordered]@{name=$Name;passed=$Passed;observable=$Observable}) }
function Invoke-Script([string]$Root,[string[]]$Arguments,[int]$Timeout=360) { Invoke-FoodChainProcess -FileName $pwsh -Arguments $Arguments -WorkingDirectory $Root -TimeoutSeconds $Timeout }
function Set-FixtureReadOnly([string]$Path,[switch]$Directory) { if ($IsWindows) { (Get-Item $Path -Force).IsReadOnly=$true } else { & chmod $(if($Directory){"555"}else{"444"}) $Path } }

try {
    & git clone --quiet --no-hardlinks $sourceRoot $fixture
    if ($LASTEXITCODE -ne 0) { throw "FINAL_TEST_CLONE_FAILED" }
    New-Item -ItemType Directory -Path (Join-Path $fixture "tests/fixtures") -Force | Out-Null
    foreach ($path in @("scripts/qa.ps1","scripts/check.ps1","scripts/FinalAudit.ps1","scripts/FinalVerification.ps1","scripts/prepare-final-lanes.ps1","scripts/run-final-lanes.ps1","scripts/open-studio.ps1","scripts/run-studio-multiplayer.ps1","scripts/Release.Common.ps1","scripts/ReleaseReplay.Tasks.ps1","tests/TestRunner.server.luau","tests/fixtures/Todo21StudioMcpFixture.ps1","tests/fixtures/todo21-studio-mcp-fixture")) {
        Copy-Item -LiteralPath (Join-Path $sourceRoot $path) -Destination (Join-Path $fixture $path)
    }
    $resolvedToolRoot = [IO.Path]::GetFullPath($ToolRoot)
    if (-not (Test-Path -LiteralPath $resolvedToolRoot -PathType Container)) { throw "FINAL_TEST_TOOL_ROOT_MISSING:$resolvedToolRoot" }
    $fixtureTools = Join-Path $fixture ".tools"
    New-Item -ItemType Directory -Path $fixtureTools | Out-Null
    foreach ($toolDirectory in Get-ChildItem -LiteralPath $resolvedToolRoot -Directory) {
        New-Item -ItemType SymbolicLink -Path (Join-Path $fixtureTools $toolDirectory.Name) -Target $toolDirectory.FullName | Out-Null
    }
    $standardLibrary = Join-Path (Split-Path -Parent ([IO.Path]::GetFullPath($ToolRoot))) "roblox.yml"
    if (-not (Test-Path -LiteralPath $standardLibrary -PathType Leaf)) { throw "FINAL_TEST_STANDARD_LIBRARY_MISSING:$standardLibrary" }
    Copy-Item -LiteralPath $standardLibrary -Destination (Join-Path $fixture "roblox.yml")
    & git -C $fixture add scripts tests/TestRunner.server.luau tests/fixtures
    & git -C $fixture diff --cached --quiet
    if ($LASTEXITCODE -ne 0) {
        $commitOutput = & git -C $fixture -c user.name=fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false commit -m "test: fixture final lanes" --quiet 2>&1
        if ($LASTEXITCODE -ne 0) { throw "FINAL_TEST_COMMIT_FAILED:$($commitOutput -join [Environment]::NewLine)" }
    }
    $commit = (& git -C $fixture rev-parse HEAD).Trim()
    $tree = (& git -C $fixture rev-parse 'HEAD^{tree}').Trim()
    [Environment]::SetEnvironmentVariable("TODO21_MCP_FIXTURE_COMMIT", $commit, "Process")
    [Environment]::SetEnvironmentVariable("TODO21_MCP_FIXTURE_TREE", $tree, "Process")

    $sourceEvidence = Join-Path $fixture ".omo/evidence/source"
    New-Item -ItemType Directory -Path $sourceEvidence -Force | Out-Null
    $candidate = Join-Path $fixture ".omo/evidence/source/frozen-candidate"
    New-Item -ItemType Directory -Path $candidate -Force | Out-Null
    $build = Join-Path $candidate "food-chain.rbxlx"
    $buildReport = Join-Path $sourceEvidence "task-02-build.json"
    $buildRun = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/build.ps1"),"-Lane","task-23","-OutputPath",$build,"-SourcemapPath",(Join-Path $sourceEvidence "task-02-sourcemap.json"),"-ReportPath",$buildReport)
    if ($buildRun.exitCode -ne 0 -or $buildRun.timedOut) { throw "FINAL_TEST_SEMANTIC_BUILD_FAILED:$($buildRun.stdout)$($buildRun.stderr)" }
    $placeHash = Get-FoodChainSha256 $build
    $studioSuites = @(Get-ReleaseReplayTaskMap | Where-Object surface -ceq "studio-raw" | ForEach-Object { @($_.suites) } | Select-Object -Unique)
    $runtimeRows = @($studioSuites | ForEach-Object {
        $suite = $_
        [ordered]@{suite=$suite;test="$suite-happy";class="happy";status="PASS"}
        [ordered]@{suite=$suite;test="$suite-rejection";class="failure";status="PASS"}
    })
    $runtimeReport = Join-Path $sourceEvidence "studio-catalog-input.json"
    Write-FoodChainJson ([ordered]@{
        schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;terminal=$true;interrupted=$false;cleanupClosed=$true
        attempts=@([ordered]@{status="PASS"})
        cases=@(
            [ordered]@{expectedPlayers=6;endTestCount=1;editModeActive=$true;childProcessCount=0;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0}},
            [ordered]@{expectedPlayers=8;endTestCount=1;editModeActive=$true;childProcessCount=0;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0}}
        )
        rawCatalog=[ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;passed=$runtimeRows.Count;testCount=$runtimeRows.Count;results=$runtimeRows}
    }) $runtimeReport 100
    . (Join-Path $fixture "scripts/Project.Common.ps1")
    . (Join-Path $fixture "scripts/Release.Common.ps1")
    . (Join-Path $fixture "scripts/ReleaseReplay.Tasks.ps1")
    $positive = @(Invoke-ReleaseReplayTasks -Root $fixture -Commit $commit -TreeSha $tree -PlaceSha256 $placeHash -OutputDirectory $sourceEvidence -BuildReportPath $buildReport -RuntimeReportPath $runtimeReport)
    . (Join-Path $PSScriptRoot "..\scripts\Project.Common.ps1")
    . (Join-Path $PSScriptRoot "..\scripts\Release.Common.ps1")
    . (Join-Path $PSScriptRoot "..\scripts\ReleaseReplay.Tasks.ps1")
    if ($positive.Count -ne 23 -or @($positive | Where-Object status -cne "PASS").Count -ne 0) { throw "FINAL_TEST_SEMANTIC_PREMANIFEST_INVALID" }
    $premanifest = Join-Path $sourceEvidence "premanifest-positive.json"
    $pre = [ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;mappedTaskCount=23;positiveCount=23;entries=$positive}
    Write-FoodChainJson $pre $premanifest 100
    $manifest = Join-Path $candidate "release-manifest.json"
    $release = Get-Content (Join-Path $fixture "config/release.json") -Raw | ConvertFrom-Json -Depth 20
    $children = @($positive.artifact | Select-Object -Unique | ForEach-Object { [ordered]@{path=$_;sha256=Get-FoodChainSha256 $_} })
    $manifestValue = [ordered]@{schemaVersion=1;status="UNPUBLISHED_RELEASE_CANDIDATE";rcSha=$commit;treeSha=$tree;lane="task-23";hashDomain=[ordered]@{exclusions=@("release-manifest.json","verifier-attestation","F1","F2","F3","F4");buildSha256=Get-FoodChainSha256 $build;evidence=[ordered]@{premanifest=[ordered]@{path=$premanifest;sha256=Get-FoodChainSha256 $premanifest};children=$children};release=$release}}
    Write-FoodChainJson $manifestValue $manifest 40
    Set-FixtureReadOnly $build; Set-FixtureReadOnly $manifest; Set-FixtureReadOnly $candidate -Directory

    $selfReportArtifact = Join-Path $sourceEvidence "task-1-self-report.txt"
    [IO.File]::WriteAllText($selfReportArtifact, "task=1 status=PASS rcSha=$commit", [Text.UTF8Encoding]::new($false))
    $selfReportPre = Get-Content -LiteralPath $premanifest -Raw | ConvertFrom-Json -Depth 100
    $selfReportPre.entries[0].artifact = $selfReportArtifact
    $selfReportPath = Join-Path $sourceEvidence "premanifest-self-report-only.json"
    Write-FoodChainJson $selfReportPre $selfReportPath 100
    $selfReportManifest = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -Depth 100
    $selfReportManifest.hashDomain.evidence.premanifest.path = $selfReportPath
    $selfReportManifest.hashDomain.evidence.premanifest.sha256 = Get-FoodChainSha256 $selfReportPath
    $selfReportManifest.hashDomain.evidence.children += [pscustomobject]@{path=$selfReportArtifact;sha256=Get-FoodChainSha256 $selfReportArtifact}
    $selfReportManifestPath = Join-Path $sourceEvidence "release-manifest-self-report-only.json"
    Write-FoodChainJson $selfReportManifest $selfReportManifestPath 100
    $selfReportRun = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/FinalAudit.ps1"),"-Mode","compliance","-Commit",$commit,"-Plan",(Join-Path $fixture ".omo/plans/roblox-food-chain.md"),"-Manifest",$selfReportManifestPath)
    Add-Check "f1-self-report-only-evidence-refused" ($selfReportRun.exitCode -ne 0 -and ($selfReportRun.stdout+$selfReportRun.stderr).Contains("FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:1")) "exit=$($selfReportRun.exitCode) output=$($selfReportRun.stdout)$($selfReportRun.stderr)"
    $contradictoryPre = Get-Content -LiteralPath $premanifest -Raw | ConvertFrom-Json -Depth 100
    $contradictoryPre.entries[0].observable = "contradicts independently validated artifact"
    $contradictoryPath = Join-Path $sourceEvidence "premanifest-contradictory.json"
    Write-FoodChainJson $contradictoryPre $contradictoryPath 100
    $contradictoryManifest = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -Depth 100
    $contradictoryManifest.hashDomain.evidence.premanifest.path = $contradictoryPath
    $contradictoryManifest.hashDomain.evidence.premanifest.sha256 = Get-FoodChainSha256 $contradictoryPath
    $contradictoryManifestPath = Join-Path $sourceEvidence "release-manifest-contradictory.json"
    Write-FoodChainJson $contradictoryManifest $contradictoryManifestPath 100
    $contradictoryRun = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/FinalAudit.ps1"),"-Mode","compliance","-Commit",$commit,"-Plan",(Join-Path $fixture ".omo/plans/roblox-food-chain.md"),"-Manifest",$contradictoryManifestPath)
    Add-Check "f1-contradictory-entry-refused" ($contradictoryRun.exitCode -ne 0 -and ($contradictoryRun.stdout+$contradictoryRun.stderr).Contains("FINAL_COMPLIANCE_TASK_EVIDENCE_CONTRADICTORY:1:observable")) "exit=$($contradictoryRun.exitCode) output=$($contradictoryRun.stdout)$($contradictoryRun.stderr)"

    $dirtyFile = Join-Path $fixture "README.md"
    [IO.File]::AppendAllText($dirtyFile,"dirty")
    $dirty = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",$commit,"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",(Join-Path $fixture ".omo/evidence/dirty"))
    Add-Check "dirty-worktree-refused" ($dirty.exitCode -ne 0 -and ($dirty.stdout+$dirty.stderr).Contains("FINAL_LANE_SOURCE_DIRTY")) "exit=$($dirty.exitCode)"
    & git -C $fixture checkout -- README.md
    $unexpected = Join-Path $fixture "unexpected-final-lane-residue.txt"
    [IO.File]::WriteAllText($unexpected, "unexpected")
    $untracked = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",$commit,"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",(Join-Path $fixture ".omo/evidence/untracked"))
    Add-Check "unexpected-untracked-file-refused" ($untracked.exitCode -ne 0 -and ($untracked.stdout+$untracked.stderr).Contains("FINAL_LANE_SOURCE_DIRTY")) "exit=$($untracked.exitCode)"
    Remove-Item -LiteralPath $unexpected -Force
    $wrong = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",("0"*40),"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",(Join-Path $fixture ".omo/evidence/wrong"))
    Add-Check "wrong-sha-refused" ($wrong.exitCode -ne 0) "exit=$($wrong.exitCode)"

    $attempt = Join-Path $fixture ".omo/evidence/attempt"
    $prepare = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",$commit,"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",$attempt)
    if ($prepare.exitCode -ne 0) { throw "FINAL_TEST_PREPARE_FAILED:$($prepare.stdout)$($prepare.stderr)" }
    $registry = Get-Content (Join-Path $attempt "lane-registry.json") -Raw | ConvertFrom-Json -Depth 40
    $resolvedToolRoot = [IO.Path]::GetFullPath($ToolRoot)
    if (-not (Test-Path -LiteralPath $resolvedToolRoot -PathType Container)) { throw "FINAL_TEST_TOOL_ROOT_MISSING:$resolvedToolRoot" }
    $f2Record = @($registry.lanes | Where-Object lane -ceq "F2")[0]
    $f2Tools = Join-Path $f2Record.worktree ".tools"
    New-Item -ItemType Directory -Path $f2Tools | Out-Null
    foreach ($toolDirectory in Get-ChildItem -LiteralPath $resolvedToolRoot -Directory) {
        New-Item -ItemType SymbolicLink -Path (Join-Path $f2Tools $toolDirectory.Name) -Target $toolDirectory.FullName | Out-Null
    }
    $f2AdversarialPlace = Join-Path $f2Record.worktree "build/food-chain.rbxlx"
    Copy-Item -LiteralPath (Join-Path $f2Record.candidate "food-chain.rbxlx") -Destination $f2AdversarialPlace
    if ((Get-FoodChainSha256 $f2AdversarialPlace) -cne $registry.originalBuildSha256) { throw "FINAL_TEST_F2_PLACE_HASH_MISMATCH" }
    [Environment]::SetEnvironmentVariable("ROBLOX_MCP_PATH", (Join-Path $f2Record.worktree "tests/fixtures/todo21-studio-mcp-fixture"), "Process")
    [Environment]::SetEnvironmentVariable("TODO21_MCP_FIXTURE_STATE", (Join-Path $f2Record.worktree ".tmp/todo21-mcp-state.json"), "Process")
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

    foreach ($lane in @("F1","F2","F4")) {
        $record = @($registry.lanes | Where-Object lane -ceq $lane)[0]
        $suite = @{F1="final-compliance";F2="final-quality";F4="final-scope"}[$lane]
        $arguments = @("-NoProfile","-NonInteractive","-File",(Join-Path $record.worktree "scripts/qa.ps1"),"-Suite",$suite,"-Commit",$commit,"-OutputDir",$record.output,"-TimeoutSeconds","300")
        if ($lane -in @("F1","F4")) { $arguments += @("-Plan",(Join-Path $record.worktree ".omo/plans/roblox-food-chain.md"),"-Manifest",(Join-Path $record.candidate "release-manifest.json")) }
        $laneRun = Invoke-Script $record.worktree $arguments 420
        Add-Check "dispatcher-$lane-writes-contract-artifacts" ($laneRun.exitCode -eq 0 -and -not $laneRun.timedOut) "exit=$($laneRun.exitCode) stderr=$($laneRun.stderr)"
    }
    $f1Report = Get-Content -LiteralPath (Join-Path $attempt "F1/F1-plan-compliance.json") -Raw | ConvertFrom-Json -Depth 100
    $boundClauses = @($f1Report.mapping | ForEach-Object { @($_.requirements) })
    Add-Check "f1-all-plan-clauses-bind-validated-semantics" ($boundClauses.Count -eq 69 -and @($boundClauses | Where-Object {
        $_.independentValidator -cne "Get-ValidatedReleaseReplayTaskEntry" -or $_.planClauseSha256 -cnotmatch '^[0-9a-f]{64}$' -or
        [string]::IsNullOrWhiteSpace([string]$_.validatedCriterion) -or [string]::IsNullOrWhiteSpace([string]$_.validatedObservable) -or
        $_.artifactSha256 -cnotmatch '^[0-9a-f]{64}$'
    }).Count -eq 0) "boundClauses=$($boundClauses.Count) mappedTasks=$($f1Report.mappedTaskCount)"
    $f1Failures = Get-Content -LiteralPath (Join-Path $attempt "F1/F1-plan-compliance-failure.txt") -Raw
    Add-Check "f1-production-negative-artifact-captures-real-rejections" ($f1Failures.Contains("self-report-only") -and $f1Failures.Contains("FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:1") -and $f1Failures.Contains("contradictory-entry") -and $f1Failures.Contains("FINAL_COMPLIANCE_TASK_EVIDENCE_CONTRADICTORY:1:observable")) "selfReport=$($f1Failures.Contains('self-report-only')) contradictory=$($f1Failures.Contains('contradictory-entry'))"
    $f3Bypass = Invoke-Script $f3Record.worktree @("-NoProfile","-NonInteractive","-File",(Join-Path $f3Record.worktree "scripts/qa.ps1"),"-Suite","final-studio","-Commit",$commit,"-OutputDir",$f3Record.output,"-StudioReport",$studioReport)
    Add-Check "f3-arbitrary-report-parameter-refused" ($f3Bypass.exitCode -ne 0 -and ($f3Bypass.stdout+$f3Bypass.stderr).Contains("StudioReport")) "exit=$($f3Bypass.exitCode)"
    $missingReport = Get-Content -LiteralPath $studioReport -Raw | ConvertFrom-Json -Depth 100
    $missingReport | Add-Member -NotePropertyName producer -NotePropertyValue "scripts/run-studio-multiplayer.ps1"
    $missingReport | Add-Member -NotePropertyName studioProduced -NotePropertyValue $true
    $missingReport.runtimeWitnesses = @($missingReport.runtimeWitnesses | Select-Object -First 7)
    $missingPath = Join-Path $fixture ".omo/evidence/source/studio-missing-coordinate.json"
    Write-FoodChainJson $missingReport $missingPath 100
    $missingRun = Invoke-Script $f3Record.worktree @("-NoProfile","-NonInteractive","-File",(Join-Path $f3Record.worktree "scripts/FinalAudit.ps1"),"-Mode","studio","-Commit",$commit,"-StudioReport",$missingPath)
    $missingObservable = $missingRun.stdout + $missingRun.stderr
    Add-Check "f3-missing-coordinate-real-validator-rejection" ($missingRun.exitCode -ne 0 -and $missingObservable.Contains("RELEASE_STUDIO_CATALOG_RUNTIME_MATRIX_COUNT_INVALID:7")) "exit=$($missingRun.exitCode) output=$missingObservable"
    $required=@("F1/F1-plan-compliance.json","F1/F1-plan-compliance-failure.txt","F2/F2-code-quality.zip","F2/F2-code-quality-failure.txt","F4/F4-scope-fidelity.json","F4/F4-scope-fidelity-failure.txt")
    Add-Check "exact-final-artifacts-and-rcsha-headers" (@($required|Where-Object{-not(Test-Path(Join-Path $attempt $_))}).Count -eq 0 -and (Get-Content (Join-Path $attempt "F1/F1-plan-compliance-failure.txt") -Raw).Contains("rcSha=$commit") -and (Get-Content (Join-Path $attempt "F4/F4-scope-fidelity-failure.txt") -Raw).Contains("rcSha=$commit")) ($required -join ',')
    $repeat=Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/prepare-final-lanes.ps1"),"-Commit",$commit,"-Candidate",$candidate,"-Lanes","F1,F2,F3,F4","-OutputRoot",$attempt)
    Add-Check "repeated-invocation-preserves-prepared-output" ($repeat.exitCode -ne 0 -and (Test-Path (Join-Path $attempt "lane-registry.json"))) "exit=$($repeat.exitCode)"
} catch { Add-Check "test-exception" $false $_.Exception.Message } finally {
    [Environment]::SetEnvironmentVariable("ROBLOX_MCP_PATH", $previousMcpPath, "Process")
    [Environment]::SetEnvironmentVariable("TODO21_MCP_FIXTURE_STATE", $previousMcpState, "Process")
    [Environment]::SetEnvironmentVariable("TODO21_MCP_FIXTURE_COMMIT", $previousMcpCommit, "Process")
    [Environment]::SetEnvironmentVariable("TODO21_MCP_FIXTURE_TREE", $previousMcpTree, "Process")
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
