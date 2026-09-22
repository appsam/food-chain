[CmdletBinding(DefaultParameterSetName = "Studio")]
param(
    [Parameter(Mandatory, ParameterSetName = "Studio")][ValidateNotNullOrEmpty()][string]$Place,
    [Parameter(Mandatory, ParameterSetName = "Studio")][ValidateNotNullOrEmpty()][string]$Commit,
    [Parameter(Mandatory, ParameterSetName = "Studio")][ValidateNotNullOrEmpty()][string]$Lane,
    [Parameter(ParameterSetName = "Studio")][int[]]$Players = @(6, 8),
    [Parameter(ParameterSetName = "Studio")][string[]]$Devices = @("desktop", "gamepad", "phone", "tablet"),
    [Parameter(ParameterSetName = "Studio")][int[]]$Latency = @(50, 150),
    [Parameter(ParameterSetName = "Studio")][switch]$IncludeAdversarial,
    [Parameter(ParameterSetName = "Studio")][switch]$ReadinessContractOnly,
    [Parameter(ParameterSetName = "Studio")][string]$OutputDir,
    [Parameter(Mandatory, ParameterSetName = "ContractProbe")][ValidateNotNullOrEmpty()][string]$ContractProbePath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Bootstrap.Common.ps1")
. (Join-Path $PSScriptRoot "Release.Common.ps1")

function Resolve-StudioQaRuntimePlatform {
    param(
        [Parameter(Mandatory)][bool]$IsWindowsPlatform,
        [string]$UserHome,
        [string]$LocalAppData,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$PowerShellHome
    )

    if ($IsWindowsPlatform) {
        if ([string]::IsNullOrWhiteSpace($LocalAppData)) {
            throw "STUDIO_QA_LOCALAPPDATA_REQUIRED"
        }
        return [ordered]@{
            processNames = @("RobloxStudioBeta", "RobloxPlayerBeta")
            logRoot = "$($LocalAppData.TrimEnd('\', '/'))\Roblox\logs"
            powerShellPath = "$($PowerShellHome.TrimEnd('\', '/'))\pwsh.exe"
        }
    }

    if ([string]::IsNullOrWhiteSpace($UserHome)) {
        throw "STUDIO_QA_HOME_REQUIRED"
    }
    return [ordered]@{
        processNames = @("RobloxStudio", "RobloxPlayer")
        logRoot = "$($UserHome.TrimEnd('/'))/Library/Logs/Roblox"
        powerShellPath = "$($PowerShellHome.TrimEnd('/'))/pwsh"
    }
}

$script:studioQaRuntime = Resolve-StudioQaRuntimePlatform -IsWindowsPlatform $IsWindows `
    -UserHome $HOME -LocalAppData $env:LOCALAPPDATA -PowerShellHome $PSHOME

function Convert-EmbeddedJson {
    param([Parameter(Mandatory)]$Value)
    if ($Value -isnot [string]) { return $Value }
    $text = $Value.Trim()
    try { return $text | ConvertFrom-Json -Depth 50 } catch {}
    $starts = @()
    for ($index = 0; $index -lt $text.Length; $index++) {
        if ($text[$index] -eq '{' -or $text[$index] -eq '[') { $starts += $index }
    }
    foreach ($start in $starts) {
        for ($end = $text.Length; $end -gt $start; $end--) {
            $candidate = $text.Substring($start, $end - $start)
            try { return $candidate | ConvertFrom-Json -Depth 50 } catch {}
        }
    }
    throw "STUDIO_QA_JSON_RESULT_MISSING: $text"
}

$script:mcpSession = $null
$script:mcpSessionStderrTask = $null
$script:mcpSessionRequestId = 0

function Start-McpSession {
    if ($null -ne $script:mcpSession -and -not $script:mcpSession.HasExited) { return }
    $pwshPath = $script:studioQaRuntime.powerShellPath
    if (-not (Test-Path -LiteralPath $pwshPath -PathType Leaf)) {
        throw "STUDIO_QA_POWERSHELL_HOST_MISSING: $pwshPath"
    }
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $pwshPath
    foreach ($argument in @(
        "-NoProfile",
        "-File", (Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1"),
        "-Operation", "Session",
        "-TimeoutSeconds", "120",
        "-AllowDirectExecutable"
    )) {
        $psi.ArgumentList.Add($argument)
    }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $session = [Diagnostics.Process]::new()
    $session.StartInfo = $psi
    if (-not $session.Start()) { throw "STUDIO_QA_MCP_SESSION_START_FAILED" }
    $script:mcpSession = $session
    $script:mcpSessionStderrTask = $session.StandardError.ReadToEndAsync()
}

function Stop-McpSession {
    if ($null -eq $script:mcpSession) { return }
    $session = $script:mcpSession
    try { $session.StandardInput.Close() } catch {}
    if (-not $session.WaitForExit(3000)) {
        $session.Kill($true)
        $session.WaitForExit(3000) | Out-Null
    }
    $session.Dispose()
    $script:mcpSession = $null
    $script:mcpSessionStderrTask = $null
}

function Invoke-McpJson {
    param(
        [Parameter(Mandatory)][string]$Operation,
        [string]$StudioId,
        [string]$Code,
        [ValidateSet("Edit", "Client", "Server")][string]$DataModelType = "Edit",
        [int]$TimeoutSeconds = 30
    )
    Start-McpSession
    $script:mcpSessionRequestId++
    $sessionRequestId = $script:mcpSessionRequestId
    $request = [ordered]@{
        sessionRequestId = $sessionRequestId
        operation = $Operation
        timeoutSeconds = $TimeoutSeconds
    }
    if ($StudioId) { $request["studioId"] = $StudioId }
    if ($Code) { $request["code"] = $Code }
    $request["dataModelType"] = $DataModelType
    $script:mcpSession.StandardInput.WriteLine(($request | ConvertTo-Json -Compress -Depth 30))
    $script:mcpSession.StandardInput.Flush()
    $readTask = $script:mcpSession.StandardOutput.ReadLineAsync()
    if (-not $readTask.Wait(($TimeoutSeconds + 5) * 1000)) {
        Stop-McpSession
        throw "STUDIO_QA_MCP_SESSION_TIMEOUT: operation=$Operation timeoutSeconds=$TimeoutSeconds"
    }
    $line = $readTask.Result
    if ($null -eq $line) {
        Stop-McpSession
        throw "STUDIO_QA_MCP_SESSION_CLOSED: operation=$Operation"
    }
    try { $response = $line | ConvertFrom-Json -Depth 60 } catch {
        Stop-McpSession
        throw "STUDIO_QA_MCP_SESSION_BAD_JSON: operation=$Operation response=$line"
    }
    if ($response.sessionRequestId -ne $sessionRequestId) {
        throw "STUDIO_QA_MCP_SESSION_MISMATCH: expected=$sessionRequestId actual=$($response.sessionRequestId)"
    }
    if ($response.status -cne "PASS") {
        throw "STUDIO_QA_MCP_CALL_FAILED: operation=$Operation error=$($response.error)"
    }
    return $response
}

function Remove-StudioAsyncState {
    param(
        [Parameter(Mandatory)][string]$StudioId,
        [Parameter(Mandatory)][string]$Token,
        [ValidateRange(5, 10)][int]$TimeoutSeconds = 10
    )
    $code = @"
local HttpService = game:GetService("HttpService")
local token = "$Token"
local state = game:GetService("ServerStorage"):FindFirstChild("FoodChainAsync_" .. token)
if state and state:GetAttribute("Token") == token then
    state:Destroy()
end
return HttpService:JSONEncode({token = token, state = "FOOD_CHAIN_ASYNC_STATE_REMOVED"})
"@
    return Invoke-McpJson -Operation "RunCode" -StudioId $StudioId -Code $code -DataModelType "Edit" -TimeoutSeconds $TimeoutSeconds
}

function Stop-StudioAsyncTest {
    param(
        [Parameter(Mandatory)][string]$StudioId,
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][int]$ClientCount
    )
    $leaveCode = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local token = "$Token"
local canLeave = StudioTestService:CanLeaveTest()
if canLeave then
    StudioTestService:LeaveTest()
end
return HttpService:JSONEncode({token = token, state = "FOOD_CHAIN_ASYNC_CANCEL", canLeave = canLeave})
"@
    try {
        $clientLeave = Invoke-McpJson -Operation "RunCode" -StudioId $StudioId -Code $leaveCode -DataModelType "Client" -TimeoutSeconds 5
    } catch {
        $clientLeave = [ordered]@{status="UNAVAILABLE";error=$_.Exception.Message}
    }
    return [ordered]@{
        token = $Token
        requestedClients = $ClientCount
        clientLeave = $clientLeave
        termination = Invoke-McpJson -Operation "StopPlay" -StudioId $StudioId -TimeoutSeconds 5
    }
}

function Invoke-StudioAsyncTest {
    param(
        [Parameter(Mandatory)][string]$StudioId,
        [Parameter(Mandatory)][int]$LaunchedPlayers,
        [Parameter(Mandatory)][string]$TestArgument,
        [Parameter(Mandatory)][int]$CommandTimeout,
        [int]$PollIntervalMilliseconds = 1000
    )
    if ($CommandTimeout -lt 5) { throw "STUDIO_QA_ASYNC_TIMEOUT_INVALID: $CommandTimeout" }
    $token = [Guid]::NewGuid().ToString("N")
    $argument = $TestArgument | ConvertTo-Json -Compress
    $startCode = @"
local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")
local StudioTestService = game:GetService("StudioTestService")
local token = "$token"
local testArgument = $argument
local now = os.time()
for _, child in ServerStorage:GetChildren() do
    if child.Name:sub(1, 15) == "FoodChainAsync_" then
        local createdAt = child:GetAttribute("CreatedAt")
        if type(createdAt) == "number" and createdAt < now - 900 then
            child:Destroy()
        elseif child:GetAttribute("State") == "RUNNING" then
            error("STUDIO_QA_ASYNC_ACTIVE:" .. tostring(child:GetAttribute("Token")))
        end
    end
end
local state = Instance.new("Folder")
state.Name = "FoodChainAsync_" .. token
state:SetAttribute("Token", token)
state:SetAttribute("TestArgument", testArgument)
state:SetAttribute("CreatedAt", now)
state:SetAttribute("State", "RUNNING")
local resultValue = Instance.new("StringValue")
resultValue.Name = "Result"
resultValue.Parent = state
local errorValue = Instance.new("StringValue")
errorValue.Name = "Error"
errorValue.Parent = state
state.Parent = ServerStorage
task.spawn(function()
    local ok, value = pcall(function()
        return StudioTestService:ExecuteMultiplayerTestAsync($LaunchedPlayers, testArgument)
    end)
    if state.Parent then
        if ok then
            resultValue.Value = HttpService:JSONEncode(value)
            state:SetAttribute("State", "PASS")
        else
            errorValue.Value = tostring(value)
            state:SetAttribute("State", "FAIL")
        end
    end
end)
return HttpService:JSONEncode({token = token, state = "RUNNING", marker = "FOOD_CHAIN_ASYNC_START_ACCEPTED"})
"@
    $pollCode = @"
local HttpService = game:GetService("HttpService")
local token = "$token"
local testArgument = $argument
local state = game:GetService("ServerStorage"):FindFirstChild("FoodChainAsync_" .. token)
if not state then
    return HttpService:JSONEncode({token = token, state = "MISSING", marker = "FOOD_CHAIN_ASYNC_POLL"})
end
if state:GetAttribute("Token") ~= token or state:GetAttribute("TestArgument") ~= testArgument then
    return HttpService:JSONEncode({token = tostring(state:GetAttribute("Token")), state = "MISMATCH", marker = "FOOD_CHAIN_ASYNC_POLL"})
end
local current = tostring(state:GetAttribute("State"))
local payload = {token = token, state = current, marker = "FOOD_CHAIN_ASYNC_POLL"}
if current == "PASS" then
    payload.result = state.Result.Value
    state:Destroy()
elseif current == "FAIL" then
    payload.error = state.Error.Value
    state:Destroy()
end
return HttpService:JSONEncode(payload)
"@
    $operationStartedAt = [DateTimeOffset]::UtcNow
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $startAccepted = $false
    try {
        $startTimeout = [Math]::Min(30, $CommandTimeout)
        $start = Invoke-McpJson -Operation "RunCode" -StudioId $StudioId -Code $startCode -DataModelType "Edit" -TimeoutSeconds $startTimeout
        if ($watch.Elapsed.TotalSeconds -ge $CommandTimeout) {
            throw "STUDIO_QA_ASYNC_DEADLINE: token=$token timeoutSeconds=$CommandTimeout"
        }
        $accepted = Convert-EmbeddedJson -Value $start.payload.parsed
        if ([string]$accepted.token -cne $token -or [string]$accepted.state -cne "RUNNING") {
            throw "STUDIO_QA_ASYNC_START_INVALID: expected=$token actual=$($accepted | ConvertTo-Json -Compress -Depth 10)"
        }
        $startAccepted = $true
        while ($watch.Elapsed.TotalSeconds -lt $CommandTimeout) {
            $remainingSeconds = $CommandTimeout - $watch.Elapsed.TotalSeconds
            if ($remainingSeconds -lt 5) { break }
            $sleepMilliseconds = [Math]::Min($PollIntervalMilliseconds, [Math]::Max(0, [int](($remainingSeconds - 5) * 1000)))
            if ($sleepMilliseconds -gt 0) { Start-Sleep -Milliseconds $sleepMilliseconds }
            $remainingSeconds = $CommandTimeout - $watch.Elapsed.TotalSeconds
            if ($remainingSeconds -lt 5) { break }
            $pollTimeout = [Math]::Min(30, [int][Math]::Floor($remainingSeconds))
            $pollEnvelope = Invoke-McpJson -Operation "RunCode" -StudioId $StudioId -Code $pollCode -DataModelType "Edit" -TimeoutSeconds $pollTimeout
            if ($watch.Elapsed.TotalSeconds -ge $CommandTimeout) {
                throw "STUDIO_QA_ASYNC_DEADLINE: token=$token timeoutSeconds=$CommandTimeout"
            }
            $poll = Convert-EmbeddedJson -Value $pollEnvelope.payload.parsed
            if ([string]$poll.token -cne $token) { throw "STUDIO_QA_ASYNC_TOKEN_MISMATCH: expected=$token actual=$($poll.token)" }
            switch ([string]$poll.state) {
                "RUNNING" { continue }
                "PASS" { return Convert-EmbeddedJson -Value $poll.result }
                "FAIL" { throw "STUDIO_QA_ASYNC_REMOTE_FAILURE: $($poll.error)" }
                "MISSING" { throw "STUDIO_QA_ASYNC_STATE_MISSING: token=$token" }
                "MISMATCH" { throw "STUDIO_QA_ASYNC_STATE_MISMATCH: token=$token" }
                default { throw "STUDIO_QA_ASYNC_STATE_INVALID: token=$token state=$($poll.state)" }
            }
        }
        throw "STUDIO_QA_ASYNC_DEADLINE: token=$token timeoutSeconds=$CommandTimeout"
    } catch {
        $failure = $_.Exception.Message
        $cleanupWatch = [Diagnostics.Stopwatch]::StartNew()
        try {
            $cancel = Stop-StudioAsyncTest -StudioId $StudioId -Token $token -ClientCount $LaunchedPlayers
        } catch {
            $cancel = [ordered]@{status="FAIL";error=$_.Exception.Message}
        }
        $cleanup = Wait-TestCleanup -BaselinePids $script:baselineProcessIds -TimeoutSeconds 2 -StabilizationSeconds 0.5
        $forcedProcessIds = [System.Collections.Generic.List[int]]::new()
        $ownedProcesses = if ($startAccepted) {
            @(Get-OwnedStudioTestProcesses -Candidates @($cleanup.remaining) -BaselinePids $script:baselineProcessIds `
                -PlacePath $script:studioQaPlacePath -StartedAt $operationStartedAt)
        } else { @() }
        foreach ($ownedRecord in $ownedProcesses) {
            $currentCandidates = @(Get-NewTestProcesses -BaselinePids $script:baselineProcessIds)
            $currentOwned = @(Get-OwnedStudioTestProcesses -Candidates $currentCandidates -BaselinePids $script:baselineProcessIds `
                -PlacePath $script:studioQaPlacePath -StartedAt $operationStartedAt)
            $currentRecord = @($currentOwned | Where-Object { $_.Id -eq $ownedRecord.Id -and $_.StartTime -eq $ownedRecord.StartTime })
            if ($currentRecord.Count -eq 1) {
                $ownedProcess = Get-Process -Id ([int]$ownedRecord.Id) -ErrorAction SilentlyContinue
                if ($null -ne $ownedProcess) {
                    $ownedProcess.Kill($true)
                    $forcedProcessIds.Add([int]$ownedRecord.Id)
                }
            }
        }
        $remainingBudget = [Math]::Max(1, [int][Math]::Floor(14 - $cleanupWatch.Elapsed.TotalSeconds))
        $cleanup = Wait-TestCleanup -BaselinePids $script:baselineProcessIds -TimeoutSeconds $remainingBudget -StabilizationSeconds 1
        $cleanup["forcedProcessIds"] = @($forcedProcessIds)
        $removed = $null
        if (@($cleanup.remaining).Count -eq 0) {
            $removalBudget = [int][Math]::Floor(15 - $cleanupWatch.Elapsed.TotalSeconds)
            if ($removalBudget -ge 5) {
                try { $removed = Remove-StudioAsyncState -StudioId $StudioId -Token $token -TimeoutSeconds ([Math]::Min(10, $removalBudget)) } catch { $removed = [ordered]@{status="FAIL";error=$_.Exception.Message} }
            } else {
                $removed = [ordered]@{status="FAIL";error="STUDIO_QA_ASYNC_STATE_REMOVAL_BUDGET_EXHAUSTED"}
            }
        }
        $cleanupWatch.Stop()
        $cleanup["cancellationSeconds"] = [Math]::Round($cleanupWatch.Elapsed.TotalSeconds, 3)
        throw "${failure}; cancel=$($cancel | ConvertTo-Json -Compress -Depth 10); cleanup=$($cleanup | ConvertTo-Json -Compress -Depth 10); stateRemoval=$($removed | ConvertTo-Json -Compress -Depth 10)"
    } finally {
        $watch.Stop()
    }
}

function Get-StudioCandidates {
    param([Parameter(Mandatory)]$ListEnvelope)
    $parsed = $ListEnvelope.payload.parsed
    if ($parsed -is [string]) {
        try { $parsed = Convert-EmbeddedJson -Value $parsed } catch {
            $matches = [regex]::Matches($parsed, '(?i)[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}')
            return @($matches | ForEach-Object { [ordered]@{ id = $_.Value; raw = $parsed } })
        }
    }
    $items = @()
    if ($parsed -is [array]) {
        $items = @($parsed)
    } elseif ($parsed.PSObject.Properties.Name -contains "studios") {
        $items = @($parsed.studios)
    } elseif ($parsed.PSObject.Properties.Name -contains "instances") {
        $items = @($parsed.instances)
    } else {
        $items = @($parsed)
    }
    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $items) {
        $names = @($item.PSObject.Properties.Name)
        $id = $null
        foreach ($name in @("id", "studio_id", "studioId", "instance_id", "instanceId")) {
            if ($name -in $names) { $id = [string]$item.$name; break }
        }
        if ($id) { $result.Add([ordered]@{ id = $id; raw = $item }) }
    }
    return @($result)
}

function Get-NewTestProcesses {
    param([Parameter(Mandatory)][int[]]$BaselinePids)
    $names = @($script:studioQaRuntime.processNames)
    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($process in @(Get-Process -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessName -in $names -and $_.Id -notin $BaselinePids })) {
        $commandLine = if ($IsWindows) {
            [string](Get-CimInstance Win32_Process -Filter "ProcessId = $($process.Id)" -ErrorAction SilentlyContinue).CommandLine
        } else {
            [string](& /bin/ps -p $process.Id -o command= 2>$null | Out-String).Trim()
        }
        $result.Add([ordered]@{Id=$process.Id;ProcessName=$process.ProcessName;StartTime=$process.StartTime;CommandLine=$commandLine})
    }
    return @($result)
}

function Get-OwnedStudioTestProcesses {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()]$Candidates,
        [Parameter(Mandatory)][AllowEmptyCollection()][int[]]$BaselinePids,
        [Parameter(Mandatory)][string]$PlacePath,
        [Parameter(Mandatory)][DateTimeOffset]$StartedAt
    )
    function Get-ExactArgument {
        param([string]$CommandLine, [string]$Name)
        $pattern = '(?:^|\s)' + [regex]::Escape($Name) + '\s+(?:"([^"]*)"|''([^'']*)''|([^\s"'']+))(?=\s|$)'
        $matches = @([regex]::Matches($CommandLine, $pattern))
        if ($matches.Count -ne 1) { return $null }
        foreach ($index in 1..3) {
            if ($matches[0].Groups[$index].Success) { return $matches[0].Groups[$index].Value }
        }
        return $null
    }

    $servers = @($Candidates | Where-Object {
        (Get-ExactArgument -CommandLine $_.CommandLine -Name "-task") -ceq "StartServer" -and
        (Get-ExactArgument -CommandLine $_.CommandLine -Name "-localProjectFile") -ceq $PlacePath -and
        $_.StartTime.ToUniversalTime() -ge $StartedAt.UtcDateTime.AddSeconds(-2) -and
        [int](Get-ExactArgument -CommandLine $_.CommandLine -Name "-editpid") -in $BaselinePids
    })
    if ($servers.Count -ne 1) { return @() }
    $sessionGuid = Get-ExactArgument -CommandLine $servers[0].CommandLine -Name "-playTestSessionGuid"
    if ([string]::IsNullOrWhiteSpace($sessionGuid)) { return @() }
    return @($Candidates | Where-Object {
        $task = Get-ExactArgument -CommandLine $_.CommandLine -Name "-task"
        (Get-ExactArgument -CommandLine $_.CommandLine -Name "-localProjectFile") -ceq $PlacePath -and
        (Get-ExactArgument -CommandLine $_.CommandLine -Name "-playTestSessionGuid") -ceq $sessionGuid -and
        $_.StartTime.ToUniversalTime() -ge $StartedAt.UtcDateTime.AddSeconds(-2) -and
        $task -in @("StartServer", "StartClient")
    })
}

function Wait-TestCleanup {
    param(
        [Parameter(Mandatory)][int[]]$BaselinePids,
        [int]$TimeoutSeconds = 15,
        [double]$StabilizationSeconds = 2
    )
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $remaining = @()
    $zeroSince = $null
    $zeroObservedSeconds = $null
    do {
        $remaining = @(Get-NewTestProcesses -BaselinePids $BaselinePids)
        if ($remaining.Count -eq 0) {
            if ($null -eq $zeroSince) {
                $zeroSince = [DateTimeOffset]::UtcNow
                $zeroObservedSeconds = $watch.Elapsed.TotalSeconds
            }
            if (([DateTimeOffset]::UtcNow - $zeroSince).TotalSeconds -ge $StabilizationSeconds) { break }
        } else {
            $zeroSince = $null
            $zeroObservedSeconds = $null
        }
        Start-Sleep -Milliseconds 250
    } while ($watch.Elapsed.TotalSeconds -lt $TimeoutSeconds)
    $watch.Stop()
    $deadlineSeconds = if ($null -ne $zeroObservedSeconds) {
        [Math]::Round($zeroObservedSeconds, 3)
    } else {
        [Math]::Round($watch.Elapsed.TotalSeconds, 3)
    }
    return [ordered]@{
        seconds = $deadlineSeconds
        stabilizedSeconds = [Math]::Round($watch.Elapsed.TotalSeconds, 3)
        remaining = $remaining
    }
}

function Get-TerminalLogLines {
    param(
        [Parameter(Mandatory)][DateTimeOffset]$Since,
        [Parameter(Mandatory)][string]$CaseName
    )
    $logRoot = $script:studioQaRuntime.logRoot
    $lines = [System.Collections.Generic.List[string]]::new()
    $logs = @(Get-ChildItem -LiteralPath $logRoot -Filter *.log -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTimeUtc -ge $Since.UtcDateTime.AddSeconds(-2) })
    foreach ($log in $logs) {
        $matches = @(Select-String -LiteralPath $log.FullName -SimpleMatch "FOOD_CHAIN_HARNESS_TERMINAL" -ErrorAction SilentlyContinue)
        foreach ($match in $matches) {
            if ($match.Line.Contains($CaseName, [StringComparison]::Ordinal)) {
                $sanitized = $match.Line
                if ($sanitized.Length -gt 500) { $sanitized = $sanitized.Substring(0, 500) }
                $lines.Add("$($log.Name):$($match.LineNumber):$sanitized")
            }
        }
    }
    return @($lines | Select-Object -Unique)
}

function Get-ContractProperty {
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][string]$Name
    )
    $property = $Value.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Convert-FiniteContractNumber {
    param($Value)
    $numeric = $Value -is [byte] -or $Value -is [sbyte] -or
        $Value -is [int16] -or $Value -is [uint16] -or
        $Value -is [int32] -or $Value -is [uint32] -or
        $Value -is [int64] -or $Value -is [uint64] -or
        $Value -is [single] -or $Value -is [double] -or $Value -is [decimal]
    if (-not $numeric) { return [ordered]@{ ok = $false; value = 0.0 } }
    $number = [double]$Value
    return [ordered]@{
        ok = -not [double]::IsNaN($number) -and -not [double]::IsInfinity($number)
        value = $number
    }
}

function New-StudioCatalogRouteArgument {
    param(
        [Parameter(Mandatory)]$Route,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$TreeSha,
        [Parameter(Mandatory)][string]$PlaceSha256,
        [Parameter(Mandatory)][long]$PlaceBytes,
        [AllowNull()][string]$Profile
    )
    $attestation = "$Commit.$TreeSha.$PlaceSha256.$PlaceBytes"
    $argument = "$($Route.prefix):$($Route.suite):$($Route.mode):7302026:$($Route.test):$Commit`:$TreeSha`:$PlaceSha256`:$PlaceBytes`:$attestation"
    if ($null -ne $Profile) { $argument += ":$Profile" }
    return $argument
}

function New-StudioFullRoundCaseName {
    param(
        [Parameter(Mandatory)][string]$Lane,
        [Parameter(Mandatory)][int]$Players
    )
    if ($Players -notin @(6, 8)) { throw "STUDIO_QA_UNSUPPORTED_PLAYER_COUNT: $Players" }
    $namespace = switch ($Lane) {
        "task-22" { "task22"; break }
        "task-23-bootstrap" { "task23"; break }
        "task-23" { "task23"; break }
        "F3" { "task23"; break }
        default { throw "STUDIO_QA_WRONG_LANE: expected=task-22|task-23-bootstrap|task-23|F3 actual=$Lane" }
    }
    $role = if ($Players -eq 6) { "round" } else { "stress" }
    return "$namespace-$role-$Players"
}

function Test-BootstrapCaseContract {
    param(
        [Parameter(Mandatory)]$Case,
        [Parameter(Mandatory)][int]$ExpectedPlayers
    )
    $result = Get-ContractProperty -Value $Case -Name "result"
    if ($null -eq $result) { return [ordered]@{ passed = $false; reason = "missing-result" } }
    if ((Get-ContractProperty $result "status") -cne "FOOD_CHAIN_BOOTSTRAP_OK") { return [ordered]@{ passed = $false; reason = "status" } }
    foreach ($name in @("expectedPlayers", "serverPlayers", "readyClients", "uniqueUserIds")) {
        if ([int](Get-ContractProperty $result $name) -ne $ExpectedPlayers) { return [ordered]@{ passed = $false; reason = "player-count" } }
    }
    if ([int](Get-ContractProperty $result "projectErrors") -ne 0) { return [ordered]@{ passed = $false; reason = "project-error" } }
    if ([double](Get-ContractProperty $Case "readinessSeconds") -gt 60) { return [ordered]@{ passed = $false; reason = "readiness-timeout" } }
    if ([double](Get-ContractProperty $Case "watchdogSeconds") -ne 75) { return [ordered]@{ passed = $false; reason = "watchdog-budget" } }
    if ([int](Get-ContractProperty $Case "endTestCount") -ne 1) { return [ordered]@{ passed = $false; reason = "end-test-count" } }
    if ([double](Get-ContractProperty $Case "cleanupSeconds") -gt 15 -or -not [bool](Get-ContractProperty $Case "editModeActive") -or [int](Get-ContractProperty $Case "childProcessCount") -ne 0) {
        return [ordered]@{ passed = $false; reason = "cleanup" }
    }
    return [ordered]@{ passed = $true; reason = "ok" }
}

function Test-Task22CaseContract {
    param(
        [Parameter(Mandatory)]$Case,
        [Parameter(Mandatory)][int]$ExpectedPlayers
    )
    $result = Get-ContractProperty -Value $Case -Name "result"
    if ($null -eq $result) { return [ordered]@{ passed = $false; reason = "missing-result" } }
    if ((Get-ContractProperty $result "status") -cne "FOOD_CHAIN_STUDIO_CASE_OK") { return [ordered]@{ passed = $false; reason = "status" } }
    foreach ($name in @("expectedPlayers", "serverPlayers", "readyClients", "uniqueUserIds")) {
        if ([int](Get-ContractProperty $result $name) -ne $ExpectedPlayers) { return [ordered]@{ passed = $false; reason = "player-count" } }
    }
    if ([int](Get-ContractProperty $result "projectErrors") -ne 0) { return [ordered]@{ passed = $false; reason = "project-error" } }
    if ([double](Get-ContractProperty $result "readinessSeconds") -gt 60) { return [ordered]@{ passed = $false; reason = "readiness-timeout" } }
    if ([double](Get-ContractProperty $Case "watchdogSeconds") -ne 600) { return [ordered]@{ passed = $false; reason = "watchdog-budget" } }
    if ([double](Get-ContractProperty $Case "processSeconds") -gt 615) { return [ordered]@{ passed = $false; reason = "process-timeout" } }
    if ([int](Get-ContractProperty $Case "endTestCount") -ne 1) { return [ordered]@{ passed = $false; reason = "end-test-count" } }
    if ([double](Get-ContractProperty $Case "cleanupSeconds") -gt 15 -or -not [bool](Get-ContractProperty $Case "editModeActive") -or [int](Get-ContractProperty $Case "childProcessCount") -ne 0) {
        return [ordered]@{ passed = $false; reason = "cleanup" }
    }
    if ((Get-ContractProperty $result "scenarioStatus") -cne "OK" -or (Get-ContractProperty $result "cleanupStatus") -cne "OK") {
        return [ordered]@{ passed = $false; reason = "scenario-status" }
    }
    $warmupTiming = Convert-FiniteContractNumber (Get-ContractProperty $result "warmupSeconds")
    $lifecycleTiming = Convert-FiniteContractNumber (Get-ContractProperty $result "lifecycleSeconds")
    $observedLifecycleTiming = Convert-FiniteContractNumber (Get-ContractProperty $result "observedLifecycleSeconds")
    if (-not $warmupTiming.ok -or -not $lifecycleTiming.ok -or -not $observedLifecycleTiming.ok) {
        return [ordered]@{ passed = $false; reason = "timing-value" }
    }
    $warmupSeconds = [double]$warmupTiming.value
    if ($warmupSeconds -lt 60 -or $warmupSeconds -gt 65) {
        return [ordered]@{ passed = $false; reason = "warmup-duration" }
    }
    $lifecycleSeconds = [double]$lifecycleTiming.value
    $observedLifecycleSeconds = [double]$observedLifecycleTiming.value
    if ($lifecycleSeconds -lt 435 -or $lifecycleSeconds -gt 445 -or $observedLifecycleSeconds -lt 435 -or $observedLifecycleSeconds -gt 445 -or [Math]::Abs($lifecycleSeconds - $observedLifecycleSeconds) -gt 1 -or $warmupSeconds + $lifecycleSeconds -gt 525) {
        return [ordered]@{ passed = $false; reason = "scenario-duration" }
    }
    $trace = @(Get-ContractProperty $result "phaseTrace")
    $expectedPhases = @("Intermission", "Phase1Opening", "Phase1Main", "Phase1Frenzy", "Transition", "Phase2", "Results", "WAITING_FOR_6")
    $expectedDurations = @(20, 30, 150, 30, 10, 180, 20)
    if ($trace.Count -ne $expectedPhases.Count) { return [ordered]@{ passed = $false; reason = "phase-sequence" } }
    for ($index = 0; $index -lt $expectedPhases.Count; $index++) {
        if ((Get-ContractProperty $trace[$index] "phase") -cne $expectedPhases[$index]) { return [ordered]@{ passed = $false; reason = "phase-sequence" } }
        if ($index -gt 0 -and [double](Get-ContractProperty $trace[$index] "startedAtSeconds") -le [double](Get-ContractProperty $trace[$index - 1] "startedAtSeconds")) {
            return [ordered]@{ passed = $false; reason = "phase-sequence" }
        }
        if ($index -lt $expectedDurations.Count -and [Math]::Abs([double](Get-ContractProperty $trace[$index] "durationSeconds") - $expectedDurations[$index]) -gt 5) {
            return [ordered]@{ passed = $false; reason = "phase-duration" }
        }
    }
    return [ordered]@{ passed = $true; reason = "ok" }
}

if ($PSCmdlet.ParameterSetName -ceq "ContractProbe") {
    $probe = Get-Content -LiteralPath $ContractProbePath -Raw | ConvertFrom-Json -Depth 50
    $cases = [System.Collections.Generic.List[object]]::new()
    foreach ($probeCase in @($probe.bootstrapCases)) {
        $evaluation = Test-BootstrapCaseContract -Case $probeCase -ExpectedPlayers ([int]$probeCase.expectedPlayers)
        $passed = $evaluation.passed -eq [bool]$probeCase.expectedPass -and (($evaluation.passed) -or $evaluation.reason -ceq [string]$probeCase.expectedReason)
        $cases.Add([ordered]@{ name = $probeCase.name; passed = $passed; observable = "bootstrap:$($evaluation.reason)" })
    }
    foreach ($probeCase in @($probe.task22Cases)) {
        $evaluation = Test-Task22CaseContract -Case $probeCase -ExpectedPlayers ([int]$probeCase.expectedPlayers)
        $passed = $evaluation.passed -eq [bool]$probeCase.expectedPass -and (($evaluation.passed) -or $evaluation.reason -ceq [string]$probeCase.expectedReason)
        $cases.Add([ordered]@{ name = $probeCase.name; passed = $passed; observable = "task22:$($evaluation.reason)" })
    }
    $routingCases = [System.Collections.Generic.List[object]]::new()
    foreach ($routingProbeCase in @(
        @{ name = "task22-round-6"; lane = "task-22"; players = 6 },
        @{ name = "task22-stress-8"; lane = "task-22"; players = 8 },
        @{ name = "task23-round-6"; lane = "task-23"; players = 6 },
        @{ name = "task23-stress-8"; lane = "task-23"; players = 8 },
        @{ name = "task23-bootstrap-round-6"; lane = "task-23-bootstrap"; players = 6 },
        @{ name = "task23-bootstrap-stress-8"; lane = "task-23-bootstrap"; players = 8 },
        @{ name = "F3-round-6"; lane = "F3"; players = 6 },
        @{ name = "F3-stress-8"; lane = "F3"; players = 8 }
    )) {
        $routingCases.Add([ordered]@{
            name = $routingProbeCase.name
            case = New-StudioFullRoundCaseName -Lane $routingProbeCase.lane -Players $routingProbeCase.players
        })
    }
    $catalogRoutes = @(Get-StudioCatalogRouteDefinitions)
    $probeCommit = "a" * 40
    $probeTree = "b" * 40
    $probePlace = "c" * 64
    $catalogLaunches = [System.Collections.Generic.List[object]]::new()
    foreach ($route in $catalogRoutes) {
        $routeProfiles = @($route.profiles)
        if ($routeProfiles.Count -eq 0) { $routeProfiles = @([string]::Empty) }
        foreach ($profileValue in $routeProfiles) {
            $profileText = [string]$profileValue
            $profile = if ($profileText.Length -eq 0) { $null } else { $profileText }
            $catalogLaunches.Add([ordered]@{
                test = $route.test
                players = $route.players
                profile = $profile
                argument = New-StudioCatalogRouteArgument -Route $route -Commit $probeCommit -TreeSha $probeTree -PlaceSha256 $probePlace -PlaceBytes 123 -Profile $profile
            })
        }
    }
    $failed = @($cases | Where-Object { -not $_.passed })
    $contractResult = [ordered]@{
        schemaVersion = 1
        status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
        studioCompletion = "NOT_CLAIMED"
        catalogRoutingSchema = 1
        cases = @($cases)
        routingCases = @($routingCases)
        catalogRoutes = $catalogRoutes
        catalogLaunches = @($catalogLaunches)
    }
    $contractResult | ConvertTo-Json -Depth 30
    if ($failed.Count -gt 0) { exit 1 }
    exit 0
}

function Invoke-StudioCase {
    param(
        [Parameter(Mandatory)][string]$StudioId,
        [Parameter(Mandatory)][int]$ExpectedPlayers,
        [int]$LaunchedPlayers = 0,
        [Parameter(Mandatory)][string]$CaseName,
        [string]$Fixture,
        [int]$CommandTimeout = 75
    )
    if ($LaunchedPlayers -eq 0) { $LaunchedPlayers = $ExpectedPlayers }
    if ($ExpectedPlayers -le 0 -or $LaunchedPlayers -le 0) {
        throw "STUDIO_QA_INVALID_PLAYER_COUNTS: expected=$ExpectedPlayers launched=$LaunchedPlayers"
    }
    $testName = if ($Fixture) { "${CaseName}:$Fixture" } else { $CaseName }
    $startedAt = [DateTimeOffset]::UtcNow
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        $result = Invoke-StudioAsyncTest -StudioId $StudioId -LaunchedPlayers $LaunchedPlayers `
            -TestArgument $testName -CommandTimeout $CommandTimeout
    } catch {
        $watch.Stop()
        throw "STUDIO_QA_WATCHDOG_FAILURE: case=$testName elapsed=$([Math]::Round($watch.Elapsed.TotalSeconds, 3)) error=$($_.Exception.Message)"
    }
    $watch.Stop()

    $cleanupCode = @'
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
return HttpService:JSONEncode({
    editModeActive = RunService:IsEdit(),
    running = RunService:IsRunning(),
})
'@
    $cleanupEnvelope = Invoke-McpJson -Operation "RunCode" -StudioId $StudioId -Code $cleanupCode -TimeoutSeconds 15
    $cleanupState = Convert-EmbeddedJson -Value $cleanupEnvelope.payload.parsed
    $cleanup = Wait-TestCleanup -BaselinePids $script:baselineProcessIds
    $terminalLines = Get-TerminalLogLines -Since $startedAt -CaseName $testName
    return [ordered]@{
        case = $CaseName
        fixture = $Fixture
        testArgument = $testName
        expectedPlayers = $ExpectedPlayers
        launchedPlayers = $LaunchedPlayers
        result = $result
        endTestCount = @($terminalLines).Count
        terminalLogLines = $terminalLines
        readinessSeconds = [Math]::Round($watch.Elapsed.TotalSeconds, 3)
        processSeconds = [Math]::Round($watch.Elapsed.TotalSeconds, 3)
        watchdogSeconds = $CommandTimeout
        wallSeconds = [Math]::Round($watch.Elapsed.TotalSeconds, 3)
        cleanupSeconds = $cleanup.seconds
        cleanupStabilizedSeconds = $cleanup.stabilizedSeconds
        editModeActive = [bool]$cleanupState.editModeActive
        childProcessCount = @($cleanup.remaining).Count
        remainingChildProcesses = $cleanup.remaining
        mcpResult = $result | ConvertTo-Json -Compress -Depth 50
    }
}

function Invoke-StudioCatalogCapture {
    param(
        [Parameter(Mandatory)][string]$StudioId,
        [Parameter(Mandatory)][string]$TestArgument,
        [ValidateSet(1,2,4,6)][int]$LaunchedPlayers = 1,
        [int]$CommandTimeout = 600
    )
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        $result = Invoke-StudioAsyncTest -StudioId $StudioId -LaunchedPlayers $LaunchedPlayers `
            -TestArgument $TestArgument -CommandTimeout $CommandTimeout
    } catch {
        $watch.Stop()
        throw "STUDIO_QA_CATALOG_WATCHDOG_FAILURE: elapsed=$([Math]::Round($watch.Elapsed.TotalSeconds,3)) error=$($_.Exception.Message)"
    }
    $watch.Stop()
    $cleanupCode = 'local h=game:GetService("HttpService"); local r=game:GetService("RunService"); return h:JSONEncode({editModeActive=r:IsEdit(),running=r:IsRunning()})'
    $cleanupEnvelope = Invoke-McpJson -Operation "RunCode" -StudioId $StudioId -Code $cleanupCode -TimeoutSeconds 15
    $cleanupState = Convert-EmbeddedJson -Value $cleanupEnvelope.payload.parsed
    $cleanup = Wait-TestCleanup -BaselinePids $script:baselineProcessIds
    if (-not [bool]$cleanupState.editModeActive -or @($cleanup.remaining).Count -ne 0 -or $cleanup.seconds -gt 15) { throw "STUDIO_QA_CATALOG_CLEANUP_FAILED" }
    return [ordered]@{ testArgument=$TestArgument; launchedPlayers=$LaunchedPlayers; processSeconds=[Math]::Round($watch.Elapsed.TotalSeconds,3); cleanupSeconds=$cleanup.seconds; editModeActive=[bool]$cleanupState.editModeActive; childProcessCount=@($cleanup.remaining).Count; terminalStatus=[string]$result.status; terminalResultCount=@($result.results).Count; result=$result }
}

function Set-StudioCatalogLatency {
    param(
        [Parameter(Mandatory)][string]$StudioId,
        [Parameter(Mandatory)][ValidateSet(0,50,150)][int]$LatencyMs
    )
    $code = @"
local HttpService = game:GetService("HttpService")
local network = settings().Network
network.InboundNetworkMinDelayMs = $LatencyMs
network.OutboundNetworkMinDelayMs = $LatencyMs
network.InboundNetworkJitterMs = 0
network.OutboundNetworkJitterMs = 0
network.InboundNetworkLossPercent = 0
network.OutboundNetworkLossPercent = 0
return HttpService:JSONEncode({
    requestedLatencyMs=$LatencyMs,
    inboundLatencyMs=network.InboundNetworkMinDelayMs,
    outboundLatencyMs=network.OutboundNetworkMinDelayMs,
    readbackMatched=network.InboundNetworkMinDelayMs == $LatencyMs and network.OutboundNetworkMinDelayMs == $LatencyMs,
})
"@
    $envelope = Invoke-McpJson -Operation "RunCode" -StudioId $StudioId -Code $code -TimeoutSeconds 30
    $profile = Convert-EmbeddedJson -Value $envelope.payload.parsed
    if (-not [bool]$profile.readbackMatched) { throw "FINAL_STUDIO_NETWORK_PROFILE_READBACK_MISMATCH:$LatencyMs" }
    return $profile
}

function Set-StudioRuntimeProfile {
    param(
        [Parameter(Mandatory)][string]$StudioId,
        [Parameter(Mandatory)][ValidateSet("desktop","gamepad","phone","tablet")][string]$Device,
        [Parameter(Mandatory)][ValidateSet(50,150)][int]$LatencyMs
    )
    $form = @{desktop="Desktop";gamepad="Console";phone="Phone";tablet="Tablet"}[$Device]
    $code = @"
local HttpService = game:GetService("HttpService")
local simulator = game:GetService("StudioDeviceSimulatorService")
local targetForm = Enum.DeviceForm.$form
local selectedId = nil
for _, deviceId in simulator:GetDeviceListAsync() do
    local info = simulator:GetDeviceInfoAsync(deviceId)
    if info.DeviceForm == targetForm then
        selectedId = deviceId
        break
    end
end
if selectedId == nil then error("FINAL_STUDIO_DEVICE_PROFILE_UNAVAILABLE:$Device") end
simulator:SetDeviceAsync(selectedId)
local observedId = simulator:GetDeviceAsync()
local observedInfo = simulator:GetDeviceInfoAsync(observedId)
local network = settings().Network
network.InboundNetworkMinDelayMs = $LatencyMs
network.OutboundNetworkMinDelayMs = $LatencyMs
network.InboundNetworkJitterMs = 0
network.OutboundNetworkJitterMs = 0
network.InboundNetworkLossPercent = 0
network.OutboundNetworkLossPercent = 0
return HttpService:JSONEncode({
    deviceProfile = {source="StudioDeviceSimulatorService", requested="$Device", deviceId=observedId, observedForm=tostring(observedInfo.DeviceForm), readbackMatched=observedId == selectedId and observedInfo.DeviceForm == targetForm},
    networkProfile = {source="StudioNetworkSettings", requestedLatencyMs=$LatencyMs, inboundLatencyMs=network.InboundNetworkMinDelayMs, outboundLatencyMs=network.OutboundNetworkMinDelayMs, readbackMatched=network.InboundNetworkMinDelayMs == $LatencyMs and network.OutboundNetworkMinDelayMs == $LatencyMs}
})
"@
    $envelope = Invoke-McpJson -Operation "RunCode" -StudioId $StudioId -Code $code -TimeoutSeconds 30
    if ($envelope.payload.isError) { throw "FINAL_STUDIO_PROFILE_CONFIGURATION_FAILED:$($envelope.payload.text)" }
    $profile = Convert-EmbeddedJson -Value $envelope.payload.parsed
    if (-not [bool]$profile.deviceProfile.readbackMatched -or -not [bool]$profile.networkProfile.readbackMatched) { throw "FINAL_STUDIO_PROFILE_READBACK_MISMATCH:$Device/$LatencyMs" }
    return $profile
}

function New-StudioCatalogEntry {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][object[]]$RawResults,
        [string[]]$Suites = @(),
        [string[]]$TestPatterns = @(),
        [string[]]$Classes = @()
    )
    $indexes = [System.Collections.Generic.List[int]]::new()
    for ($index = 0; $index -lt $RawResults.Count; $index++) {
        $item = $RawResults[$index]
        $suiteMatch = $Suites.Count -eq 0 -or [string]$item.suite -in $Suites
        $testMatch = $TestPatterns.Count -eq 0
        foreach ($pattern in $TestPatterns) { if ([string]$item.test -like $pattern) { $testMatch = $true; break } }
        $classMatch = $Classes.Count -eq 0 -or [string]$item.class -in $Classes
        if ($suiteMatch -and $testMatch -and $classMatch -and [string]$item.status -ceq "PASS") { $indexes.Add($index) }
    }
    return [ordered]@{ name=$Name; status=if($indexes.Count -gt 0){"PASS"}else{"FAIL"}; rawResultIndexes=@($indexes); observable="matchedRawResults=$($indexes.Count)" }
}

try {
$root = Get-FoodChainRoot
$bootstrapCapture = $Lane -ceq "task-23-bootstrap"
$fullRound = $Lane -in @("task-22", "task-23-bootstrap", "task-23", "F3")
if ($Lane -notin @("task-1", "task-22", "task-23-bootstrap", "task-23", "F3")) { throw "STUDIO_QA_WRONG_LANE: expected=task-1|task-22|task-23-bootstrap|task-23|F3 actual=$Lane" }
if ($ReadinessContractOnly -and -not $fullRound) { throw "STUDIO_QA_READINESS_CONTRACT_REQUIRES_TASK22" }
$evidence = if ($OutputDir) {
    if ($Lane -ceq "F3") { (Assert-FinalLaneContext -Lane F3 -OutputDir $OutputDir).output } else { Assert-FoodChainDescendant -Root $root -Path $OutputDir -FailureName "STUDIO_QA_OUTPUT_OUTSIDE_ROOT" }
} else { Join-Path $root $(if ($fullRound) { ".omo\evidence\todo22-final\positive\raw" } else { ".omo\start-work\artifacts\todo-1" }) }
$expectedPlace = [IO.Path]::GetFullPath($(if ($Lane -in @("task-23-bootstrap", "task-23", "F3")) { $Place } else { Join-Path $root $(if ($fullRound) { "build\food-chain.rbxlx" } else { "build\bootstrap-smoke.rbxlx" }) }))
$script:studioQaPlacePath = $expectedPlace
$requestedPlace = [IO.Path]::GetFullPath($Place)
if ($requestedPlace -cne $expectedPlace) { throw "STUDIO_QA_WRONG_PLACE: expected=$expectedPlace actual=$requestedPlace" }
& (Join-Path $PSScriptRoot "open-studio.ps1") -Place $requestedPlace -Commit $Commit -Lane $Lane -ValidateOnly | Out-Null
if ($LASTEXITCODE -ne 0) { throw "STUDIO_QA_OPEN_VALIDATION_FAILED: exit=$LASTEXITCODE" }

$binding = if ($fullRound) {
    $bindingText = Get-Content -LiteralPath (Join-Path $root ".tmp\BootstrapBuildBinding.luau") -Raw
    [ordered]@{
        commitSha = [regex]::Match($bindingText, 'commitSha\s*=\s*"([0-9a-f]{40})"').Groups[1].Value
        lane = [regex]::Match($bindingText, 'lane\s*=\s*"([^"]*)"').Groups[1].Value
        projectName = [regex]::Match($bindingText, 'projectName\s*=\s*"([^"]*)"').Groups[1].Value
        placeSha256 = Get-FoodChainSha256 -Path $expectedPlace
    }
} else {
    Get-Content -LiteralPath (Join-Path $root "build\bootstrap-smoke.binding.json") -Raw | ConvertFrom-Json
}
if ($Lane -ceq "task-23") {
    $actualTree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    Assert-StudioCandidateIdentity -CandidatePath $expectedPlace -Commit $Commit -TreeSha $actualTree | Out-Null
}
if ($Lane -ceq "F3") {
    $actualTree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    Assert-FrozenCandidateIdentity -CandidatePath $expectedPlace -Commit $Commit -TreeSha $actualTree | Out-Null
}
$script:baselineProcessIds = @(Get-Process -ErrorAction SilentlyContinue |
    Where-Object { $_.ProcessName -in $script:studioQaRuntime.processNames } |
    ForEach-Object { $_.Id })

$listEnvelope = $null
$candidates = @()
$registrationAttempts = [System.Collections.Generic.List[object]]::new()
$stableRegistrationKey = $null
$stableRegistrationCount = 0
for ($attempt = 1; $attempt -le 15; $attempt++) {
    $listEnvelope = Invoke-McpJson -Operation "ListStudios" -TimeoutSeconds 30
    $listedCandidates = @(Get-StudioCandidates -ListEnvelope $listEnvelope)
    $namedCandidates = @($listedCandidates | Where-Object {
        $_.raw.name -ceq [IO.Path]::GetFileName($expectedPlace)
    })
    $registrationKey = (@($namedCandidates | ForEach-Object { $_.id } | Sort-Object) -join ",")
    if ($registrationKey -and $registrationKey -ceq $stableRegistrationKey) {
        $stableRegistrationCount++
    } elseif ($registrationKey) {
        $stableRegistrationKey = $registrationKey
        $stableRegistrationCount = 1
    } else {
        $stableRegistrationKey = $null
        $stableRegistrationCount = 0
    }
    $registrationAttempts.Add([ordered]@{
        attempt = $attempt
        studioCount = $listedCandidates.Count
        exactNamedStudioCount = $namedCandidates.Count
        exactNamedStudioIds = @($namedCandidates | ForEach-Object { $_.id })
        consecutiveStableCount = $stableRegistrationCount
        proxyProcessId = $listEnvelope.proxyProcessId
    })
    if ($stableRegistrationCount -ge 2) {
        $candidates = $namedCandidates
        break
    }
    Start-Sleep -Seconds 1
}
Write-FoodChainJson -Value $listEnvelope -Path (Join-Path $evidence "mcp-list-studios.json")
Write-FoodChainJson -Value ([ordered]@{
    schemaVersion = 1
    status = if ($candidates.Count -gt 0) { "PASS" } else { "FAIL" }
    attempts = @($registrationAttempts)
}) -Path (Join-Path $evidence "mcp-registration-attempts.json")
if ($candidates.Count -eq 0) { throw "STUDIO_QA_NO_STUDIOS: list_roblox_studios returned no instance IDs" }

$sentinelCode = @'
local HttpService = game:GetService("HttpService")
local binding = require(game:GetService("ReplicatedStorage"):WaitForChild("BootstrapBuildBinding"))
local StudioService = game:GetService("StudioService")
return HttpService:JSONEncode({
    sentinel = "FOOD_CHAIN_MCP_OK",
    gameName = game.Name,
    commitSha = binding.commitSha,
    lane = binding.lane,
    projectName = binding.projectName,
    ownerAuthenticated = StudioService:GetUserId() > 0,
})
'@
$selected = $null
$sentinel = $null
$loggedOutBoundStudio = $false
$expectedBindingLane = if ($Lane -in @("task-23-bootstrap", "F3")) { "task-23" } else { $Lane }
$probeResults = [System.Collections.Generic.List[object]]::new()
foreach ($candidate in $candidates) {
    try {
        $probe = Invoke-McpJson -Operation "RunCode" -StudioId $candidate.id -Code $sentinelCode -TimeoutSeconds 20
        $parsed = Convert-EmbeddedJson -Value $probe.payload.parsed
        $probeResults.Add([ordered]@{ studioId = $candidate.id; status = "PASS"; result = $parsed })
        $bindingMatches = $parsed.sentinel -ceq "FOOD_CHAIN_MCP_OK" -and
            $parsed.commitSha -ceq $Commit -and
            $parsed.lane -ceq $expectedBindingLane -and
            $parsed.gameName -ceq [IO.Path]::GetFileName($expectedPlace) -and
            $parsed.projectName -ceq $(if ($fullRound) { "FoodChain" } else { "FoodChainBootstrap" })
        if ($bindingMatches -and $parsed.ownerAuthenticated -ne $true) {
            $loggedOutBoundStudio = $true
        }
        if ($bindingMatches -and $parsed.ownerAuthenticated -eq $true) {
            if ($selected) { throw "STUDIO_QA_AMBIGUOUS_TARGET: more than one exact bound Studio instance" }
            $selected = $candidate
            $sentinel = $parsed
        }
    } catch {
        $probeResults.Add([ordered]@{ studioId = $candidate.id; status = "FAIL"; error = $_.Exception.Message })
    }
}
Write-FoodChainJson -Value ([ordered]@{ candidates = $candidates; probes = @($probeResults) }) -Path (Join-Path $evidence "mcp-sentinel-probes.json")
if ($loggedOutBoundStudio) { Assert-FoodChainOwnerAuthenticated -OwnerAuthenticated $false | Out-Null }
if (-not $selected) {
    throw "STUDIO_QA_BOUND_STUDIO_NOT_FOUND: no MCP instance matched commit=$Commit lane=$Lane place=$([IO.Path]::GetFileName($expectedPlace)) project=$(if ($fullRound) { 'FoodChain' } else { 'FoodChainBootstrap' })"
}

$caseResults = [System.Collections.Generic.List[object]]::new()
if ($ReadinessContractOnly) {
    $entry = Invoke-StudioCase -StudioId $selected.id -ExpectedPlayers 1 -CaseName "task22-contract-1" -Fixture "readiness-contract" -CommandTimeout 75
    $runtimeResults = @($entry.result.results)
    $runtimePass = $entry.result.status -ceq "FOOD_CHAIN_TASK22_READINESS_CONTRACT_OK" -and
        [int]$entry.result.failedCases -eq 0 -and $runtimeResults.Count -eq 8 -and
        @($runtimeResults | Where-Object { -not $_.passed }).Count -eq 0 -and
        $entry.endTestCount -eq 1 -and $entry.cleanupSeconds -le 15 -and $entry.editModeActive -and $entry.childProcessCount -eq 0
    $runtimeQa = [ordered]@{
        schemaVersion = 1
        status = if ($runtimePass) { "PASS" } else { "FAIL" }
        studioCompletion = "NOT_CLAIMED"
        commitSha = $Commit
        lane = $Lane
        readinessContract = $entry
        capturedAt = [DateTimeOffset]::Now.ToString("o")
    }
    Write-FoodChainJson -Value $runtimeQa -Path (Join-Path $evidence "studio-task22-readiness-contract.json")
    $runtimeQa | ConvertTo-Json -Depth 30
    if (-not $runtimePass) { throw "STUDIO_QA_TASK22_READINESS_CONTRACT_FAILED" }
    return
}
foreach ($playerCount in $Players) {
    if ($playerCount -notin @(6, 8)) { throw "STUDIO_QA_UNSUPPORTED_PLAYER_COUNT: $playerCount" }
    $caseName = if ($fullRound) { New-StudioFullRoundCaseName -Lane $Lane -Players $playerCount } else { "bootstrap-$playerCount" }
    $entry = Invoke-StudioCase -StudioId $selected.id -ExpectedPlayers $playerCount -CaseName $caseName -CommandTimeout $(if ($fullRound) { 600 } else { 75 })
    if ($Lane -in @("task-23-bootstrap", "task-23", "F3")) {
        $casePassed = $entry.result.status -ceq "FOOD_CHAIN_STUDIO_CASE_OK" -and
            [int]$entry.result.projectErrors -eq 0 -and $entry.endTestCount -eq 1 -and
            $entry.cleanupSeconds -le 15 -and $entry.editModeActive -and $entry.childProcessCount -eq 0
        $entry["schemaVersion"] = 1
        $entry["status"] = if ($casePassed) { "PASS" } else { "FAIL" }
        $entry["kind"] = "studio-case"
        $entry["rcSha"] = $Commit
        $entry["treeSha"] = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
        $entry["placeSha256"] = $binding.placeSha256
    }
    $caseResults.Add($entry)
    Write-FoodChainJson -Value $entry -Path (Join-Path $evidence "studio-$($entry.case).json")
}

$catalogCaptures = [System.Collections.Generic.List[object]]::new()
$runtimeWitnesses = [System.Collections.Generic.List[object]]::new()
$targetedRuntimeWitnesses = [System.Collections.Generic.List[object]]::new()
$catalogEntries = @()
if ($Lane -in @("task-23-bootstrap", "task-23", "F3")) {
    if (@(Compare-Object @($Devices | Sort-Object) @("desktop","gamepad","phone","tablet")).Count -ne 0 -or $Devices.Count -ne 4) { throw "STUDIO_QA_DEVICE_MATRIX_INVALID" }
    if (@(Compare-Object @($Latency | Sort-Object) @(50,150)).Count -ne 0 -or $Latency.Count -ne 2) { throw "STUDIO_QA_LATENCY_MATRIX_INVALID" }
    $tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    $placeBytes = (Get-Item -LiteralPath $expectedPlace).Length
    $attestation = "$Commit.$tree.$($binding.placeSha256).$placeBytes"
    $allRawResults = [System.Collections.Generic.List[object]]::new()
    foreach ($device in @("desktop","gamepad","phone","tablet")) {
        foreach ($latencyMs in @(50,150)) {
            $profile = Set-StudioRuntimeProfile -StudioId $selected.id -Device $device -LatencyMs $latencyMs
            $testArgument = "todo23:all:all:7302026:catalog:$Commit`:$tree`:$($binding.placeSha256)`:$placeBytes`:$attestation`:$device`:$latencyMs"
            $capture = Invoke-StudioCatalogCapture -StudioId $selected.id -TestArgument $testArgument
            $runtimePassed = $capture.result.status -ceq "FOOD_CHAIN_TESTS_OK" -and [int]$capture.result.failed -eq 0 -and
                [int]$capture.result.testCount -gt 0 -and [string]$capture.result.device -ceq $device -and
                [int]$capture.result.latencyMs -eq $latencyMs -and [bool]$capture.result.runtimeWitnessed
            $artifact = Join-Path $evidence "studio-catalog-raw-$device-$latencyMs.json"
            $rawCatalogChild = [ordered]@{schemaVersion=1;status=if($runtimePassed){"PASS"}else{"FAIL"};kind="raw-catalog";rcSha=$Commit;treeSha=$tree;placeSha256=$binding.placeSha256;device=$device;latencyMs=$latencyMs;runtimeWitnessed=[bool]$capture.result.runtimeWitnessed;rawCatalog=$capture.result;capture=$capture}
            Write-FoodChainJson -Value $rawCatalogChild -Path $artifact -Depth 100
            $catalogCaptures.Add($capture)
            $runtimeWitnesses.Add([ordered]@{device=$device;latencyMs=$latencyMs;status=$rawCatalogChild.status;runtimeWitnessed=$rawCatalogChild.runtimeWitnessed;deviceProfile=$profile.deviceProfile;networkProfile=$profile.networkProfile;artifact=$artifact;result=$capture.result})
            foreach ($rawResult in @($capture.result.results)) { $allRawResults.Add($rawResult) }
        }
    }
    $catalogRoutes = @(Get-StudioCatalogRouteDefinitions)
    foreach ($route in $catalogRoutes) {
        $routeProfiles = @($route.profiles)
        if ($routeProfiles.Count -eq 0) { $routeProfiles = @([string]::Empty) }
        foreach ($profileValue in $routeProfiles) {
            $profileText = [string]$profileValue
            $profile = if ($profileText.Length -eq 0) { $null } else { $profileText }
            $networkProfile = $null
            if ($null -ne $profile) {
                $networkProfile = Set-StudioCatalogLatency -StudioId $selected.id -LatencyMs ([int]$profile)
            }
            $testArgument = New-StudioCatalogRouteArgument -Route $route -Commit $Commit -TreeSha $tree `
                -PlaceSha256 $binding.placeSha256 -PlaceBytes $placeBytes -Profile $profile
            $capture = Invoke-StudioCatalogCapture -StudioId $selected.id -TestArgument $testArgument -LaunchedPlayers ([int]$route.players)
            $exactResults = @($capture.result.results)
            $runtimePassed = $capture.result.status -ceq "FOOD_CHAIN_TESTS_OK" -and
                [int]$capture.result.failed -eq 0 -and [int]$capture.result.testCount -eq 1 -and
                $exactResults.Count -eq 1 -and [string]$exactResults[0].test -ceq [string]$route.test -and
                [string]$exactResults[0].suite -ceq [string]$route.suite -and
                [string]$exactResults[0].class -ceq [string]$route.mode -and
                [string]$exactResults[0].status -ceq "PASS" -and [bool]$capture.result.runtimeWitnessed -and
                [int]$capture.launchedPlayers -eq [int]$route.players -and
                ($null -eq $profile -or ([string]$capture.result.device -ceq $profile -and [bool]$networkProfile.readbackMatched))
            $profileLabel = if ($null -eq $profile) { "default" } else { $profile }
            $safeTestName = [regex]::Replace([string]$route.test, '[^a-zA-Z0-9_-]', '-')
            $artifact = Join-Path $evidence "studio-catalog-targeted-$safeTestName-$profileLabel.json"
            $targetedChild = [ordered]@{
                schemaVersion = 1; status = if ($runtimePassed) { "PASS" } else { "FAIL" }; kind = "targeted-catalog"
                rcSha = $Commit; treeSha = $tree; placeSha256 = $binding.placeSha256
                test = $route.test; suite = $route.suite; mode = $route.mode; expectedPlayers = $route.players
                profile = $profile; networkProfile = $networkProfile; runtimeWitnessed = [bool]$capture.result.runtimeWitnessed
                rawCatalog = $capture.result; capture = $capture
            }
            Write-FoodChainJson -Value $targetedChild -Path $artifact -Depth 100
            $catalogCaptures.Add($capture)
            $targetedRuntimeWitnesses.Add([ordered]@{
                test = $route.test; suite = $route.suite; mode = $route.mode; expectedPlayers = $route.players
                profile = $profile; status = $targetedChild.status; runtimeWitnessed = $targetedChild.runtimeWitnessed
                networkProfile = $networkProfile; artifact = $artifact; capture = $capture; result = $capture.result
            })
            foreach ($rawResult in $exactResults) { $allRawResults.Add($rawResult) }
        }
    }
    $rawResults = @($allRawResults)
    $allRuntimePassed = @($runtimeWitnesses | Where-Object { $_.status -cne "PASS" }).Count -eq 0 -and
        @($targetedRuntimeWitnesses | Where-Object { $_.status -cne "PASS" }).Count -eq 0
    $catalogCapture = [ordered]@{status=if($allRuntimePassed){"FOOD_CHAIN_TESTS_OK"}else{"FOOD_CHAIN_TESTS_FAIL"};failed=@($rawResults|Where-Object{$_.status -cne "PASS"}).Count;passed=@($rawResults|Where-Object{$_.status -ceq "PASS"}).Count;testCount=$rawResults.Count;results=$rawResults}
    $catalogEntries = @(
        (New-StudioCatalogEntry -Name "gadgets" -RawResults $rawResults -Suites @("gadget-transactions")),
        (New-StudioCatalogEntry -Name "recipes" -RawResults $rawResults -Suites @("crafting")),
        (New-StudioCatalogEntry -Name "abilities" -RawResults $rawResults -Suites @("ability_pipeline")),
        (New-StudioCatalogEntry -Name "utilities" -RawResults $rawResults -Suites @("match") -TestPatterns @("*utilities*")),
        (New-StudioCatalogEntry -Name "combat_trade_rewind" -RawResults $rawResults -Suites @("combat") -TestPatterns @("combat-trade-rewind-current-veto-and-ledger-expiry")),
        (New-StudioCatalogEntry -Name "transition_atomic" -RawResults $rawResults -TestPatterns @("*transition*")),
        (New-StudioCatalogEntry -Name "ability_pipeline" -RawResults $rawResults -Suites @("ability_pipeline")),
        (New-StudioCatalogEntry -Name "spawn_fallback" -RawResults $rawResults -Suites @("match") -TestPatterns @("spawn_fallback")),
        (New-StudioCatalogEntry -Name "score_ledger" -RawResults $rawResults -Suites @("match") -TestPatterns @("score_ledger")),
        (New-StudioCatalogEntry -Name "persistence" -RawResults $rawResults -Suites @("persistence")),
        (New-StudioCatalogEntry -Name "receipts" -RawResults $rawResults -Suites @("receipts")),
        (New-StudioCatalogEntry -Name "reconnect" -RawResults $rawResults -TestPatterns @("*reconnect*")),
        (New-StudioCatalogEntry -Name "late-join" -RawResults $rawResults -TestPatterns @("*late-join*")),
        (New-StudioCatalogEntry -Name "localization" -RawResults $rawResults -TestPatterns @("*localization*")),
        (New-StudioCatalogEntry -Name "accessibility" -RawResults $rawResults -TestPatterns @("*accessibility*")),
        [ordered]@{name="console";status=if(@($caseResults|Where-Object{[int]$_.result.projectErrors -ne 0}).Count -eq 0){"PASS"}else{"FAIL"};rawResultIndexes=@();observable="n6/n8 projectErrors=0"},
        (New-StudioCatalogEntry -Name "performance" -RawResults $rawResults -TestPatterns @("*performance*")),
        (New-StudioCatalogEntry -Name "critical-injections" -RawResults $rawResults -Suites @("adversarial") -Classes @("failure"))
    )
}

$adversarialResults = [System.Collections.Generic.List[object]]::new()
if ($IncludeAdversarial) {
    $fixtures = @(
        @{ name = "missing-ready"; fixture = "missing-ready"; expectedReason = "inner-timeout"; launchedPlayers = 6 },
        @{ name = "duplicate-ready"; fixture = "duplicate-ready"; expectedReason = "duplicate-ready"; launchedPlayers = 6 },
        @{ name = "extra-player"; fixture = "extra-player"; expectedReason = "extra-player"; launchedPlayers = 7 },
        @{ name = "extra-ready"; fixture = "extra-ready"; expectedReason = "extra-ready"; launchedPlayers = 6 },
        @{ name = "project-error"; fixture = "project-error"; expectedReason = "project-error"; launchedPlayers = 6 },
        @{ name = "inner-timeout"; fixture = "inner-timeout"; expectedReason = "inner-timeout"; launchedPlayers = 6 }
    )
    foreach ($fixture in $fixtures) {
        $entry = Invoke-StudioCase -StudioId $selected.id -ExpectedPlayers 6 -LaunchedPlayers $fixture.launchedPlayers -CaseName "bootstrap-6" -Fixture $fixture.fixture
        $passed = $entry.result.status -ceq "FOOD_CHAIN_BOOTSTRAP_FAIL" -and
            $entry.result.reason -ceq $fixture.expectedReason -and
            $entry.endTestCount -eq 1 -and
            $entry.cleanupSeconds -le 15 -and
            $entry.editModeActive -and
            $entry.childProcessCount -eq 0
        if ($passed -and $fixture.name -ceq "extra-player") {
            $passed = $entry.launchedPlayers -eq 7 -and
                $entry.result.expectedPlayers -eq 6 -and
                $entry.result.serverPlayers -eq 7 -and
                $entry.cleanupSeconds -le 15 -and
                $entry.editModeActive
        }
        $adversarialResults.Add([ordered]@{ name = $fixture.name; passed = $passed; expectedReason = $fixture.expectedReason; entry = $entry })
    }
    Write-FoodChainJson -Value ([ordered]@{ schemaVersion = 1; status = if (@($adversarialResults | Where-Object { -not $_.passed }).Count -eq 0) { "PASS" } else { "FAIL" }; scenarios = @($adversarialResults) }) -Path (Join-Path $evidence "studio-adversarial.json")
}

$positivePass = $caseResults.Count -eq 2
foreach ($entry in $caseResults) {
    $n = [int]($entry.case -replace '^.*-', '')
    $properties = @($entry.result.PSObject.Properties.Name | Sort-Object)
    $expectedProperties = if ($fullRound) {
        @("case", "cleanupStatus", "expectedPlayers", "lifecycleSeconds", "observedLifecycleSeconds", "phaseTrace", "projectErrors", "readinessSeconds", "readyClients", "scenarioStatus", "serverPlayers", "status", "uniqueUserIds", "warmupSeconds" | Sort-Object)
    } else {
        @("case", "expectedPlayers", "projectErrors", "readyClients", "serverPlayers", "status", "uniqueUserIds" | Sort-Object)
    }
    $positivePass = $positivePass -and @(Compare-Object $properties $expectedProperties).Count -eq 0 -and
        $entry.result.status -ceq $(if ($fullRound) { "FOOD_CHAIN_STUDIO_CASE_OK" } else { "FOOD_CHAIN_BOOTSTRAP_OK" }) -and $entry.result.case -ceq $entry.case -and
        $entry.result.expectedPlayers -eq $n -and $entry.result.serverPlayers -eq $n -and
        $entry.result.readyClients -eq $n -and $entry.result.uniqueUserIds -eq $n -and
        $entry.result.projectErrors -eq 0 -and $entry.endTestCount -eq 1 -and
        $entry.wallSeconds -le $(if ($fullRound) { 615 } else { 90 }) -and
        $entry.cleanupSeconds -le 15 -and $entry.editModeActive -and $entry.childProcessCount -eq 0
    if ($fullRound) {
        $fullRoundContract = Test-Task22CaseContract -Case $entry -ExpectedPlayers $n
        $positivePass = $positivePass -and $fullRoundContract.passed
    } else {
        $positivePass = $positivePass -and $entry.readinessSeconds -le 60
    }
}
$adversarialPass = -not $IncludeAdversarial -or @($adversarialResults | Where-Object { -not $_.passed }).Count -eq 0
$qa = [ordered]@{
    schemaVersion = 1
    status = if ($positivePass -and $adversarialPass) { "PASS" } else { "FAIL" }
    mcpConnection = "green"
    sentinel = $sentinel.sentinel
    placePath = $expectedPlace
    placeSha256 = $binding.placeSha256
    commitSha = $Commit
    lane = $Lane
    studioInstanceId = $selected.id
    studioList = $candidates
    sentinelResult = $sentinel
    cases = @($caseResults)
    adversarialIncluded = [bool]$IncludeAdversarial
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
if ($Lane -in @("task-23-bootstrap", "task-23", "F3")) {
    $qa["producer"] = "scripts/run-studio-multiplayer.ps1"
    $qa["catalogRoutingSchema"] = 1
    $qa["studioProduced"] = $true
    $qa["evidenceRole"] = $(if ($bootstrapCapture) { "premanifest-bootstrap" } else { "candidate-catalog" })
    $qa["rcSha"] = $Commit
    $qa["treeSha"] = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    $qa["players"] = @(6,8)
    $qa["devices"] = @("desktop","gamepad","phone","tablet")
    $qa["latencyMs"] = @(50,150)
    $qa["sharedOracle"] = [ordered]@{ readinessInnerSeconds=60; readinessWatchdogSeconds=75; postReadinessWindowSeconds=525; cleanupSeconds=15; totalSeconds=615; terminalEndTestCount=1; conditionalLeaveTest=$true; editModeAndZeroChildRequired=$true }
    $qa["rawCatalog"] = $catalogCapture
    $qa["runtimeWitnesses"] = @($runtimeWitnesses)
    $qa["targetedRuntimeWitnesses"] = @($targetedRuntimeWitnesses)
    $qa["evidenceChildren"] = @($runtimeWitnesses | ForEach-Object { [ordered]@{kind="raw-catalog";device=$_.device;latencyMs=$_.latencyMs;path=$_.artifact} }) + @($caseResults | ForEach-Object {
        [ordered]@{kind="studio-case";case=$_.case;expectedPlayers=$_.expectedPlayers;path=(Join-Path $evidence "studio-$($_.case).json")}
    }) + @($targetedRuntimeWitnesses | ForEach-Object { [ordered]@{kind="targeted-catalog";test=$_.test;expectedPlayers=$_.expectedPlayers;profile=$_.profile;path=$_.artifact} })
    $qa["catalogEntries"] = $catalogEntries
    if ($catalogCapture.status -cne "FOOD_CHAIN_TESTS_OK" -or @($catalogEntries | Where-Object { $_.status -cne "PASS" }).Count -gt 0) { $qa.status = "FAIL" }
    Assert-StudioCatalogEvidence -Report $qa -Commit $Commit -TreeSha $qa.treeSha -PlaceSha256 $qa.placeSha256 -AllowPremanifestBootstrap:$bootstrapCapture
}
$qaName = if ($bootstrapCapture) { "studio-bootstrap-runtime.json" } elseif ($Lane -in @("task-23", "F3")) { "studio-catalog.json" } else { "studio-qa.json" }
Write-FoodChainJson -Value $qa -Path (Join-Path $evidence $qaName)
$qa | ConvertTo-Json -Depth 30
if ($qa.status -cne "PASS") { throw "STUDIO_QA_FAILED: see $(Join-Path $evidence 'studio-qa.json')" }
} finally {
    Stop-McpSession
}
