Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Release.Common.ps1")

function Get-ReleaseReplayTaskMap {
    @(
        [ordered]@{ task=1; surface="cli"; criterion="pinned toolchain and repository checks execute"; suites=@() },
        [ordered]@{ task=2; surface="build"; criterion="deterministic build and topology validation execute"; suites=@() },
        [ordered]@{ task=3; surface="studio-raw"; criterion="shared contracts reject malformed inputs and preserve deterministic state"; suites=@("config","decoder","rng","profile-store") },
        [ordered]@{ task=4; surface="studio-raw"; criterion="world geometry and blocked-route fixtures execute"; suites=@("world") },
        [ordered]@{ task=5; surface="studio-raw"; criterion="UI localization and layout behavior fixtures execute"; suites=@("ui") },
        [ordered]@{ task=6; surface="studio-raw"; criterion="cross-device input accept/reject fixtures execute"; suites=@("input") },
        [ordered]@{ task=7; surface="studio-raw"; criterion="round lifecycle and forged-transition fixtures execute"; suites=@("round") },
        [ordered]@{ task=8; surface="studio-raw"; criterion="spawn fairness and exhausted-socket fixtures execute"; suites=@("spawn") },
        [ordered]@{ task=9; surface="studio-raw"; criterion="inventory authority and replacement fixtures execute"; suites=@("inventory") },
        [ordered]@{ task=10; surface="studio-raw"; criterion="crafting timing and cancellation fixtures execute"; suites=@("crafting") },
        [ordered]@{ task=11; surface="studio-raw"; criterion="gadget transaction happy and interruption fixtures execute"; suites=@("gadget-transactions") },
        [ordered]@{ task=12; surface="studio-raw"; criterion="combat authority and boundary fixtures execute"; suites=@("combat") },
        [ordered]@{ task=13; surface="studio-raw"; criterion="match scoring, utility, and spawn fallback fixtures execute"; suites=@("match") },
        [ordered]@{ task=14; surface="studio-raw"; criterion="active ability pipeline accept/reject fixtures execute"; suites=@("ability_pipeline") },
        [ordered]@{ task=15; surface="studio-raw"; criterion="HUD topology, UI, and purchase denial fixtures execute"; suites=@("topology","ui","purchase-ui") },
        [ordered]@{ task=16; surface="studio-raw"; criterion="reward eligibility, AFK, and replay fixtures execute"; suites=@("rewards") },
        [ordered]@{ task=17; surface="studio-raw"; criterion="persistence lease, outage, and parity fixtures execute"; suites=@("persistence") },
        [ordered]@{ task=18; surface="studio-raw"; criterion="receipt idempotency and conflict fixtures execute"; suites=@("receipts","purchase-ui") },
        [ordered]@{ task=19; surface="studio-raw"; criterion="presentation and accessibility behavior fixtures execute"; suites=@("presentation") },
        [ordered]@{ task=20; surface="external-cli"; criterion="deterministic balance and injected gate fixtures execute"; suites=@() },
        [ordered]@{ task=21; surface="studio-raw"; criterion="adversarial happy and injected failure fixtures execute"; suites=@("adversarial") },
        [ordered]@{ task=22; surface="studio-raw"; criterion="bound N=6/N=8 catalog and cleanup behavior execute"; suites=@() },
        [ordered]@{ task=23; surface="cli"; criterion="release refusal, rollback, checklist, and evidence guards execute"; suites=@() }
    )
}

function New-ReleaseReplayTaskEntry {
    param(
        [int]$Task,
        [string]$Status,
        [string]$Criterion,
        [string]$Invocation,
        [string]$Observable,
        [string]$Artifact,
        [object[]]$RawResultReferences = @()
    )
    [ordered]@{
        task = $Task
        status = $Status
        criterion = $Criterion
        invocation = $Invocation
        observable = $Observable
        artifact = $Artifact
        rawResultReferences = @($RawResultReferences)
    }
}

function Invoke-ReleaseReplayProcessTask {
    param(
        [string]$Root,
        [int]$Task,
        [string]$Criterion,
        [string]$Script,
        [string[]]$Arguments,
        [string]$Artifact,
        [string]$ReportPath = "",
        [int]$TimeoutSeconds = 300
    )
    $pwsh = Get-FoodChainPowerShellPath
    $commandArguments = @("-NoProfile", "-NonInteractive", "-File", (Join-Path $Root $Script)) + $Arguments
    $process = Invoke-FoodChainProcess -FileName $pwsh -Arguments $commandArguments -WorkingDirectory $Root -TimeoutSeconds $TimeoutSeconds
    $sourceCommit = (& git -C $Root rev-parse HEAD).Trim()
    $sourceTree = (& git -C $Root rev-parse 'HEAD^{tree}').Trim()
    $envelope = [ordered]@{
        schemaVersion=1; task=$Task; rcSha=$sourceCommit; treeSha=$sourceTree; workingDirectory=[IO.Path]::GetFullPath($Root); command=$pwsh; arguments=$commandArguments; exitCode=$process.exitCode
        timedOut=$process.timedOut; stdout=$process.stdout; stderr=$process.stderr
    }
    Write-FoodChainJson $envelope $Artifact 30
    $report = if ($ReportPath -and (Test-Path -LiteralPath $ReportPath -PathType Leaf)) {
        Get-Content -LiteralPath $ReportPath -Raw | ConvertFrom-Json -Depth 100
    } elseif (-not $ReportPath) {
        try { $process.stdout | ConvertFrom-Json -Depth 100 } catch { $null }
    } else { $null }
    $passed = $process.exitCode -eq 0 -and -not $process.timedOut -and $null -ne $report -and $report.status -ceq "PASS"
    $status = if ($passed) { "PASS" } else { "FAIL" }
    $observable = "exit=$($process.exitCode) timedOut=$($process.timedOut) reportStatus=$(if ($report) { $report.status } else { '<missing>' })"
    New-ReleaseReplayTaskEntry -Task $Task -Status $status -Criterion $Criterion -Invocation "$pwsh $($commandArguments -join ' ')" -Observable $observable -Artifact $Artifact
}

function Get-ReleaseReplayRuntimeEntries {
    param(
        [string]$RuntimeReportPath,
        [string]$Commit,
        [string]$TreeSha,
        [string]$PlaceSha256,
        [switch]$NoFailureArtifact
    )
    $specifications = @(Get-ReleaseReplayTaskMap | Where-Object surface -ceq "studio-raw")
    $runtime = $null
    $reason = "RELEASE_REPLAY_RUNTIME_EVIDENCE_MISSING:$RuntimeReportPath"
    if (Test-Path -LiteralPath $RuntimeReportPath -PathType Leaf) {
        try {
            $runtime = Get-Content -LiteralPath $RuntimeReportPath -Raw | ConvertFrom-Json -Depth 100
            if ((Get-ReleaseProperty $runtime "evidenceRole") -cne "premanifest-bootstrap") {
                $reason = "RELEASE_REPLAY_RUNTIME_NOT_BOOTSTRAP"
                $runtime = $null
            } elseif ($runtime.rcSha -cne $Commit -or $runtime.treeSha -cne $TreeSha -or $runtime.placeSha256 -cne $PlaceSha256) {
                $reason = "RELEASE_REPLAY_RUNTIME_EVIDENCE_STALE"
                $runtime = $null
            } elseif (@($runtime.PSObject.Properties.Name) -notcontains "rawCatalog") {
                $reason = "RELEASE_REPLAY_RUNTIME_RAW_RESULTS_MISSING"
                $runtime = $null
            } elseif ($runtime.status -cne "PASS" -or $null -eq $runtime.rawCatalog -or $runtime.rawCatalog.status -cne "FOOD_CHAIN_TESTS_OK" -or $runtime.rawCatalog.failed -ne 0) {
                $reason = "RELEASE_REPLAY_RUNTIME_EVIDENCE_FAILED"
                $runtime = $null
            } elseif ((@($runtime.PSObject.Properties.Name) -contains "interrupted" -and $runtime.interrupted) -or (@($runtime.PSObject.Properties.Name) -contains "terminal" -and -not $runtime.terminal) -or (@($runtime.PSObject.Properties.Name) -contains "cleanupClosed" -and -not $runtime.cleanupClosed)) {
                $reason = "RELEASE_REPLAY_RUNTIME_EVIDENCE_INTERRUPTED"
                $runtime = $null
            } elseif (@($runtime.PSObject.Properties.Name) -contains "attempts" -and @($runtime.attempts | Where-Object { $_.status -cne "PASS" }).Count -gt 0) {
                $reason = "RELEASE_REPLAY_RUNTIME_EVIDENCE_FAILED_ATTEMPT_RETAINED"
                $runtime = $null
            } else {
                $allRows = @($runtime.rawCatalog.results)
                $malformedRows = @($allRows | Where-Object {
                    $names = @($_.PSObject.Properties.Name)
                    $names -notcontains "suite" -or $names -notcontains "test" -or $names -notcontains "class" -or $names -notcontains "status" -or
                        [string]::IsNullOrWhiteSpace([string]$_.suite) -or [string]::IsNullOrWhiteSpace([string]$_.test) -or $_.class -notin @("happy","failure")
                })
                if ($allRows.Count -le 0 -or $malformedRows.Count -gt 0 -or $runtime.rawCatalog.testCount -ne $allRows.Count -or $runtime.rawCatalog.passed -ne $allRows.Count -or @($allRows | Where-Object status -cne "PASS").Count -gt 0) {
                    $reason = "RELEASE_REPLAY_RUNTIME_RAW_RESULTS_CONTRADICTORY"
                    $runtime = $null
                }
            }
        } catch {
            $reason = "RELEASE_REPLAY_RUNTIME_EVIDENCE_MALFORMED:$($_.Exception.Message)"
            $runtime = $null
        }
    }
    $runtimeFailureArtifact = $null
    if ($null -eq $runtime -and -not $NoFailureArtifact) {
        $runtimeFailureArtifact = Join-Path (Split-Path -Parent $RuntimeReportPath) "runtime-prerequisite-failure.json"
        Write-FoodChainJson ([ordered]@{schemaVersion=1;status="FAIL";reason=$reason;requiredArtifact=$RuntimeReportPath;rcSha=$Commit;treeSha=$TreeSha;placeSha256=$PlaceSha256}) $runtimeFailureArtifact 20
    }
    foreach ($specification in $specifications) {
        if ($null -eq $runtime) {
            New-ReleaseReplayTaskEntry -Task $specification.task -Status "INCONCLUSIVE" -Criterion $specification.criterion -Invocation "Studio TestRunner raw catalog bound to rcSha/tree/place" -Observable $reason -Artifact $(if ($runtimeFailureArtifact) { $runtimeFailureArtifact } else { $RuntimeReportPath })
            continue
        }
        if ($specification.task -eq 22) {
            try {
                $cases = @($runtime.cases)
                $counts = @($cases | ForEach-Object { [int]$_.expectedPlayers } | Sort-Object)
                $passed = @(Compare-Object $counts @(6,8)).Count -eq 0 -and @($cases | Where-Object {
                    $_.result.status -cne "FOOD_CHAIN_STUDIO_CASE_OK" -or $_.result.projectErrors -ne 0 -or $_.endTestCount -ne 1 -or -not $_.editModeActive -or $_.childProcessCount -ne 0
                }).Count -eq 0
                New-ReleaseReplayTaskEntry -Task 22 -Status $(if ($passed) { "PASS" } else { "FAIL" }) -Criterion $specification.criterion -Invocation "scripts/run-studio-multiplayer.ps1 -Lane task-23 -Players 6,8" -Observable "players=$($counts -join ',') exactTerminalCleanup=$passed" -Artifact $RuntimeReportPath
            } catch {
                New-ReleaseReplayTaskEntry -Task 22 -Status "FAIL" -Criterion $specification.criterion -Invocation "scripts/run-studio-multiplayer.ps1 -Lane task-23 -Players 6,8" -Observable "RELEASE_REPLAY_TASK22_CASES_MALFORMED:$($_.Exception.Message)" -Artifact $RuntimeReportPath
            }
            continue
        }
        $rows = @($runtime.rawCatalog.results)
        $indexes = [System.Collections.Generic.List[int]]::new()
        foreach ($suite in $specification.suites) {
            $matches = @($rows | Where-Object { $_.suite -ceq $suite })
            if ($matches.Count -eq 0) { continue }
            for ($index = 0; $index -lt $rows.Count; $index++) { if ($rows[$index].suite -ceq $suite) { $indexes.Add($index) } }
        }
        $selected = @($indexes | Select-Object -Unique | ForEach-Object { $rows[$_] })
        $happy = @($selected | Where-Object { $_.class -ceq "happy" })
        $failure = @($selected | Where-Object { $_.class -ceq "failure" })
        $failed = @($selected | Where-Object { $_.status -cne "PASS" })
        $passed = $selected.Count -gt 0 -and $happy.Count -gt 0 -and $failure.Count -gt 0 -and $failed.Count -eq 0
        $references = @($indexes | Select-Object -Unique | ForEach-Object { [ordered]@{ index=[int]$_; suite=$rows[$_].suite; test=$rows[$_].test; class=$rows[$_].class; status=$rows[$_].status } })
        New-ReleaseReplayTaskEntry -Task $specification.task -Status $(if ($passed) { "PASS" } else { "FAIL" }) -Criterion $specification.criterion -Invocation "TestRunner suite selectors: $($specification.suites -join ',')" -Observable "selected=$($selected.Count) happy=$($happy.Count) failure=$($failure.Count) failed=$($failed.Count)" -Artifact $RuntimeReportPath -RawResultReferences $references
    }
}

function Invoke-ReleaseReplayTasks {
    param(
        [string]$Root,
        [string]$Commit,
        [string]$TreeSha,
        [string]$PlaceSha256,
        [string]$OutputDirectory,
        [string]$BuildReportPath,
        [string]$RuntimeReportPath
    )
    $entries = [System.Collections.Generic.List[object]]::new()
    $map = @(Get-ReleaseReplayTaskMap)
    $checkReport = Join-Path $OutputDirectory "task-01-check.json"
    $entries.Add((Invoke-ReleaseReplayProcessTask -Root $Root -Task 1 -Criterion $map[0].criterion -Script "scripts/check.ps1" -Arguments @("-ReportPath", $checkReport) -Artifact (Join-Path $OutputDirectory "task-01-process.json") -ReportPath $checkReport))

    $task2Report = Join-Path $OutputDirectory "task-02-report.json"
    $task2Output = Join-Path $OutputDirectory "task-02-build.rbxlx"
    $task2Sourcemap = Join-Path $OutputDirectory "task-02-sourcemap.json"
    $task2Entry = Invoke-ReleaseReplayProcessTask -Root $Root -Task 2 -Criterion $map[1].criterion -Script "scripts/build.ps1" -Arguments @("-Lane","task-23","-OutputPath",$task2Output,"-SourcemapPath",$task2Sourcemap,"-ReportPath",$task2Report) -Artifact (Join-Path $OutputDirectory "task-02-process.json") -ReportPath $task2Report
    $task2Value = if (Test-Path -LiteralPath $task2Report -PathType Leaf) { Get-ReleaseJson $task2Report } else { $null }
    $task2Passed = $task2Entry.status -ceq "PASS" -and $null -ne $task2Value -and $task2Value.outputSha256 -ceq $PlaceSha256 -and $task2Value.topology.status -ceq "PASS" -and $task2Value.sourcemapInspection.status -ceq "PASS"
    $task2Entry.status = if ($task2Passed) { "PASS" } else { "FAIL" }
    $task2Entry.observable = "exit=$(if($task2Value){0}else{'<missing>'}) timedOut=False reportStatus=$(if($task2Value){$task2Value.status}else{'<missing>'}) rcShaMatches=$($null -ne $task2Value -and $task2Value.buildBinding.commitSha -ceq $Commit) treeShaMatches=$($null -ne $task2Value -and $task2Value.buildBinding.treeSha -ceq $TreeSha) buildHashMatches=$($null -ne $task2Value -and $task2Value.outputSha256 -ceq $PlaceSha256) topology=$(if($task2Value){$task2Value.topology.status}else{'<missing>'}) sourcemap=$(if($task2Value){$task2Value.sourcemapInspection.status}else{'<missing>'})"
    $entries.Add($task2Entry)

    foreach ($entry in @(Get-ReleaseReplayRuntimeEntries -RuntimeReportPath $RuntimeReportPath -Commit $Commit -TreeSha $TreeSha -PlaceSha256 $PlaceSha256)) { $entries.Add($entry) }

    $task20Entry = Invoke-ReleaseReplayProcessTask -Root $Root -Task 20 -Criterion $map[19].criterion -Script "tests/Test-Todo20Balance.ps1" -Arguments @() -Artifact (Join-Path $OutputDirectory "task-20-process.json")
    try { $task20Report = (Get-ReleaseJson $task20Entry.artifact).stdout | ConvertFrom-Json -Depth 40 } catch { $task20Report = $null }
    $task20Entry.observable = "exit=$(if($task20Report){0}else{'<missing>'}) timedOut=False reportStatus=$(if($task20Report){$task20Report.status}else{'<missing>'}) activePairs=$(if($task20Report){$task20Report.activePairs}else{'<missing>'}) utilitiesPerPair=$(if($task20Report){$task20Report.utilitiesPerPair}else{'<missing>'}) gadgets=$(if($task20Report){$task20Report.gadgets}else{'<missing>'}) seedsPerGadget=$(if($task20Report){$task20Report.seedsPerGadget}else{'<missing>'}) failureDiagnostics=$(if($task20Report){$task20Report.failureDiagnostics}else{'<missing>'})"
    $entries.Add($task20Entry)

    $task23Report = Join-Path $OutputDirectory "task-23-report.json"
    $entries.Add((Invoke-ReleaseReplayProcessTask -Root $Root -Task 23 -Criterion $map[22].criterion -Script "tests/Test-Todo23Release.ps1" -Arguments @("-ReportPath", $task23Report) -Artifact (Join-Path $OutputDirectory "task-23-process.json") -ReportPath $task23Report))
    return @($entries | Sort-Object { [int]$_.task })
}

function Get-ValidatedReleaseReplayTaskEntry {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)]$Entry,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$TreeSha,
        [Parameter(Mandatory)][string]$PlaceSha256,
        [object[]]$EvidenceChildren = @()
    )
    $task = [int](Get-ReleaseProperty $Entry "task")
    $artifact = [IO.Path]::GetFullPath([string](Get-ReleaseProperty $Entry "artifact"))
    $map = @(Get-ReleaseReplayTaskMap)
    $specification = @($map | Where-Object { [int]$_.task -eq $task })
    if ($specification.Count -ne 1) { throw "RELEASE_REPLAY_VALIDATOR_TASK_UNKNOWN:$task" }

    if ($task -in @(1,2,20,23)) {
        $envelope = Get-ReleaseJson $artifact
        if ($task -eq 2 -and @($envelope.PSObject.Properties.Name | Where-Object { $_ -in @("task","rcSha","treeSha","workingDirectory","command","arguments","exitCode","timedOut","stdout","stderr") }).Count -ne 10) { throw "RELEASE_REPLAY_BUILD_PROVENANCE_INVALID" }
        $expectedScript = @{1="scripts/check.ps1";2="scripts/build.ps1";20="tests/Test-Todo20Balance.ps1";23="tests/Test-Todo23Release.ps1"}[$task]
        $arguments = @((Get-ReleaseProperty $envelope "arguments") | ForEach-Object { [string]$_ })
        $workingDirectory = [IO.Path]::GetFullPath([string](Get-ReleaseProperty $envelope "workingDirectory"))
        if (-not (Test-Path -LiteralPath $workingDirectory -PathType Container)) { throw "RELEASE_REPLAY_PROCESS_SOURCE_MISSING:$task" }
        $observedCommit = (& git -C $workingDirectory rev-parse HEAD 2>$null | Out-String).Trim()
        $observedTree = (& git -C $workingDirectory rev-parse 'HEAD^{tree}' 2>$null | Out-String).Trim()
        $observedStatus = (& git -C $workingDirectory status --porcelain=v1 --untracked-files=all 2>$null | Out-String).Trim()
        $expectedPrefix = @("-NoProfile","-NonInteractive","-File")
        $scriptArgument = if ($arguments.Count -ge 4) { [IO.Path]::GetFullPath($arguments[3]) } else { "" }
        $commandName = [IO.Path]::GetFileName([string](Get-ReleaseProperty $envelope "command"))
        if ([int](Get-ReleaseProperty $envelope "task") -ne $task -or (Get-ReleaseProperty $envelope "rcSha") -cne $Commit -or (Get-ReleaseProperty $envelope "treeSha") -cne $TreeSha -or
            $observedCommit -cne $Commit -or $observedTree -cne $TreeSha -or -not [string]::IsNullOrWhiteSpace($observedStatus) -or
            [int](Get-ReleaseProperty $envelope "exitCode") -ne 0 -or [bool](Get-ReleaseProperty $envelope "timedOut") -or
            -not [string]::IsNullOrWhiteSpace([string](Get-ReleaseProperty $envelope "stderr")) -or $commandName -notin @("pwsh","pwsh.exe") -or
            $arguments.Count -lt 4 -or @(Compare-Object $arguments[0..2] $expectedPrefix -SyncWindow 0).Count -ne 0 -or
            $scriptArgument -cne [IO.Path]::GetFullPath((Join-Path $workingDirectory $expectedScript))) {
            throw "RELEASE_REPLAY_PROCESS_ENVELOPE_INVALID:$task"
        }
        if ($task -eq 20 -and $arguments.Count -ne 4) { throw "RELEASE_REPLAY_PROCESS_ARGUMENTS_INVALID:$task" }
        if ($task -in @(1,23)) {
            if ($arguments.Count -ne 6 -or $arguments[4] -cne "-ReportPath") { throw "RELEASE_REPLAY_PROCESS_ARGUMENTS_INVALID:$task" }
        }
        if ($task -eq 2) {
            $expectedNames = @("-Lane","task-23","-OutputPath","-SourcemapPath","-ReportPath")
            if ($arguments.Count -ne 12 -or $arguments[4] -cne $expectedNames[0] -or $arguments[5] -cne $expectedNames[1] -or $arguments[6] -cne $expectedNames[2] -or $arguments[8] -cne $expectedNames[3] -or $arguments[10] -cne $expectedNames[4]) { throw "RELEASE_REPLAY_BUILD_PROVENANCE_INVALID" }
        }
        try { $report = [string](Get-ReleaseProperty $envelope "stdout") | ConvertFrom-Json -Depth 100 } catch { throw "RELEASE_REPLAY_PROCESS_STDOUT_INVALID:$task" }
        $passed = (Get-ReleaseProperty $report "status") -ceq "PASS"
        if ($task -in @(1,23)) {
            $checks = @(Get-ReleaseProperty $report "checks")
            $passed = $passed -and $checks.Count -gt 0 -and @($checks | Where-Object { -not [bool](Get-ReleaseProperty $_ "passed") }).Count -eq 0
        } elseif ($task -eq 2) {
            $output = [IO.Path]::GetFullPath($arguments[7])
            $sourcemap = [IO.Path]::GetFullPath($arguments[9])
            $binding = Get-ReleaseProperty $report "buildBinding"
            $passed = $passed -and (Get-ReleaseProperty $report "root") -ceq $workingDirectory -and (Get-ReleaseProperty $report "output") -ceq $output -and
                (Get-ReleaseProperty $report "sourcemap") -ceq $sourcemap -and (Get-ReleaseProperty $report "outputSha256") -ceq $PlaceSha256 -and
                (Get-ReleaseProperty $binding "commitSha") -ceq $Commit -and (Get-ReleaseProperty $binding "treeSha") -ceq $TreeSha -and [bool](Get-ReleaseProperty $binding "sourcesClean") -and
                (Get-ReleaseProperty $binding "lane") -ceq "task-23" -and (Get-ReleaseProperty (Get-ReleaseProperty $report "topology") "status") -ceq "PASS" -and
                (Get-ReleaseProperty (Get-ReleaseProperty $report "sourcemapInspection") "status") -ceq "PASS" -and
                (Test-Path -LiteralPath $output -PathType Leaf) -and (Get-FoodChainSha256 $output) -ceq $PlaceSha256 -and
                (Test-Path -LiteralPath $sourcemap -PathType Leaf) -and (Get-FoodChainSha256 $sourcemap) -ceq (Get-ReleaseProperty $report "sourcemapSha256")
        } else {
            $passed = $passed -and [int](Get-ReleaseProperty $report "activePairs") -eq 45 -and [int](Get-ReleaseProperty $report "utilitiesPerPair") -eq 5 -and
                [int](Get-ReleaseProperty $report "gadgets") -eq 4 -and [int](Get-ReleaseProperty $report "seedsPerGadget") -eq 10000 -and [int](Get-ReleaseProperty $report "failureDiagnostics") -eq 3
        }
        if (-not $passed) { throw "RELEASE_REPLAY_PROCESS_REPORT_INVALID:$task" }
        $observable = if ($task -eq 2) {
            "exit=0 timedOut=False reportStatus=PASS rcShaMatches=True treeShaMatches=True buildHashMatches=True topology=PASS sourcemap=PASS"
        } elseif ($task -eq 20) {
            "exit=0 timedOut=False reportStatus=PASS activePairs=$([int](Get-ReleaseProperty $report 'activePairs')) utilitiesPerPair=$([int](Get-ReleaseProperty $report 'utilitiesPerPair')) gadgets=$([int](Get-ReleaseProperty $report 'gadgets')) seedsPerGadget=$([int](Get-ReleaseProperty $report 'seedsPerGadget')) failureDiagnostics=$([int](Get-ReleaseProperty $report 'failureDiagnostics'))"
        } else {
            "exit=$([int](Get-ReleaseProperty $envelope 'exitCode')) timedOut=$([bool](Get-ReleaseProperty $envelope 'timedOut')) reportStatus=$([string](Get-ReleaseProperty $report 'status'))"
        }
        return New-ReleaseReplayTaskEntry -Task $task -Status "PASS" -Criterion $specification[0].criterion -Invocation "$([string](Get-ReleaseProperty $envelope 'command')) $($arguments -join ' ')" -Observable $observable -Artifact $artifact
    }

    $runtime = Get-ReleaseJson $artifact
    $producerPaths = @(Get-ValidatedStudioProducedEvidencePaths -Report $runtime -StudioPath $artifact -Commit $Commit -TreeSha $TreeSha -PlaceSha256 $PlaceSha256 -AllowPremanifestBootstrap)
    foreach ($path in $producerPaths) {
        $absolute = [IO.Path]::GetFullPath($path)
        $child = @($EvidenceChildren | Where-Object { [IO.Path]::GetFullPath([string](Get-ReleaseProperty $_ "path")) -ceq $absolute })
        if ($child.Count -ne 1 -or (Get-FoodChainSha256 $absolute) -cne (Get-ReleaseProperty $child[0] "sha256")) { throw "RELEASE_STUDIO_PROVENANCE_CHILD_UNBOUND:${task}:$absolute" }
    }
    $validated = @(Get-ReleaseReplayRuntimeEntries -RuntimeReportPath $artifact -Commit $Commit -TreeSha $TreeSha -PlaceSha256 $PlaceSha256 -NoFailureArtifact | Where-Object { [int]$_.task -eq $task })
    if ($validated.Count -ne 1 -or $validated[0].status -cne "PASS") { throw "RELEASE_REPLAY_STUDIO_RAW_INVALID:$task" }
    $validated[0]["producerEvidencePaths"] = $producerPaths
    return $validated[0]
}
