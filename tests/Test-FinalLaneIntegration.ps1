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
. (Join-Path $PSScriptRoot "StudioCatalogEvidenceFixture.Common.ps1")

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
    foreach ($path in @("scripts/qa.ps1","scripts/check.ps1","scripts/FinalAudit.ps1","scripts/FinalVerification.ps1","scripts/prepare-final-lanes.ps1","scripts/run-final-lanes.ps1","scripts/open-studio.ps1","scripts/run-studio-multiplayer.ps1","scripts/Release.Common.ps1","scripts/ReleaseReplay.Tasks.ps1","src/ReplicatedStorage/Shared/Net/StudioCatalogRouting.luau","tests/StudioCatalogEvidenceFixture.Common.ps1","tests/TestRunner.server.luau","tests/Test-Todo23CatalogGuard.ps1","tests/Test-Todo23Integration.ps1","tests/Test-Todo23Replay.ps1","tests/fixtures/Todo21StudioMcpFixture.ps1","tests/fixtures/todo21-studio-mcp-fixture")) {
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
    & git -C $fixture add scripts src/ReplicatedStorage/Shared/Net/StudioCatalogRouting.luau tests/StudioCatalogEvidenceFixture.Common.ps1 tests/TestRunner.server.luau tests/Test-Todo23CatalogGuard.ps1 tests/Test-Todo23Integration.ps1 tests/Test-Todo23Replay.ps1 tests/fixtures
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
    $performanceDefinitions = @(
        @("server_frame_p95","p95","ms",16.7), @("server_frame_p99","p99","ms",33.3), @("fixed_step_backlog","max","ticks",2),
        @("lua_memory_growth","max","MiB",16), @("total_memory_growth","max","MiB",64), @("instance_cleanup","max","percent_over_warm_baseline_at_10s",2),
        @("remote_inbound_p95","p95","KiB/s/player",8), @("remote_outbound_p95","p95","KiB/s/player",24), @("combined_burst","max","KiB/s/player",64),
        @("ack_50_p95","p95","ms",180), @("ack_150_p95","p95","ms",380), @("convergence_150_p99","p99","ms",700)
    )
    $performanceMetrics = @($performanceDefinitions | ForEach-Object {
        $value = [double]$_[3]
        [ordered]@{name=$_[0];statistic=$_[1];unit=$_[2];threshold=$value;value=$value;samples=1800;minimumSamples=1000;passed=$true;diagnostic=$null;raw=@(1..1800 | ForEach-Object { $value })}
    })
    $performanceObservable = [ordered]@{schemaVersion=3;status="PASS";injection="";configuration=[ordered]@{players=12;launchedClients=1;warmupSeconds=60;minutes=30;latencyMs=@(50,150)};workload=[ordered]@{simulatedSeconds=1860;postWarmupSeconds=1800};metrics=$performanceMetrics;failures=@()}
    $studioSuites = @(Get-ReleaseReplayTaskMap | Where-Object surface -ceq "studio-raw" | ForEach-Object { @($_.suites) } | Select-Object -Unique)
    $runtimeRows = @($studioSuites | ForEach-Object {
        $suite = $_
        [ordered]@{suite=$suite;test="$suite-happy";class="happy";status="PASS"}
        [ordered]@{suite=$suite;test="$suite-rejection";class="failure";status="PASS"}
    }) + @(
        [ordered]@{suite="match";test="utilities";class="happy";status="PASS"},
        [ordered]@{suite="combat";test="combat-trade-rewind-current-veto-and-ledger-expiry";class="failure";status="PASS"},
        [ordered]@{suite="round";test="transition-atomic";class="failure";status="PASS"},
        [ordered]@{suite="match";test="spawn_fallback";class="failure";status="PASS"},
        [ordered]@{suite="match";test="score_ledger";class="failure";status="PASS"},
        [ordered]@{suite="round";test="reconnect";class="failure";status="PASS"},
        [ordered]@{suite="round";test="late-join";class="failure";status="PASS"},
        [ordered]@{suite="ui";test="localization";class="happy";status="PASS"},
        [ordered]@{suite="ui";test="accessibility";class="failure";status="PASS"},
        [ordered]@{suite="adversarial";test="performance";class="failure";status="PASS"},
        [ordered]@{suite="adversarial";test="production-coupled-twelve-principal-load";class="happy";status="PASS";observable=$performanceObservable}
    )
    $bootstrapReport = Join-Path $sourceEvidence "studio-bootstrap-input.json"
    $runtimeReport = Join-Path $sourceEvidence "studio-catalog-input.json"
    $rawCatalog = [ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;passed=$runtimeRows.Count;testCount=$runtimeRows.Count;results=$runtimeRows}
    $runtimeWitnesses = [System.Collections.Generic.List[object]]::new()
    $studioChildren = [System.Collections.Generic.List[object]]::new()
    foreach ($device in @("desktop","gamepad","phone","tablet")) {
        foreach ($latencyMs in @(50,150)) {
            $coordinateResult = [ordered]@{status="FOOD_CHAIN_TESTS_OK";device=$device;latencyMs=$latencyMs;runtimeWitnessed=$true;failed=0;passed=$runtimeRows.Count;testCount=$runtimeRows.Count;results=$runtimeRows}
            $rawChild = Join-Path $sourceEvidence "studio-catalog-raw-$device-$latencyMs.json"
            Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";kind="raw-catalog";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;device=$device;latencyMs=$latencyMs;runtimeWitnessed=$true;rawCatalog=$coordinateResult}) $rawChild 100
            $runtimeWitnesses.Add([ordered]@{device=$device;latencyMs=$latencyMs;status="PASS";runtimeWitnessed=$true;deviceProfile=[ordered]@{source="StudioDeviceSimulatorService";readbackMatched=$true};networkProfile=[ordered]@{source="StudioNetworkSettings";readbackMatched=$true};result=$coordinateResult;artifact=$rawChild})
            $studioChildren.Add([ordered]@{kind="raw-catalog";device=$device;latencyMs=$latencyMs;path=$rawChild})
        }
    }
    $studioCases = @(
        [ordered]@{schemaVersion=1;status="PASS";kind="studio-case";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;case="task23-round-6";expectedPlayers=6;processSeconds=1;endTestCount=1;editModeActive=$true;childProcessCount=0;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0}},
        [ordered]@{schemaVersion=1;status="PASS";kind="studio-case";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;case="task23-stress-8";expectedPlayers=8;processSeconds=1;endTestCount=1;editModeActive=$true;childProcessCount=0;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0}}
    )
    foreach ($case in $studioCases) {
        $casePath = Join-Path $sourceEvidence "studio-$($case.case).json"
        Write-FoodChainJson $case $casePath 50
        $studioChildren.Add([ordered]@{kind="studio-case";case=$case.case;expectedPlayers=$case.expectedPlayers;path=$casePath})
    }
    $catalogNames = @("gadgets","recipes","abilities","utilities","combat_trade_rewind","transition_atomic","ability_pipeline","spawn_fallback","score_ledger","persistence","receipts","reconnect","late-join","localization","accessibility","console","performance","critical-injections")
    $catalogEntries = @($catalogNames | ForEach-Object {
        $name = $_
        $indexes = [System.Collections.Generic.List[int]]::new()
        if ($name -cne "console") { 0..($runtimeRows.Count - 1) | Where-Object { Test-StudioCatalogRawResultEligibility -Category $name -Result $runtimeRows[$_] } | ForEach-Object { $indexes.Add($_) } }
        [ordered]@{name=$name;status="PASS";rawResultIndexes=@($indexes)}
    })
    $runtimeReportValue = [ordered]@{
        schemaVersion=1;status="PASS";producer="scripts/run-studio-multiplayer.ps1";studioProduced=$true;evidenceRole="candidate-catalog";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;terminal=$true;interrupted=$false;cleanupClosed=$true
        attempts=@([ordered]@{status="PASS"});cases=$studioCases;rawCatalog=$rawCatalog;runtimeWitnesses=@($runtimeWitnesses);evidenceChildren=@($studioChildren);catalogEntries=$catalogEntries
    }
    Add-StudioCatalogTargetedFixture -Report $runtimeReportValue -Children $studioChildren -Directory $sourceEvidence -Commit $commit -TreeSha $tree -PlaceSha256 $placeHash
    $runtimeReportValue.evidenceChildren = @($studioChildren)
    Write-FoodChainJson $runtimeReportValue $runtimeReport 100
    $bootstrapReportValue = $runtimeReportValue | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $bootstrapReportValue.evidenceRole = "premanifest-bootstrap"
    Write-FoodChainJson $bootstrapReportValue $bootstrapReport 100
    . (Join-Path $fixture "scripts/Project.Common.ps1")
    . (Join-Path $fixture "scripts/Release.Common.ps1")
    . (Join-Path $fixture "scripts/ReleaseReplay.Tasks.ps1")
    $positive = @(Invoke-ReleaseReplayTasks -Root $fixture -Commit $commit -TreeSha $tree -PlaceSha256 $placeHash -OutputDirectory $sourceEvidence -BuildReportPath $buildReport -RuntimeReportPath $bootstrapReport)
    . (Join-Path $PSScriptRoot "..\scripts\Project.Common.ps1")
    . (Join-Path $PSScriptRoot "..\scripts\Release.Common.ps1")
    . (Join-Path $PSScriptRoot "..\scripts\ReleaseReplay.Tasks.ps1")
    if ($positive.Count -ne 23 -or @($positive | Where-Object status -cne "PASS").Count -ne 0) { throw "FINAL_TEST_SEMANTIC_PREMANIFEST_INVALID" }
    $premanifest = Join-Path $sourceEvidence "premanifest-positive.json"
    $pre = [ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;mappedTaskCount=23;positiveCount=23;entries=$positive}
    Write-FoodChainJson $pre $premanifest 100
    $manifest = Join-Path $candidate "release-manifest.json"
    $release = Get-Content (Join-Path $fixture "config/release.json") -Raw | ConvertFrom-Json -Depth 20
    $children = @(($positive.artifact + @($runtimeReport) + @($studioChildren.path)) | Select-Object -Unique | ForEach-Object { [ordered]@{path=$_;sha256=Get-FoodChainSha256 $_} })
    $manifestValue = [ordered]@{schemaVersion=1;status="UNPUBLISHED_RELEASE_CANDIDATE";rcSha=$commit;treeSha=$tree;lane="task-23";hashDomain=[ordered]@{exclusions=@("release-manifest.json","verifier-attestation","F1","F2","F3","F4");identity=[ordered]@{rcSha=$commit;treeSha=$tree;lane="task-23"};buildSha256=Get-FoodChainSha256 $build;evidence=[ordered]@{premanifest=[ordered]@{path=$premanifest;sha256=Get-FoodChainSha256 $premanifest};studio=[ordered]@{path=$runtimeReport;sha256=Get-FoodChainSha256 $runtimeReport};children=$children};release=$release}}
    Write-FoodChainJson $manifestValue $manifest 40
    Set-FixtureReadOnly $build; Set-FixtureReadOnly $manifest; Set-FixtureReadOnly $candidate -Directory

    $handAuthoredStudioArtifact = Join-Path $sourceEvidence "studio-catalog-hand-authored.json"
    $handAuthoredStudio = $runtimeReportValue | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $handAuthoredStudio.PSObject.Properties.Remove("producer")
    $handAuthoredStudio.PSObject.Properties.Remove("studioProduced")
    Write-FoodChainJson $handAuthoredStudio $handAuthoredStudioArtifact 100
    $handAuthoredStudioPre = Get-Content -LiteralPath $premanifest -Raw | ConvertFrom-Json -Depth 100
    @($handAuthoredStudioPre.entries | Where-Object task -eq 3)[0].artifact = $handAuthoredStudioArtifact
    $handAuthoredStudioPrePath = Join-Path $sourceEvidence "premanifest-hand-authored-studio.json"
    Write-FoodChainJson $handAuthoredStudioPre $handAuthoredStudioPrePath 100
    $handAuthoredStudioManifest = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -Depth 100
    $handAuthoredStudioManifest.hashDomain.evidence.premanifest.path = $handAuthoredStudioPrePath
    $handAuthoredStudioManifest.hashDomain.evidence.premanifest.sha256 = Get-FoodChainSha256 $handAuthoredStudioPrePath
    $handAuthoredStudioManifest.hashDomain.evidence.children += [pscustomobject]@{path=$handAuthoredStudioArtifact;sha256=Get-FoodChainSha256 $handAuthoredStudioArtifact}
    $handAuthoredStudioManifestPath = Join-Path $sourceEvidence "release-manifest-hand-authored-studio.json"
    Write-FoodChainJson $handAuthoredStudioManifest $handAuthoredStudioManifestPath 100
    $syntheticStudioRun = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/FinalAudit.ps1"),"-Mode","compliance","-Commit",$commit,"-Plan",(Join-Path $fixture ".omo/plans/roblox-food-chain.md"),"-Manifest",$handAuthoredStudioManifestPath)
    Add-Check "f1-hand-authored-studio-catalog-refused" ($syntheticStudioRun.exitCode -ne 0 -and ($syntheticStudioRun.stdout+$syntheticStudioRun.stderr).Contains("FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:3:RELEASE_STUDIO_PROVENANCE_INVALID")) "exit=$($syntheticStudioRun.exitCode) output=$($syntheticStudioRun.stdout)$($syntheticStudioRun.stderr)"
    $forgedBuildArtifact = Join-Path $sourceEvidence "task-02-hand-authored.json"
    Write-FoodChainJson ([ordered]@{status="PASS";outputSha256=$placeHash;topology=[ordered]@{status="PASS"}}) $forgedBuildArtifact 20
    $forgedBuildPre = Get-Content -LiteralPath $premanifest -Raw | ConvertFrom-Json -Depth 100
    $forgedBuildPre.entries[1].artifact = $forgedBuildArtifact
    $forgedBuildPath = Join-Path $sourceEvidence "premanifest-forged-build.json"
    Write-FoodChainJson $forgedBuildPre $forgedBuildPath 100
    $forgedBuildManifest = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -Depth 100
    $forgedBuildManifest.hashDomain.evidence.premanifest.path = $forgedBuildPath
    $forgedBuildManifest.hashDomain.evidence.premanifest.sha256 = Get-FoodChainSha256 $forgedBuildPath
    $forgedBuildManifest.hashDomain.evidence.children += [pscustomobject]@{path=$forgedBuildArtifact;sha256=Get-FoodChainSha256 $forgedBuildArtifact}
    $forgedBuildManifestPath = Join-Path $sourceEvidence "release-manifest-forged-build.json"
    Write-FoodChainJson $forgedBuildManifest $forgedBuildManifestPath 100
    $forgedBuildRun = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/FinalAudit.ps1"),"-Mode","compliance","-Commit",$commit,"-Plan",(Join-Path $fixture ".omo/plans/roblox-food-chain.md"),"-Manifest",$forgedBuildManifestPath)
    Add-Check "f1-hand-authored-build-report-refused" ($forgedBuildRun.exitCode -ne 0 -and ($forgedBuildRun.stdout+$forgedBuildRun.stderr).Contains("FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:2:RELEASE_REPLAY_BUILD_PROVENANCE_INVALID")) "exit=$($forgedBuildRun.exitCode) output=$($forgedBuildRun.stdout)$($forgedBuildRun.stderr)"

    $forgedExternalArtifact = Join-Path $sourceEvidence "task-20-hand-authored.json"
    $forgedExternalReport = [ordered]@{status="PASS";activePairs=45;utilitiesPerPair=5;gadgets=4;seedsPerGadget=10000;failureDiagnostics=3}
    Write-FoodChainJson ([ordered]@{schemaVersion=1;task=20;rcSha=$commit;treeSha=$tree;workingDirectory=$fixture;command=$pwsh;arguments=@();exitCode=0;timedOut=$false;stdout=($forgedExternalReport|ConvertTo-Json -Compress);stderr=""}) $forgedExternalArtifact 20
    $forgedExternalPre = Get-Content -LiteralPath $premanifest -Raw | ConvertFrom-Json -Depth 100
    @($forgedExternalPre.entries | Where-Object task -eq 20)[0].artifact = $forgedExternalArtifact
    $forgedExternalPath = Join-Path $sourceEvidence "premanifest-forged-external.json"
    Write-FoodChainJson $forgedExternalPre $forgedExternalPath 100
    $forgedExternalManifest = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -Depth 100
    $forgedExternalManifest.hashDomain.evidence.premanifest.path = $forgedExternalPath
    $forgedExternalManifest.hashDomain.evidence.premanifest.sha256 = Get-FoodChainSha256 $forgedExternalPath
    $forgedExternalManifest.hashDomain.evidence.children += [pscustomobject]@{path=$forgedExternalArtifact;sha256=Get-FoodChainSha256 $forgedExternalArtifact}
    $forgedExternalManifestPath = Join-Path $sourceEvidence "release-manifest-forged-external.json"
    Write-FoodChainJson $forgedExternalManifest $forgedExternalManifestPath 100
    $forgedExternalRun = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/FinalAudit.ps1"),"-Mode","compliance","-Commit",$commit,"-Plan",(Join-Path $fixture ".omo/plans/roblox-food-chain.md"),"-Manifest",$forgedExternalManifestPath)
    Add-Check "f1-hand-authored-external-cli-report-refused" ($forgedExternalRun.exitCode -ne 0 -and ($forgedExternalRun.stdout+$forgedExternalRun.stderr).Contains("FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:20:RELEASE_REPLAY_PROCESS_ENVELOPE_INVALID:20")) "exit=$($forgedExternalRun.exitCode) output=$($forgedExternalRun.stdout)$($forgedExternalRun.stderr)"

    $producerOnlyArtifact = Join-Path $sourceEvidence "studio-catalog-producer-only.json"
    $producerOnly = $runtimeReportValue | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $producerOnly.evidenceChildren = @()
    Write-FoodChainJson $producerOnly $producerOnlyArtifact 100
    $producerOnlyPre = Get-Content -LiteralPath $premanifest -Raw | ConvertFrom-Json -Depth 100
    @($producerOnlyPre.entries | Where-Object task -eq 22)[0].artifact = $producerOnlyArtifact
    $producerOnlyPrePath = Join-Path $sourceEvidence "premanifest-producer-only-task22.json"
    Write-FoodChainJson $producerOnlyPre $producerOnlyPrePath 100
    $producerOnlyManifest = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -Depth 100
    $producerOnlyManifest.hashDomain.evidence.premanifest.path = $producerOnlyPrePath
    $producerOnlyManifest.hashDomain.evidence.premanifest.sha256 = Get-FoodChainSha256 $producerOnlyPrePath
    $producerOnlyManifest.hashDomain.evidence.children += [pscustomobject]@{path=$producerOnlyArtifact;sha256=Get-FoodChainSha256 $producerOnlyArtifact}
    $producerOnlyManifestPath = Join-Path $sourceEvidence "release-manifest-producer-only-task22.json"
    Write-FoodChainJson $producerOnlyManifest $producerOnlyManifestPath 100
    $producerOnlyRun = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/FinalAudit.ps1"),"-Mode","compliance","-Commit",$commit,"-Plan",(Join-Path $fixture ".omo/plans/roblox-food-chain.md"),"-Manifest",$producerOnlyManifestPath)
    Add-Check "f1-task22-producer-only-without-captures-refused" ($producerOnlyRun.exitCode -ne 0 -and ($producerOnlyRun.stdout+$producerOnlyRun.stderr).Contains("FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:22:RELEASE_STUDIO_EVIDENCE_CHILD_COUNT_INVALID:0")) "exit=$($producerOnlyRun.exitCode) output=$($producerOnlyRun.stdout)$($producerOnlyRun.stderr)"

    $contradictoryStudioArtifact = Join-Path $sourceEvidence "studio-catalog-contradictory.json"
    $contradictoryStudio = $runtimeReportValue | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    @($contradictoryStudio.rawCatalog.results | Where-Object test -ceq "combat-trade-rewind-current-veto-and-ledger-expiry")[0].status = "FAIL"
    Write-FoodChainJson $contradictoryStudio $contradictoryStudioArtifact 100
    $contradictoryStudioPre = Get-Content -LiteralPath $premanifest -Raw | ConvertFrom-Json -Depth 100
    @($contradictoryStudioPre.entries | Where-Object task -eq 12)[0].artifact = $contradictoryStudioArtifact
    $contradictoryStudioPrePath = Join-Path $sourceEvidence "premanifest-contradictory-studio.json"
    Write-FoodChainJson $contradictoryStudioPre $contradictoryStudioPrePath 100
    $contradictoryStudioManifest = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -Depth 100
    $contradictoryStudioManifest.hashDomain.evidence.premanifest.path = $contradictoryStudioPrePath
    $contradictoryStudioManifest.hashDomain.evidence.premanifest.sha256 = Get-FoodChainSha256 $contradictoryStudioPrePath
    $contradictoryStudioManifest.hashDomain.evidence.children += [pscustomobject]@{path=$contradictoryStudioArtifact;sha256=Get-FoodChainSha256 $contradictoryStudioArtifact}
    $contradictoryStudioManifestPath = Join-Path $sourceEvidence "release-manifest-contradictory-studio.json"
    Write-FoodChainJson $contradictoryStudioManifest $contradictoryStudioManifestPath 100
    $contradictoryStudioRun = Invoke-Script $fixture @("-NoProfile","-NonInteractive","-File",(Join-Path $fixture "scripts/FinalAudit.ps1"),"-Mode","compliance","-Commit",$commit,"-Plan",(Join-Path $fixture ".omo/plans/roblox-food-chain.md"),"-Manifest",$contradictoryStudioManifestPath)
    Add-Check "f1-task12-contradictory-studio-capture-refused" ($contradictoryStudioRun.exitCode -ne 0 -and ($contradictoryStudioRun.stdout+$contradictoryStudioRun.stderr).Contains("FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:12:RELEASE_STUDIO_CATALOG_SOURCE_FAILED:combat_trade_rewind")) "exit=$($contradictoryStudioRun.exitCode) output=$($contradictoryStudioRun.stdout)$($contradictoryStudioRun.stderr)"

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
    $arbitraryStudio = [ordered]@{status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=(Get-FoodChainSha256 $build);cases=@([ordered]@{expectedPlayers=6;processSeconds=1;result=[ordered]@{projectErrors=0}},[ordered]@{expectedPlayers=8;processSeconds=1;result=[ordered]@{projectErrors=0}});rawCatalog=[ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;testCount=$rawResults.Count;results=$rawResults};runtimeWitnesses=$witnesses;catalogEntries=$entries}
    $arbitraryChildren = [System.Collections.Generic.List[object]]::new()
    Add-StudioCatalogTargetedFixture -Report $arbitraryStudio -Children $arbitraryChildren -Directory (Split-Path -Parent $studioReport) -Commit $commit -TreeSha $tree -PlaceSha256 (Get-FoodChainSha256 $build)
    Write-FoodChainJson $arbitraryStudio $studioReport 100

    $f3Record = @($registry.lanes | Where-Object lane -ceq "F3")[0]
    $openF3 = Invoke-Script $f3Record.worktree @("-NoProfile","-NonInteractive","-File",(Join-Path $f3Record.worktree "scripts/open-studio.ps1"),"-Place",(Join-Path $f3Record.candidate "food-chain.rbxlx"),"-Commit",$commit,"-Lane","F3","-ValidateOnly")
    Add-Check "f3-frozen-candidate-launch-validation" ($openF3.exitCode -eq 0 -and -not $openF3.timedOut) "exit=$($openF3.exitCode) stderr=$($openF3.stderr)"

    $f1Record = @($registry.lanes | Where-Object lane -ceq "F1")[0]
    $f1Run = Invoke-Script $f1Record.worktree @("-NoProfile","-NonInteractive","-File",(Join-Path $f1Record.worktree "scripts/qa.ps1"),"-Suite","final-compliance","-Commit",$commit,"-OutputDir",$f1Record.output,"-TimeoutSeconds","300","-Plan",(Join-Path $f1Record.worktree ".omo/plans/roblox-food-chain.md"),"-Manifest",(Join-Path $f1Record.candidate "release-manifest.json")) 420
    Add-Check "dispatcher-F1-accepts-producer-bound-replay" ($f1Run.exitCode -eq 0 -and -not $f1Run.timedOut) "exit=$($f1Run.exitCode) output=$($f1Run.stdout)$($f1Run.stderr)"
    foreach ($lane in @("F2","F4")) {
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
    $negativeTokens = @("self-report-only","FINAL_COMPLIANCE_TASK_ARTIFACT_SEMANTICS_INVALID:1","task02-self-report-only","RELEASE_REPLAY_BUILD_PROVENANCE_INVALID","task03-self-report-only","RELEASE_STUDIO_PROVENANCE_INVALID","task20-self-report-only","RELEASE_REPLAY_PROCESS_ENVELOPE_INVALID:20","task22-producer-only","RELEASE_STUDIO_EVIDENCE_CHILD_COUNT_INVALID:0","task12-contradictory","RELEASE_STUDIO_CATALOG_RAW_FAILED","contradictory-entry","FINAL_COMPLIANCE_TASK_EVIDENCE_CONTRADICTORY:1:observable")
    $missingNegativeTokens = @($negativeTokens | Where-Object { -not $f1Failures.Contains($_) })
    Add-Check "f1-production-negative-artifact-captures-real-rejections" ($missingNegativeTokens.Count -eq 0) "missing=$($missingNegativeTokens -join ',')"
    $f3Bypass = Invoke-Script $f3Record.worktree @("-NoProfile","-NonInteractive","-File",(Join-Path $f3Record.worktree "scripts/qa.ps1"),"-Suite","final-studio","-Commit",$commit,"-OutputDir",$f3Record.output,"-StudioReport",$studioReport)
    Add-Check "f3-arbitrary-report-parameter-refused" ($f3Bypass.exitCode -ne 0 -and ($f3Bypass.stdout+$f3Bypass.stderr).Contains("StudioReport")) "exit=$($f3Bypass.exitCode)"
    $missingReport = Get-Content -LiteralPath $studioReport -Raw | ConvertFrom-Json -Depth 100
    $missingReport | Add-Member -NotePropertyName producer -NotePropertyValue "scripts/run-studio-multiplayer.ps1"
    $missingReport | Add-Member -NotePropertyName studioProduced -NotePropertyValue $true
    $missingReport | Add-Member -NotePropertyName evidenceRole -NotePropertyValue "candidate-catalog"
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
