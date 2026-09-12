Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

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
    $envelope = [ordered]@{
        schemaVersion=1; task=$Task; command=$pwsh; arguments=$commandArguments; exitCode=$process.exitCode
        timedOut=$process.timedOut; stdout=$process.stdout; stderr=$process.stderr
    }
    Write-FoodChainJson $envelope $Artifact 30
    $report = if ($ReportPath -and (Test-Path -LiteralPath $ReportPath -PathType Leaf)) { Get-Content -LiteralPath $ReportPath -Raw | ConvertFrom-Json -Depth 100 } else { $null }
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
        [string]$PlaceSha256
    )
    $specifications = @(Get-ReleaseReplayTaskMap | Where-Object surface -ceq "studio-raw")
    $runtime = $null
    $reason = "RELEASE_REPLAY_RUNTIME_EVIDENCE_MISSING:$RuntimeReportPath"
    if (Test-Path -LiteralPath $RuntimeReportPath -PathType Leaf) {
        try {
            $runtime = Get-Content -LiteralPath $RuntimeReportPath -Raw | ConvertFrom-Json -Depth 100
            if ($runtime.rcSha -cne $Commit -or $runtime.treeSha -cne $TreeSha -or $runtime.placeSha256 -cne $PlaceSha256) {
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
    if ($null -eq $runtime) {
        $runtimeFailureArtifact = Join-Path (Split-Path -Parent $RuntimeReportPath) "runtime-prerequisite-failure.json"
        Write-FoodChainJson ([ordered]@{schemaVersion=1;status="FAIL";reason=$reason;requiredArtifact=$RuntimeReportPath;rcSha=$Commit;treeSha=$TreeSha;placeSha256=$PlaceSha256}) $runtimeFailureArtifact 20
    }
    foreach ($specification in $specifications) {
        if ($null -eq $runtime) {
            New-ReleaseReplayTaskEntry -Task $specification.task -Status "INCONCLUSIVE" -Criterion $specification.criterion -Invocation "Studio TestRunner raw catalog bound to rcSha/tree/place" -Observable $reason -Artifact $runtimeFailureArtifact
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

    $build = if (Test-Path -LiteralPath $BuildReportPath -PathType Leaf) { Get-Content -LiteralPath $BuildReportPath -Raw | ConvertFrom-Json -Depth 40 } else { $null }
    $buildPassed = $null -ne $build -and $build.status -ceq "PASS" -and $build.outputSha256 -ceq $PlaceSha256 -and $build.topology.status -ceq "PASS"
    $entries.Add((New-ReleaseReplayTaskEntry -Task 2 -Status $(if ($buildPassed) { "PASS" } else { "FAIL" }) -Criterion $map[1].criterion -Invocation "scripts/build.ps1 -Lane task-23" -Observable "status=$(if ($build) {$build.status}else{'<missing>'}) hashMatches=$($null -ne $build -and $build.outputSha256 -ceq $PlaceSha256) topology=$(if ($build) {$build.topology.status}else{'<missing>'})" -Artifact $BuildReportPath))

    foreach ($entry in @(Get-ReleaseReplayRuntimeEntries -RuntimeReportPath $RuntimeReportPath -Commit $Commit -TreeSha $TreeSha -PlaceSha256 $PlaceSha256)) { $entries.Add($entry) }

    $task20Report = Join-Path $OutputDirectory "task-20-input.json"
    $task20Status = "INCONCLUSIVE"
    $task20Observable = "RELEASE_REPLAY_TASK20_EVIDENCE_MISSING:$task20Report"
    if (Test-Path -LiteralPath $task20Report -PathType Leaf) {
        try {
            $task20 = Get-Content -LiteralPath $task20Report -Raw | ConvertFrom-Json -Depth 60
            $rows = @($task20.results)
            $identityMatches = $task20.rcSha -ceq $Commit -and $task20.treeSha -ceq $TreeSha -and $task20.placeSha256 -ceq $PlaceSha256
            $happy = @($rows | Where-Object { $_.class -ceq "happy" -and $_.status -ceq "PASS" })
            $failure = @($rows | Where-Object { $_.class -ceq "failure" -and $_.status -ceq "PASS" })
            if ($task20.status -ceq "PASS" -and $identityMatches -and $happy.Count -gt 0 -and $failure.Count -gt 0 -and @($rows | Where-Object status -cne "PASS").Count -eq 0) {
                $task20Status = "PASS"
                $task20Observable = "rows=$($rows.Count) happy=$($happy.Count) failure=$($failure.Count) identityMatches=True"
            } else {
                $task20Status = "FAIL"
                $task20Observable = "RELEASE_REPLAY_TASK20_EVIDENCE_FAILED:identityMatches=$identityMatches happy=$($happy.Count) failure=$($failure.Count)"
            }
        } catch {
            $task20Status = "FAIL"
            $task20Observable = "RELEASE_REPLAY_TASK20_EVIDENCE_MALFORMED:$($_.Exception.Message)"
        }
    }
    $task20Artifact = $task20Report
    if (-not (Test-Path -LiteralPath $task20Report -PathType Leaf)) {
        $task20Artifact = Join-Path $OutputDirectory "task-20-prerequisite-failure.json"
        Write-FoodChainJson ([ordered]@{schemaVersion=1;status="FAIL";reason=$task20Observable;requiredArtifact=$task20Report;rcSha=$Commit;treeSha=$TreeSha;placeSha256=$PlaceSha256}) $task20Artifact 20
    }
    $entries.Add((New-ReleaseReplayTaskEntry -Task 20 -Status $task20Status -Criterion $map[19].criterion -Invocation "tests/Test-Todo20Balance.ps1 exact-SHA raw result import" -Observable $task20Observable -Artifact $task20Artifact))

    $task23Report = Join-Path $OutputDirectory "task-23-report.json"
    $entries.Add((Invoke-ReleaseReplayProcessTask -Root $Root -Task 23 -Criterion $map[22].criterion -Script "tests/Test-Todo23Release.ps1" -Arguments @("-ReportPath", $task23Report) -Artifact (Join-Path $OutputDirectory "task-23-process.json") -ReportPath $task23Report))
    return @($entries | Sort-Object { [int]$_.task })
}
