[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Place,
    [ValidateSet("config", "decoder", "rng", "profile-store", "world", "ui", "all")][string]$Suite,
    [ValidateSet("happy", "failure", "all")][string]$Mode,
    [int]$Seed = 7302026,
    [string]$TestName,
    [Parameter(Mandatory)][string]$OutputPath,
    [string]$ExpectedTestStatus = "FOOD_CHAIN_TESTS_OK",
    [ValidateRange(10, 120)][int]$RegistrationTimeoutSeconds = 60,
    [ValidateRange(10, 180)][int]$TestTimeoutSeconds = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

function Convert-EmbeddedJson {
    param([Parameter(Mandatory)]$Value)
    if ($Value -isnot [string]) { return $Value }
    $text = $Value.Trim()
    try { return $text | ConvertFrom-Json -Depth 60 } catch {}
    for ($start = 0; $start -lt $text.Length; $start++) {
        if ($text[$start] -ne '{' -and $text[$start] -ne '[') { continue }
        for ($end = $text.Length; $end -gt $start; $end--) {
            try { return $text.Substring($start, $end - $start) | ConvertFrom-Json -Depth 60 } catch {}
        }
    }
    throw "TODO3_STUDIO_JSON_MISSING: $text"
}

function Start-McpSession {
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = (Get-Command pwsh -ErrorAction Stop).Source
    foreach ($argument in @(
        "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
        "-File", (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Invoke-RobloxMcp.ps1"),
        "-Operation", "Session", "-TimeoutSeconds", "120", "-AllowDirectExecutable"
    )) {
        $psi.ArgumentList.Add($argument)
    }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $psi
    if (-not $process.Start()) { throw "TODO3_MCP_SESSION_START_FAILED" }
    return [ordered]@{ process = $process; stderrTask = $process.StandardError.ReadToEndAsync(); nextRequestId = 0 }
}

function Invoke-McpSession {
    param(
        [Parameter(Mandatory)]$Session,
        [Parameter(Mandatory)][string]$Operation,
        [string]$StudioId,
        [string]$Code,
        [int]$TimeoutSeconds = 30
    )
    $Session.nextRequestId++
    $requestId = $Session.nextRequestId
    $request = [ordered]@{ sessionRequestId = $requestId; operation = $Operation; timeoutSeconds = $TimeoutSeconds }
    if ($StudioId) { $request["studioId"] = $StudioId }
    if ($Code) { $request["code"] = $Code }
    $Session.process.StandardInput.WriteLine(($request | ConvertTo-Json -Compress -Depth 20))
    $Session.process.StandardInput.Flush()
    $readTask = $Session.process.StandardOutput.ReadLineAsync()
    if (-not $readTask.Wait(($TimeoutSeconds + 5) * 1000)) { throw "TODO3_MCP_SESSION_TIMEOUT: operation=$Operation" }
    $line = $readTask.Result
    if ($null -eq $line) { throw "TODO3_MCP_SESSION_CLOSED: operation=$Operation" }
    $response = $line | ConvertFrom-Json -Depth 60
    if ($response.sessionRequestId -ne $requestId) {
        throw "TODO3_MCP_SESSION_MISMATCH: expected=$requestId actual=$($response.sessionRequestId)"
    }
    if ($response.status -cne "PASS") { throw "TODO3_MCP_SESSION_FAILURE: operation=$Operation error=$($response.error)" }
    return $response
}

function Stop-McpSession {
    param($Session)
    if ($null -eq $Session) { return }
    try { $Session.process.StandardInput.Close() } catch {}
    if (-not $Session.process.WaitForExit(3000)) {
        $Session.process.Kill($true)
        $Session.process.WaitForExit(3000) | Out-Null
    }
    $Session.process.Dispose()
}

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO3_STUDIO_PLACE_OUTSIDE_ROOT"
$output = Assert-FoodChainDescendant -Root $root -Path $OutputPath -FailureName "TODO3_STUDIO_EVIDENCE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO3_STUDIO_PLACE_MISSING: $placePath" }
New-Item -ItemType Directory -Path (Split-Path -Parent $output) -Force | Out-Null

$baselinePids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
$taskOwnedPids = @()
$session = $null
$studioProcess = $null
$testResult = $null
$studioId = $null
$registrationAttempts = [System.Collections.Generic.List[object]]::new()
$cleanup = [ordered]@{ requested = @(); remaining = @(); forced = @() }
$status = "FAIL"
$failure = $null

try {
    $session = Start-McpSession
    $studioExecutable = Get-FoodChainStudioExecutable
    $studioProcess = Start-Process -FilePath $studioExecutable -ArgumentList @("--task", "EditFile", "--localPlaceFile", $placePath) -WindowStyle Hidden -PassThru

    $deadline = [DateTimeOffset]::UtcNow.AddSeconds($RegistrationTimeoutSeconds)
    do {
        Start-Sleep -Milliseconds 750
        $currentPids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
        $taskOwnedPids = @($currentPids | Where-Object { $_ -notin $baselinePids })
        $list = Invoke-McpSession -Session $session -Operation "ListStudios" -TimeoutSeconds 30
        $parsed = Convert-EmbeddedJson -Value $list.payload.parsed
        $studios = @($parsed.studios)
        $matches = @($studios | Where-Object { $_.name -ceq [IO.Path]::GetFileName($placePath) })
        $registrationAttempts.Add([ordered]@{
            at = [DateTimeOffset]::Now.ToString("o")
            taskOwnedPids = $taskOwnedPids
            studioCount = $studios.Count
            exactNameCount = $matches.Count
        })
        if ($matches.Count -eq 1) {
            $studioId = [string]$matches[0].id
            break
        }
    } while ([DateTimeOffset]::UtcNow -lt $deadline)
    if (-not $studioId) { throw "TODO3_STUDIO_REGISTRATION_TIMEOUT" }

    $testArgument = 'todo3:{0}:{1}:{2}:{3}' -f $Suite, $Mode, $Seed, $TestName
    $code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(1, "$testArgument")
return HttpService:JSONEncode(result)
"@
    $run = Invoke-McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code $code -TimeoutSeconds $TestTimeoutSeconds
    if ($run.payload.isError) { throw "TODO3_STUDIO_TOOL_ERROR: $($run.payload.text)" }
    $testResult = Convert-EmbeddedJson -Value $run.payload.parsed
    $status = if ($testResult.status -ceq $ExpectedTestStatus) { "PASS" } else { "FAIL" }
    if ($status -cne "PASS") { $failure = "TODO3_TEST_STATUS_MISMATCH: expected=$ExpectedTestStatus actual=$($testResult.status)" }
} catch {
    $failure = $_.Exception.Message
} finally {
    Stop-McpSession -Session $session
    $cleanup.requested = @($taskOwnedPids)
    foreach ($processId in $taskOwnedPids) {
        $owned = Get-Process -Id $processId -ErrorAction SilentlyContinue
        if ($owned) { try { $owned.CloseMainWindow() | Out-Null } catch {} }
    }
    Start-Sleep -Seconds 3
    foreach ($processId in $taskOwnedPids) {
        if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {
            Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
            $cleanup.forced += $processId
        }
    }
    Start-Sleep -Seconds 1
    $cleanup.remaining = @($taskOwnedPids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
}

$result = [ordered]@{
    schemaVersion = 1
    status = $status
    expectedTestStatus = $ExpectedTestStatus
    failure = $failure
    root = $root
    place = $placePath
    placeSha256 = Get-FoodChainSha256 -Path $placePath
    suite = $Suite
    mode = $Mode
    seed = $Seed
    testName = $TestName
    studioId = $studioId
    startProcessId = if ($studioProcess) { $studioProcess.Id } else { $null }
    baselinePids = $baselinePids
    taskOwnedPids = $taskOwnedPids
    registrationAttempts = @($registrationAttempts)
    testResult = $testResult
    cleanup = $cleanup
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson -Value $result -Path $output -Depth 60
$result | ConvertTo-Json -Depth 60
if ($result.status -cne "PASS" -or @($cleanup.remaining).Count -ne 0) { exit 1 }
