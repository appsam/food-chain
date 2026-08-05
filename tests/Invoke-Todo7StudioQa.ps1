[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Place,
    [ValidateSet("round", "spawn")][string]$Suite = "round",
    [ValidateRange(1, 8)][int]$Players = 1,
    [ValidateSet("happy", "failure", "all")][string]$Mode = "all",
    [int]$Seed = 7302026,
    [string]$TestName = "",
    [Parameter(Mandatory)][string]$OutputPath,
    [ValidateSet("FOOD_CHAIN_TESTS_OK", "FOOD_CHAIN_TESTS_FAIL")]
    [string]$ExpectedStatus = "FOOD_CHAIN_TESTS_OK",
    [string]$ExpectedCommit,
    [ValidateRange(15, 180)][int]$RegistrationTimeoutSeconds = 75,
    [ValidateRange(15, 300)][int]$TestTimeoutSeconds = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

function Convert-Todo7EmbeddedJson {
    param([Parameter(Mandatory)]$Value)
    if ($Value -isnot [string]) { return $Value }
    $text = $Value.Trim()
    try { return $text | ConvertFrom-Json -Depth 100 } catch {}
    for ($start = 0; $start -lt $text.Length; $start++) {
        if ($text[$start] -ne '{' -and $text[$start] -ne '[') { continue }
        for ($end = $text.Length; $end -gt $start; $end--) {
            try { return $text.Substring($start, $end - $start) | ConvertFrom-Json -Depth 100 } catch {}
        }
    }
    throw "TODO7_STUDIO_JSON_MISSING: $text"
}

function Start-Todo7McpSession {
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = (Get-Command pwsh -ErrorAction Stop).Source
    foreach ($argument in @(
        "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
        "-File", (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Invoke-RobloxMcp.ps1"),
        "-Operation", "Session", "-TimeoutSeconds", "120", "-AllowDirectExecutable"
    )) { $psi.ArgumentList.Add($argument) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $psi
    if (-not $process.Start()) { throw "TODO7_MCP_SESSION_START_FAILED" }
    return [ordered]@{
        process = $process
        processId = $process.Id
        stderrTask = $process.StandardError.ReadToEndAsync()
        nextRequestId = 0
    }
}

function Invoke-Todo7McpSession {
    param(
        [Parameter(Mandatory)]$Session,
        [Parameter(Mandatory)][string]$Operation,
        [string]$StudioId,
        [string]$Code,
        [int]$TimeoutSeconds = 30
    )
    $Session.nextRequestId++
    $requestId = $Session.nextRequestId
    $request = [ordered]@{
        sessionRequestId = $requestId
        operation = $Operation
        timeoutSeconds = $TimeoutSeconds
    }
    if ($StudioId) { $request["studioId"] = $StudioId }
    if ($Code) { $request["code"] = $Code }
    $Session.process.StandardInput.WriteLine(($request | ConvertTo-Json -Compress -Depth 20))
    $Session.process.StandardInput.Flush()
    $readTask = $Session.process.StandardOutput.ReadLineAsync()
    if (-not $readTask.Wait(($TimeoutSeconds + 5) * 1000)) {
        throw "TODO7_MCP_SESSION_TIMEOUT: operation=$Operation"
    }
    $line = $readTask.Result
    if ($null -eq $line) { throw "TODO7_MCP_SESSION_CLOSED: operation=$Operation" }
    $response = $line | ConvertFrom-Json -Depth 100
    if ($response.sessionRequestId -ne $requestId) {
        throw "TODO7_MCP_SESSION_MISMATCH: expected=$requestId actual=$($response.sessionRequestId)"
    }
    if ($response.status -cne "PASS") {
        throw "TODO7_MCP_SESSION_FAILURE: operation=$Operation error=$($response.error)"
    }
    return $response
}

function Stop-Todo7McpSession {
    param($Session)
    if ($null -eq $Session) { return }
    try { $Session.process.StandardInput.Close() } catch {}
    if (-not $Session.process.WaitForExit(3000)) {
        $Session.process.Kill($true)
        $Session.process.WaitForExit(3000) | Out-Null
    }
    $Session.process.Dispose()
}

function Get-Todo7TaskProcesses {
    param(
        [Parameter(Mandatory)][int]$RootProcessId,
        [Parameter(Mandatory)][string]$PlacePath,
        [int[]]$KnownProcessIds = @(),
        [int[]]$ExcludedProcessIds = @()
    )
    $processes = @(Get-CimInstance Win32_Process -ErrorAction Stop)
    $taskIds = [System.Collections.Generic.HashSet[int]]::new()
    [void]$taskIds.Add($RootProcessId)
    foreach ($processId in $KnownProcessIds) { [void]$taskIds.Add($processId) }
    foreach ($process in $processes) {
        $commandLine = [string]$process.CommandLine
        if (
            $process.Name -like "RobloxStudioBeta*" -and
            $commandLine.IndexOf($PlacePath, [StringComparison]::OrdinalIgnoreCase) -ge 0
        ) {
            [void]$taskIds.Add([int]$process.ProcessId)
        }
    }
    do {
        $added = $false
        foreach ($process in $processes) {
            if ($taskIds.Contains([int]$process.ParentProcessId) -and -not $taskIds.Contains([int]$process.ProcessId)) {
                [void]$taskIds.Add([int]$process.ProcessId)
                $added = $true
            }
        }
    } while ($added)
    return @($processes | Where-Object {
        $taskIds.Contains([int]$_.ProcessId) -and
        [int]$_.ProcessId -notin $ExcludedProcessIds -and
        [int]$_.ProcessId -ne 24632
    })
}

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO7_STUDIO_PLACE_OUTSIDE_ROOT"
$output = Assert-FoodChainDescendant -Root $root -Path $OutputPath -FailureName "TODO7_STUDIO_EVIDENCE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) {
    throw "TODO7_STUDIO_PLACE_MISSING: $placePath"
}
$head = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse "HEAD^{tree}").Trim()
if ($ExpectedCommit -and $head -cne $ExpectedCommit) {
    throw "TODO7_STUDIO_HEAD_MISMATCH: expected=$ExpectedCommit actual=$head"
}
New-Item -ItemType Directory -Path (Split-Path -Parent $output) -Force | Out-Null

$baselinePids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
$historicalPidPresentBefore = $null -ne (Get-Process -Id 24632 -ErrorAction SilentlyContinue)
$session = $null
$studioProcess = $null
$studioId = $null
$testResult = $null
$ownedPids = @()
$registration = [System.Collections.Generic.List[object]]::new()
$cleanup = [ordered]@{
    discovered = @()
    requested = @()
    forced = @()
    remaining = @()
    userOwnedClosed = 0
}
$failure = $null
$mcpPid = $null

try {
    $studioProcess = Start-Process -FilePath (Get-FoodChainStudioExecutable) -ArgumentList @("--task", "EditFile", "--localPlaceFile", $placePath) -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 2
    if ($studioProcess.HasExited) {
        throw "TODO7_STUDIO_PROCESS_EXITED: exit=$($studioProcess.ExitCode)"
    }
    $session = Start-Todo7McpSession
    $mcpPid = $session.processId
    $deadline = [DateTimeOffset]::UtcNow.AddSeconds($RegistrationTimeoutSeconds)
    do {
        Start-Sleep -Milliseconds 750
        $currentPids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
        $ownedPids = @($currentPids | Where-Object { $_ -notin $baselinePids })
        $list = Invoke-Todo7McpSession -Session $session -Operation "ListStudios" -TimeoutSeconds 30
        $parsed = Convert-Todo7EmbeddedJson -Value $list.payload.parsed
        $matches = @($parsed.studios | Where-Object { $_.name -ceq [IO.Path]::GetFileName($placePath) })
        $registration.Add([ordered]@{
            at = [DateTimeOffset]::Now.ToString("o")
            ownedPids = $ownedPids
            exactNameCount = $matches.Count
        })
        if ($matches.Count -eq 1) { $studioId = [string]$matches[0].id; break }
    } while ([DateTimeOffset]::UtcNow -lt $deadline)
    if (-not $studioId) { throw "TODO7_STUDIO_REGISTRATION_TIMEOUT" }

    $testArgument = 'todo7:{0}:{1}:{2}:{3}' -f $Suite, $Mode, $Seed, $TestName
    $code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync($Players, "$testArgument")
return HttpService:JSONEncode(result)
"@
    $run = Invoke-Todo7McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code $code -TimeoutSeconds $TestTimeoutSeconds
    if ($run.payload.isError) { throw "TODO7_STUDIO_TOOL_ERROR: $($run.payload.text)" }
    $testResult = Convert-Todo7EmbeddedJson -Value $run.payload.parsed
    if ($testResult.status -cne $ExpectedStatus) {
        throw "TODO7_TEST_STATUS_MISMATCH: expected=$ExpectedStatus actual=$($testResult.status)"
    }
} catch {
    $failure = $_.Exception.Message
} finally {
    if ($session -and $studioId) {
        try {
            $leaveCode = 'local s=game:GetService("StudioTestService"); if s:CanLeaveTest() then s:LeaveTest() end; return "leave-requested"'
            [void](Invoke-Todo7McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code $leaveCode -TimeoutSeconds 15)
        } catch {}
    }
    Stop-Todo7McpSession -Session $session
    Start-Sleep -Seconds 2
    $taskProcesses = @()
    if ($studioProcess) {
        $taskProcesses = @(Get-Todo7TaskProcesses `
            -RootProcessId $studioProcess.Id `
            -PlacePath $placePath `
            -KnownProcessIds $ownedPids `
            -ExcludedProcessIds $baselinePids)
    }
    $cleanup.discovered = @($taskProcesses | ForEach-Object {
        [ordered]@{
            processId = [int]$_.ProcessId
            parentProcessId = [int]$_.ParentProcessId
            name = [string]$_.Name
        }
    })
    $ownedPids = @($taskProcesses | ForEach-Object { [int]$_.ProcessId } | Sort-Object -Unique)
    $cleanup.requested = @($ownedPids)
    foreach ($processId in $cleanup.requested) {
        $owned = Get-Process -Id $processId -ErrorAction SilentlyContinue
        if ($owned) { try { $owned.CloseMainWindow() | Out-Null } catch {} }
    }
    Start-Sleep -Seconds 3
    foreach ($processId in $cleanup.requested) {
        if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {
            Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
            $cleanup.forced += $processId
        }
    }
    Start-Sleep -Seconds 2
    $lateProcesses = @()
    if ($studioProcess) {
        $lateProcesses = @(Get-Todo7TaskProcesses `
            -RootProcessId $studioProcess.Id `
            -PlacePath $placePath `
            -KnownProcessIds $cleanup.requested `
            -ExcludedProcessIds $baselinePids)
    }
    foreach ($lateProcess in $lateProcesses) {
        $processId = [int]$lateProcess.ProcessId
        if ($processId -notin $cleanup.requested) { $cleanup.requested += $processId }
        if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {
            Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
            if ($processId -notin $cleanup.forced) { $cleanup.forced += $processId }
        }
    }
    Start-Sleep -Seconds 2
    $cleanup.remaining = @($cleanup.requested | Sort-Object -Unique | Where-Object {
        Get-Process -Id $_ -ErrorAction SilentlyContinue
    })
}

$historicalPidPresentAfter = $null -ne (Get-Process -Id 24632 -ErrorAction SilentlyContinue)
$historicalPidRecreated = -not $historicalPidPresentBefore -and $historicalPidPresentAfter

$scenario = if ($Suite -ceq "spawn") { "Todo 8 real Studio spawn suite" } else { "Todo 7 real Studio round suite" }
$result = [ordered]@{
    schemaVersion = 1
    status = if (
        $null -eq $failure -and
        @($cleanup.remaining).Count -eq 0 -and
        $cleanup.userOwnedClosed -eq 0 -and
        -not $historicalPidRecreated
    ) { "PASS" } else { "FAIL" }
    failure = $failure
    scenario = $scenario
    invocation = [ordered]@{
        suite = $Suite
        players = $Players
        mode = $Mode
        seed = $Seed
        testName = $TestName
        expectedStatus = $ExpectedStatus
    }
    exact = [ordered]@{ sha = $head; tree = $tree }
    place = [ordered]@{
        path = $placePath
        sha256 = Get-FoodChainSha256 -Path $placePath
        bytes = (Get-Item -LiteralPath $placePath).Length
    }
    studioId = $studioId
    baselinePids = $baselinePids
    ownedPids = $ownedPids
    mcpPid = $mcpPid
    registration = @($registration)
    testResult = $testResult
    cleanup = $cleanup
    preservation = [ordered]@{
        historicalPid = 24632
        historicalPidPresentBefore = $historicalPidPresentBefore
        historicalPidPresentAfter = $historicalPidPresentAfter
        historicalPidDirectlyTargeted = $false
        historicalPidRecreated = $historicalPidRecreated
        userOwnedClosed = 0
    }
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson -Value $result -Path $output -Depth 100
$result | ConvertTo-Json -Depth 100
if ($result.status -cne "PASS") { exit 1 }
