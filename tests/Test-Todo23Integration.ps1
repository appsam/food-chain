[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Release.Common.ps1")
. (Join-Path $PSScriptRoot "StudioCatalogEvidenceFixture.Common.ps1")

$root = Get-FoodChainRoot
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$fixtureRoot = Join-Path $root ".tmp/todo23-integration-$([Guid]::NewGuid().ToString('N'))"
$checks = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) { $checks.Add([ordered]@{name=$Name;passed=$Passed;observable=$Observable}) }
function Expect-Failure([string]$Name, [scriptblock]$Action, [string]$Token) {
    $message = ""; try { & $Action } catch { $message = $_.Exception.Message }
    Add-Check $Name ($message.Contains($Token)) "expected=$Token actual=$message"
}
try {
    New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
    $zeroAttemptEnvelope = [ordered]@{status="PASS";terminal=$true;interrupted=$false;cleanupClosed=$true;attempts=@()}
    Expect-Failure "zero-attempt-evidence-refused" { Assert-ReleaseEvidenceEnvelope $zeroAttemptEnvelope } "RELEASE_EVIDENCE_ATTEMPTS_MISSING"

    if (-not $IsWindows) {
        Expect-Failure "windows-immutability-fails-closed-off-platform" { Set-ReleaseWindowsReadOnlyAcl -Path $fixtureRoot -Directory } "RELEASE_WINDOWS_IMMUTABILITY_UNSUPPORTED"
    }

    $build = Join-Path $fixtureRoot "food-chain.rbxlx"
    [IO.File]::WriteAllText($build, '<roblox version="4"/>', [Text.UTF8Encoding]::new($false))
    $freezeManifest = Join-Path $fixtureRoot "freeze-manifest.json"
    $freezeCandidate = Join-Path $fixtureRoot "frozen-candidate"
    Write-FoodChainJson ([ordered]@{rcSha=$commit;treeSha=$tree;hashDomain=[ordered]@{buildSha256=Get-FoodChainSha256 $build}}) $freezeManifest 20
    & (Join-Path $root "scripts/release.ps1") -Action Freeze -Commit $commit -BuildPath $build -ManifestPath $freezeManifest -CandidatePath $freezeCandidate | Out-Null
    if ($IsWindows) {
        $frozenBuild = Join-Path $freezeCandidate "food-chain.rbxlx"
        $frozenManifest = Join-Path $freezeCandidate "release-manifest.json"
        $writeDenied = $false; try { [IO.File]::AppendAllText($frozenBuild, "mutation") } catch { $writeDenied = $true }
        $createDenied = $false; try { [IO.File]::WriteAllText((Join-Path $freezeCandidate "created.txt"), "mutation") } catch { $createDenied = $true }
        $deleteDenied = $false; try { [IO.File]::Delete($frozenManifest) } catch { $deleteDenied = $true }
        Add-Check "windows-freeze-mutations-denied" ($writeDenied -and $createDenied -and $deleteDenied) "writeDenied=$writeDenied createDenied=$createDenied deleteDenied=$deleteDenied"
        & icacls.exe $freezeCandidate /reset /T /C | Out-Null
    } else {
        $frozenBuild = Join-Path $freezeCandidate "food-chain.rbxlx"
        Add-Check "unix-freeze-remains-enforced" (([IO.File]::GetUnixFileMode($frozenBuild) -band [IO.UnixFileMode]::UserWrite) -eq 0) "frozen build has no user-write bit"
        & chmod -R u+w $freezeCandidate
    }
    Remove-Item -LiteralPath $freezeCandidate -Recurse -Force
    $candidate = Join-Path $fixtureRoot "candidate-without-premanifest"
    Expect-Failure "candidate-before-premanifest-refused" { & (Join-Path $root "scripts/release.ps1") -Action CreateStudioCandidate -Commit $commit -BuildPath $build -CandidatePath $candidate | Out-Null } "RELEASE_ARGUMENT_REQUIRED:PremanifestPath"
    $artifacts = [System.Collections.Generic.List[string]]::new()
    $positive = [System.Collections.Generic.List[object]]::new()
    $negative = [System.Collections.Generic.List[object]]::new()
    foreach ($task in 1..23) {
        $positiveArtifact = Join-Path $fixtureRoot ("positive-{0:D2}.txt" -f $task)
        $negativeArtifact = Join-Path $fixtureRoot ("negative-{0:D2}.txt" -f $task)
        [IO.File]::WriteAllText($positiveArtifact, "positive-$task", [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText($negativeArtifact, "negative-$task", [Text.UTF8Encoding]::new($false))
        $artifacts.Add($positiveArtifact); $artifacts.Add($negativeArtifact)
        $positive.Add([ordered]@{task=$task;status="PASS";criterion="fixture";invocation="fixture-$task";observable="executed";artifact=$positiveArtifact})
        $negative.Add([ordered]@{task=$task;status="EXPECTED_FAILURE";fixture="fixture-$task";rejected=$true;expectedFailure="EXPECTED";capturedFailure="EXPECTED";invocation="fixture-$task";artifact=$negativeArtifact})
    }
    $premanifest = Join-Path $fixtureRoot "premanifest-positive.json"
    $negativePath = Join-Path $fixtureRoot "premanifest-negative.json"
    $placeHash = Get-FoodChainSha256 $build
    Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;lane="task-23";phase="premanifest";manifestRead=$false;manifestPresent=$false;mappedTaskCount=23;positiveCount=23;failures=@();entries=@($positive)}) $premanifest 60
    Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;lane="task-23";phase="premanifest";negativeCount=23;entries=@($negative)}) $negativePath 60
    $validCandidate = Join-Path $fixtureRoot "candidate-with-closed-premanifest"
    $created = & (Join-Path $root "scripts/release.ps1") -Action CreateStudioCandidate -Commit $commit -BuildPath $build -PremanifestPath $premanifest -CandidatePath $validCandidate | ConvertFrom-Json
    Add-Check "closed-premanifest-candidate-accepted" ($created.status -ceq "PASS" -and (Test-Path -LiteralPath (Join-Path $validCandidate "identity.json") -PathType Leaf)) "status=$($created.status) candidate=$validCandidate"
    if ($IsWindows) { & icacls.exe $validCandidate /reset /T /C | Out-Null } else { & chmod -R u+w $validCandidate }
    Remove-Item -LiteralPath $validCandidate -Recurse -Force
    Remove-Item -LiteralPath $artifacts[0] -Force
    Expect-Failure "premanifest-missing-child-refused" { & (Join-Path $root "scripts/release.ps1") -Action CreateStudioCandidate -Commit $commit -BuildPath $build -PremanifestPath $premanifest -CandidatePath (Join-Path $fixtureRoot "candidate-with-missing-child") | Out-Null } "RELEASE_EVIDENCE_CHILD_MISSING"

    $sixChild = Join-Path $fixtureRoot "studio-task23-round-6.json"
    $unrelatedChild = Join-Path $fixtureRoot "studio-unrelated-8.json"
    $rawCatalog = [ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;passed=1;testCount=1;results=@([ordered]@{suite="config";test="config-happy";class="happy";status="PASS"})}
    $runtimeWitnesses = [System.Collections.Generic.List[object]]::new()
    $rawDescriptors = [System.Collections.Generic.List[object]]::new()
    foreach ($device in @("desktop","gamepad","phone","tablet")) {
        foreach ($latencyMs in @(50,150)) {
            $coordinateResult = [ordered]@{status="FOOD_CHAIN_TESTS_OK";device=$device;latencyMs=$latencyMs;runtimeWitnessed=$true;failed=0;testCount=1;results=$rawCatalog.results}
            $rawChild = Join-Path $fixtureRoot "studio-catalog-raw-$device-$latencyMs.json"
            Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";kind="raw-catalog";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;device=$device;latencyMs=$latencyMs;runtimeWitnessed=$true;rawCatalog=$coordinateResult}) $rawChild 30
            $runtimeWitnesses.Add([ordered]@{device=$device;latencyMs=$latencyMs;status="PASS";runtimeWitnessed=$true;result=$coordinateResult})
            $rawDescriptors.Add([ordered]@{kind="raw-catalog";device=$device;latencyMs=$latencyMs;path=$rawChild})
        }
    }
    $sixCase = [ordered]@{schemaVersion=1;status="PASS";kind="studio-case";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;case="task23-round-6";expectedPlayers=6;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0}}
    $eightCase = [ordered]@{schemaVersion=1;status="PASS";kind="studio-case";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;case="task23-stress-8";expectedPlayers=8;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0}}
    $unrelatedCase = [ordered]@{schemaVersion=1;status="PASS";kind="studio-case";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;case="unrelated-stress-8";expectedPlayers=8;result=[ordered]@{status="FOOD_CHAIN_STUDIO_CASE_OK";projectErrors=0}}
    Write-FoodChainJson $sixCase $sixChild 30
    Write-FoodChainJson $unrelatedCase $unrelatedChild 30
    $studioReport = [ordered]@{
        status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;rawCatalog=$rawCatalog;runtimeWitnesses=@($runtimeWitnesses)
        cases=@(
            $sixCase,
            $eightCase
        )
        evidenceChildren=@($rawDescriptors) + @(
            [ordered]@{kind="studio-case";case="task23-round-6";expectedPlayers=6;path=$sixChild},
            [ordered]@{kind="studio-case";case="task23-stress-8";expectedPlayers=8;path=$unrelatedChild}
        )
    }
    $studioChildList = [System.Collections.Generic.List[object]]::new()
    foreach ($child in @($studioReport.evidenceChildren)) { $studioChildList.Add($child) }
    Add-StudioCatalogTargetedFixture -Report $studioReport -Children $studioChildList -Directory $fixtureRoot -Commit $commit -TreeSha $tree -PlaceSha256 $placeHash
    $studioReport.evidenceChildren = @($studioChildList)
    Expect-Failure "valid-unrelated-studio-child-substitution-refused" { Get-ReleaseStudioEvidencePaths -Report $studioReport -StudioPath (Join-Path $fixtureRoot "studio-catalog.json") -Root $root | Out-Null } "RELEASE_STUDIO_EVIDENCE_CHILD_PATH_INVALID"
    $eightChild = Join-Path $fixtureRoot "studio-task23-stress-8.json"
    Write-FoodChainJson $eightCase $eightChild 30
    $studioReport.evidenceChildren[9].path = $eightChild
    $studioPaths = @(Get-ReleaseStudioEvidencePaths -Report $studioReport -StudioPath (Join-Path $fixtureRoot "studio-catalog.json") -Root $root)
    Add-Check "exact-studio-children-accepted" ($studioPaths.Count -eq (11 + @($studioReport.targetedRuntimeWitnesses).Count) -and $studioPaths -contains $sixChild -and $studioPaths -contains $eightChild) "paths=$($studioPaths -join ',')"
} finally {
    if (Test-Path -LiteralPath $fixtureRoot) {
        if ($IsWindows) { & icacls.exe $fixtureRoot /reset /T /C | Out-Null } else { & chmod -R u+w $fixtureRoot }
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
    }
}
$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{schemaVersion=1;status=if($failed.Count -eq 0){"PASS"}else{"FAIL"};rcSha=$commit;checks=@($checks);failures=@($failed|ForEach-Object name);capturedAt=[DateTimeOffset]::Now.ToString("o")}
if ($ReportPath) { Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_REPORT_OUTSIDE_ROOT") 40 }
$result | ConvertTo-Json -Depth 40
if ($failed.Count -gt 0) { exit 1 }
