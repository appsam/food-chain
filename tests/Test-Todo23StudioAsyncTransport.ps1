[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$runnerPath = Join-Path $root "scripts/run-studio-multiplayer.ps1"
$checks = [System.Collections.Generic.List[object]]::new()

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

function Import-RunnerFunction([string]$Name) {
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($runnerPath, [ref]$tokens, [ref]$errors)
    if (@($errors).Count -ne 0) { throw "TODO23_ASYNC_RUNNER_PARSE_FAILED: $($errors[0].Message)" }
    $functionAst = @($ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $Name }, $true))
    if ($functionAst.Count -ne 1) { throw "TODO23_ASYNC_FUNCTION_MISSING: $Name" }
    Set-Item -Path "Function:script:$Name" -Value $functionAst[0].Body.GetScriptBlock()
}

$script:fixtureMode = "pass"
$script:fixturePollCount = 0
$script:fixtureRequests = [System.Collections.Generic.List[object]]::new()
$script:fixtureToken = $null
$script:fixtureStopFails = $false
$script:fixtureCleanupRemaining = @()
$script:fixtureCurrentCandidates = @()
$script:fixtureKilledIds = [System.Collections.Generic.List[int]]::new()

function Invoke-McpJson {
    param([string]$Operation, [string]$StudioId, [string]$Code, [int]$TimeoutSeconds, [string]$DataModelType = "Edit")
    $script:fixtureRequests.Add([ordered]@{ operation=$Operation; studioId=$StudioId; code=$Code; timeoutSeconds=$TimeoutSeconds; dataModelType=$DataModelType })
    if ($Operation -ceq "StopPlay") {
        if ($script:fixtureStopFails) { throw "FIXTURE_STOP_PLAY_FAILED" }
        $payload = [ordered]@{ state="GAME_STOPPED" }
    } elseif ($Code.Contains("FOOD_CHAIN_ASYNC_START_ACCEPTED", [StringComparison]::Ordinal)) {
        $match = [regex]::Match($Code, 'local token = "([0-9a-f]+)"')
        if (-not $match.Success) { throw "TODO23_ASYNC_FIXTURE_TOKEN_NOT_FOUND" }
        $script:fixtureToken = $match.Groups[1].Value
        if ($script:fixtureMode -ceq "startfail") { throw "FIXTURE_START_FAILED" }
        $payload = [ordered]@{ token=$script:fixtureToken; state="RUNNING" }
    } elseif ($Code.Contains("FOOD_CHAIN_ASYNC_POLL", [StringComparison]::Ordinal)) {
        $script:fixturePollCount++
        if ($script:fixtureMode -ceq "stale") {
            $payload = [ordered]@{ token=$script:fixtureToken; state="MISSING" }
        } elseif ($script:fixtureMode -ceq "mismatch") {
            $payload = [ordered]@{ token="00000000000000000000000000000000"; state="PASS"; result='{"status":"WRONG"}' }
        } elseif ($script:fixtureMode -ceq "running") {
            $payload = [ordered]@{ token=$script:fixtureToken; state="RUNNING" }
        } elseif ($script:fixtureMode -ceq "late") {
            Start-Sleep -Milliseconds 6200
            $payload = [ordered]@{ token=$script:fixtureToken; state="PASS"; result='{"status":"LATE_PASS_MUST_BE_REJECTED"}' }
        } elseif ($script:fixturePollCount -eq 1) {
            $payload = [ordered]@{ token=$script:fixtureToken; state="RUNNING" }
        } else {
            $payload = [ordered]@{ token=$script:fixtureToken; state="PASS"; result='{"status":"FOOD_CHAIN_ASYNC_FIXTURE_OK"}' }
        }
    } elseif ($Code.Contains("FOOD_CHAIN_ASYNC_CANCEL", [StringComparison]::Ordinal)) {
        $payload = [ordered]@{ token=$script:fixtureToken; state="CANCEL_REQUESTED"; canLeave=$true }
    } elseif ($Code.Contains("FOOD_CHAIN_ASYNC_STATE_REMOVED", [StringComparison]::Ordinal)) {
        $payload = [ordered]@{ token=$script:fixtureToken; state="REMOVED" }
    } else {
        throw "TODO23_ASYNC_FIXTURE_UNEXPECTED_CODE"
    }
    $json = $payload | ConvertTo-Json -Compress
    return [ordered]@{ payload=[ordered]@{isError=$false;text=$json;parsed=$json} }
}

function Wait-TestCleanup {
    param([int[]]$BaselinePids, [int]$TimeoutSeconds = 15, [double]$StabilizationSeconds = 2)
    return [ordered]@{seconds=0.01;stabilizedSeconds=0.01;remaining=@($script:fixtureCleanupRemaining)}
}

function Get-NewTestProcesses {
    param([int[]]$BaselinePids)
    return @($script:fixtureCurrentCandidates)
}

function Get-Process {
    [CmdletBinding()]
    param([int]$Id)
    $record = [pscustomobject]@{Id=$Id}
    $record | Add-Member -MemberType ScriptMethod -Name Kill -Value { param([bool]$EntireProcessTree) $script:fixtureKilledIds.Add([int]$this.Id) }
    return $record
}

try {
    Import-RunnerFunction "Convert-EmbeddedJson"
    Import-RunnerFunction "Get-OwnedStudioTestProcesses"
    Import-RunnerFunction "Remove-StudioAsyncState"
    Import-RunnerFunction "Stop-StudioAsyncTest"
    Import-RunnerFunction "Invoke-StudioAsyncTest"

    $script:baselineProcessIds = @(100)
    $script:studioQaRuntime = [ordered]@{processNames=@("RobloxStudio", "RobloxPlayer")}
    $script:studioQaPlacePath = "/fixture/food-chain.rbxlx"
    $pass = Invoke-StudioAsyncTest -StudioId "fixture-studio" -LaunchedPlayers 6 -TestArgument "fixture-case" -CommandTimeout 10 -PollIntervalMilliseconds 0
    $passRequests = @($script:fixtureRequests)
    Add-Check "start-poll-terminal-result" ($pass.status -ceq "FOOD_CHAIN_ASYNC_FIXTURE_OK" -and $script:fixturePollCount -eq 2) "status=$($pass.status) polls=$script:fixturePollCount requests=$($passRequests.Count)"
    Add-Check "short-mcp-calls-only" (@($passRequests | Where-Object { $_.timeoutSeconds -gt 30 }).Count -eq 0) "timeouts=$(@($passRequests.timeoutSeconds) -join ',')"
    Add-Check "start-and-poll-target-edit" (@($passRequests | Where-Object { $_.dataModelType -cne 'Edit' }).Count -eq 0) "datamodels=$(@($passRequests.dataModelType) -join ',')"

    foreach ($mode in @("stale", "mismatch")) {
        $script:fixtureMode = $mode
        $script:fixturePollCount = 0
        $script:fixtureRequests.Clear()
        $message = ""
        try { Invoke-StudioAsyncTest -StudioId "fixture-studio" -LaunchedPlayers 1 -TestArgument "fixture-$mode" -CommandTimeout 10 -PollIntervalMilliseconds 0 | Out-Null } catch { $message = $_.Exception.Message }
        $expected = if ($mode -ceq "stale") { "STUDIO_QA_ASYNC_STATE_MISSING" } else { "STUDIO_QA_ASYNC_TOKEN_MISMATCH" }
        Add-Check "$mode-result-rejected" ($message.Contains($expected, [StringComparison]::Ordinal)) "expected=$expected actual=$message"
        Add-Check "$mode-stops-play" (@($script:fixtureRequests | Where-Object { $_.operation -ceq 'StopPlay' }).Count -eq 1) "stopPlayCount=$(@($script:fixtureRequests | Where-Object { $_.operation -ceq 'StopPlay' }).Count)"
    }

    $script:fixtureMode = "running"
    $script:fixturePollCount = 0
    $script:fixtureRequests.Clear()
    $deadlineMessage = ""
    try { Invoke-StudioAsyncTest -StudioId "fixture-studio" -LaunchedPlayers 1 -TestArgument "fixture-deadline" -CommandTimeout 5 -PollIntervalMilliseconds 20 | Out-Null } catch { $deadlineMessage = $_.Exception.Message }
    Add-Check "global-deadline-bounded" ($deadlineMessage.Contains("STUDIO_QA_ASYNC_DEADLINE", [StringComparison]::Ordinal)) "message=$deadlineMessage polls=$script:fixturePollCount"
    Add-Check "deadline-stops-play" (@($script:fixtureRequests | Where-Object { $_.operation -ceq 'StopPlay' }).Count -eq 1) "requests=$($script:fixtureRequests.Count)"
    Add-Check "deadline-conditionally-leaves-client" (@($script:fixtureRequests | Where-Object { $_.dataModelType -ceq 'Client' -and $_.code.Contains('FOOD_CHAIN_ASYNC_CANCEL') }).Count -eq 1) "requests=$($script:fixtureRequests.Count)"
    Add-Check "cancel-cleans-owned-state" (@($script:fixtureRequests | Where-Object { $_.dataModelType -ceq 'Edit' -and $_.code.Contains('FOOD_CHAIN_ASYNC_STATE_REMOVED') }).Count -eq 1) "requests=$($script:fixtureRequests.Count)"
    $deadlineSecondsMatch = [regex]::Match($deadlineMessage, '"cancellationSeconds":([0-9.]+)')
    Add-Check "cleanup-budget-includes-state-removal" ($deadlineSecondsMatch.Success -and [double]$deadlineSecondsMatch.Groups[1].Value -le 15) "cancellationSeconds=$($deadlineSecondsMatch.Groups[1].Value)"

    $script:fixtureStopFails = $true
    $script:fixtureRequests.Clear()
    $stopFailureMessage = ""
    try { Invoke-StudioAsyncTest -StudioId "fixture-studio" -LaunchedPlayers 1 -TestArgument "fixture-stop-failure" -CommandTimeout 5 -PollIntervalMilliseconds 0 | Out-Null } catch { $stopFailureMessage = $_.Exception.Message }
    $script:fixtureStopFails = $false
    Add-Check "stop-failure-still-cleans" ($stopFailureMessage.Contains("FIXTURE_STOP_PLAY_FAILED") -and @($script:fixtureRequests | Where-Object { $_.code -and $_.code.Contains('FOOD_CHAIN_ASYNC_STATE_REMOVED') }).Count -eq 1) "message=$stopFailureMessage"

    $startedAt = [DateTimeOffset]::UtcNow
    $placePath = "/fixture/food chain.rbxlx"
    $fakeProcesses = @(
        [ordered]@{Id=201;ProcessName="RobloxStudio";StartTime=$startedAt.LocalDateTime;CommandLine="RobloxStudio -task StartServer -editpid 100 -localProjectFile `"$placePath`" -playTestSessionGuid abc"},
        [ordered]@{Id=202;ProcessName="RobloxStudio";StartTime=$startedAt.LocalDateTime;CommandLine="RobloxStudio -task StartClient -localProjectFile `"$placePath`" -playTestSessionGuid abc"},
        [ordered]@{Id=203;ProcessName="RobloxStudio";StartTime=$startedAt.LocalDateTime;CommandLine="RobloxStudio -task StartClient -localProjectFile `"$placePath.backup`" -playTestSessionGuid abc"},
        [ordered]@{Id=204;ProcessName="RobloxStudio";StartTime=$startedAt.AddMinutes(-10).LocalDateTime;CommandLine="RobloxStudio -task StartClient -localProjectFile `"$placePath`" -playTestSessionGuid abc"},
        [ordered]@{Id=205;ProcessName="RobloxStudio";StartTime=$startedAt.LocalDateTime;CommandLine="RobloxStudio /Users/example/unrelated.rbxlx"},
        [ordered]@{Id=206;ProcessName="RobloxStudio";StartTime=$startedAt.LocalDateTime;CommandLine="RobloxStudio -task StartClient -localProjectFile `"$placePath -playTestSessionGuid abc"},
        [ordered]@{Id=207;ProcessName="RobloxStudio";StartTime=$startedAt.LocalDateTime;CommandLine="RobloxStudio -task StartServer -editpid 999 -localProjectFile `"$placePath`" -playTestSessionGuid unrelated-guid"},
        [ordered]@{Id=208;ProcessName="RobloxStudio";StartTime=$startedAt.LocalDateTime;CommandLine="RobloxStudio -task StartClient -localProjectFile `"$placePath`" -playTestSessionGuid abc-extra"}
    )
    $owned = @(Get-OwnedStudioTestProcesses -Candidates $fakeProcesses -BaselinePids @(100) -PlacePath $placePath -StartedAt $startedAt)
    Add-Check "legitimate-owned-server-and-client-selected" ($owned.Count -eq 2 -and $owned.Id -contains 201 -and $owned.Id -contains 202) "ownedIds=$($owned.Id -join ',')"
    Add-Check "path-substring-rejected" ($owned.Id -notcontains 203) "ownedIds=$($owned.Id -join ',') pathSuffixId=203"
    Add-Check "session-prefix-rejected" ($owned.Id -notcontains 208) "ownedIds=$($owned.Id -join ',') sessionPrefixId=208"
    Add-Check "pre-start-client-rejected" ($owned.Id -notcontains 204) "ownedIds=$($owned.Id -join ',') preStartId=204"
    Add-Check "unrelated-new-window-preserved" ($owned.Id -notcontains 205 -and $owned.Id -notcontains 207) "ownedIds=$($owned.Id -join ',') unrelatedIds=205,207"
    Add-Check "malformed-argument-quoting-rejected" ($owned.Id -notcontains 206) "ownedIds=$($owned.Id -join ',') malformedId=206"

    $script:fixtureMode = "startfail"
    $script:fixtureRequests.Clear()
    $script:fixtureKilledIds.Clear()
    $script:fixtureCleanupRemaining = @(
        [ordered]@{Id=301;ProcessName="RobloxStudio";StartTime=[DateTime]::UtcNow.AddMinutes(1);CommandLine="RobloxStudio -task StartServer -editpid 100 -localProjectFile /fixture/food-chain.rbxlx -playTestSessionGuid unrelated-after-failed-start"}
    )
    $script:fixtureCurrentCandidates = @($script:fixtureCleanupRemaining)
    $failedStartMessage = ""
    try { Invoke-StudioAsyncTest -StudioId "fixture-studio" -LaunchedPlayers 1 -TestArgument "fixture-start-failure" -CommandTimeout 10 -PollIntervalMilliseconds 0 | Out-Null } catch { $failedStartMessage = $_.Exception.Message }
    Add-Check "failed-start-cannot-claim-process-ownership" ($failedStartMessage.Contains("FIXTURE_START_FAILED") -and $script:fixtureKilledIds.Count -eq 0) "message=$failedStartMessage killedIds=$($script:fixtureKilledIds -join ',')"

    $script:fixtureMode = "stale"
    $script:fixturePollCount = 0
    $script:fixtureRequests.Clear()
    $script:fixtureKilledIds.Clear()
    $ownedStart = [DateTime]::UtcNow
    $script:fixtureCleanupRemaining = @(
        [ordered]@{Id=401;ProcessName="RobloxStudio";StartTime=$ownedStart;CommandLine="RobloxStudio -task StartServer -editpid 100 -localProjectFile /fixture/food-chain.rbxlx -playTestSessionGuid pid-reuse-session"}
    )
    $script:fixtureCurrentCandidates = @(
        [ordered]@{Id=401;ProcessName="RobloxStudio";StartTime=$ownedStart.AddMinutes(1);CommandLine="RobloxStudio -task StartServer -editpid 100 -localProjectFile /fixture/food-chain.rbxlx -playTestSessionGuid pid-reuse-session"}
    )
    $pidReuseMessage = ""
    try { Invoke-StudioAsyncTest -StudioId "fixture-studio" -LaunchedPlayers 1 -TestArgument "fixture-pid-reuse" -CommandTimeout 10 -PollIntervalMilliseconds 0 | Out-Null } catch { $pidReuseMessage = $_.Exception.Message }
    Add-Check "pid-start-time-revalidation-prevents-reuse-kill" ($pidReuseMessage.Contains("STUDIO_QA_ASYNC_STATE_MISSING") -and $script:fixtureKilledIds.Count -eq 0) "message=$pidReuseMessage killedIds=$($script:fixtureKilledIds -join ',')"

    $script:fixtureMode = "late"
    $script:fixturePollCount = 0
    $script:fixtureRequests.Clear()
    $script:fixtureCleanupRemaining = @()
    $script:fixtureCurrentCandidates = @()
    $lateWatch = [Diagnostics.Stopwatch]::StartNew()
    $lateMessage = ""
    $lateResult = $null
    try { $lateResult = Invoke-StudioAsyncTest -StudioId "fixture-studio" -LaunchedPlayers 1 -TestArgument "fixture-late-pass" -CommandTimeout 6 -PollIntervalMilliseconds 0 } catch { $lateMessage = $_.Exception.Message }
    $lateWatch.Stop()
    Add-Check "terminal-pass-after-global-deadline-rejected" ($null -eq $lateResult -and $lateMessage.Contains("STUDIO_QA_ASYNC_DEADLINE")) "elapsedSeconds=$([Math]::Round($lateWatch.Elapsed.TotalSeconds,3)) result=$($lateResult | ConvertTo-Json -Compress) message=$lateMessage"
} catch {
    Add-Check "async-transport-execution" $false $_.Exception.Message
}

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{schemaVersion=1;status=if($failed.Count -eq 0){"PASS"}else{"FAIL"};checks=@($checks);failures=@($failed|ForEach-Object name);capturedAt=[DateTimeOffset]::Now.ToString("o")}
if ($ReportPath) { Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_ASYNC_REPORT_OUTSIDE_ROOT") 30 }
$result | ConvertTo-Json -Depth 30
if ($failed.Count -gt 0) { exit 1 }
