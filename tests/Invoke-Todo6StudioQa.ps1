[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Place,
    [ValidateSet("input", "all")][string]$Suite = "input",
    [ValidateSet("happy", "failure", "all")][string]$Mode = "all",
    [int]$Seed = 7302026,
    [string]$TestName,
    [Parameter(Mandatory)][string]$OutputPath,
    [ValidateRange(15, 180)][int]$RegistrationTimeoutSeconds = 75,
    [ValidateRange(15, 120)][int]$TestTimeoutSeconds = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

function Convert-Todo6EmbeddedJson {
    param([Parameter(Mandatory)]$Value)
    if ($Value -isnot [string]) { return $Value }
    $text = $Value.Trim()
    try { return $text | ConvertFrom-Json -Depth 80 } catch {}
    for ($start = 0; $start -lt $text.Length; $start++) {
        if ($text[$start] -ne '{' -and $text[$start] -ne '[') { continue }
        for ($end = $text.Length; $end -gt $start; $end--) {
            try { return $text.Substring($start, $end - $start) | ConvertFrom-Json -Depth 80 } catch {}
        }
    }
    throw "TODO6_STUDIO_JSON_MISSING: $text"
}

function Start-Todo6McpSession {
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
    if (-not $process.Start()) { throw "TODO6_MCP_SESSION_START_FAILED" }
    return [ordered]@{
        process = $process
        stderrTask = $process.StandardError.ReadToEndAsync()
        nextRequestId = 0
    }
}

function Invoke-Todo6McpSession {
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
        throw "TODO6_MCP_SESSION_TIMEOUT: operation=$Operation"
    }
    $line = $readTask.Result
    if ($null -eq $line) { throw "TODO6_MCP_SESSION_CLOSED: operation=$Operation" }
    $response = $line | ConvertFrom-Json -Depth 80
    if ($response.sessionRequestId -ne $requestId) {
        throw "TODO6_MCP_SESSION_MISMATCH: expected=$requestId actual=$($response.sessionRequestId)"
    }
    if ($response.status -cne "PASS") {
        throw "TODO6_MCP_SESSION_FAILURE: operation=$Operation error=$($response.error)"
    }
    return $response
}

function Stop-Todo6McpSession {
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
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO6_STUDIO_PLACE_OUTSIDE_ROOT"
$output = Assert-FoodChainDescendant -Root $root -Path $OutputPath -FailureName "TODO6_STUDIO_EVIDENCE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) {
    throw "TODO6_STUDIO_PLACE_MISSING: $placePath"
}
New-Item -ItemType Directory -Path (Split-Path -Parent $output) -Force | Out-Null

$baselinePids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
$session = $null
$studioProcess = $null
$studioId = $null
$testResult = $null
$ownedPids = @()
$registration = [System.Collections.Generic.List[object]]::new()
$cleanup = [ordered]@{ requested = @(); forced = @(); remaining = @() }
$failure = $null

try {
    $studioProcess = Start-Process -FilePath (Get-FoodChainStudioExecutable) `
        -ArgumentList @("--task", "EditFile", "--localPlaceFile", $placePath) `
        -PassThru
    Start-Sleep -Seconds 2
    if ($studioProcess.HasExited) {
        throw "TODO6_STUDIO_PROCESS_EXITED: exit=$($studioProcess.ExitCode)"
    }
    $session = Start-Todo6McpSession
    $currentPids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    $ownedPids = @($currentPids | Where-Object { $_ -notin $baselinePids })
    $deadline = [DateTimeOffset]::UtcNow.AddSeconds($RegistrationTimeoutSeconds)
    do {
        Start-Sleep -Milliseconds 750
        $currentPids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
        $ownedPids = @($currentPids | Where-Object { $_ -notin $baselinePids })
        $list = Invoke-Todo6McpSession -Session $session -Operation "ListStudios" -TimeoutSeconds 30
        $parsed = Convert-Todo6EmbeddedJson -Value $list.payload.parsed
        $matches = @($parsed.studios | Where-Object { $_.name -ceq [IO.Path]::GetFileName($placePath) })
        $registration.Add([ordered]@{
            at = [DateTimeOffset]::Now.ToString("o")
            ownedPids = $ownedPids
            exactNameCount = $matches.Count
        })
        if ($matches.Count -eq 1) { $studioId = [string]$matches[0].id; break }
    } while ([DateTimeOffset]::UtcNow -lt $deadline)
    if (-not $studioId) { throw "TODO6_STUDIO_REGISTRATION_TIMEOUT" }

    $testArgument = 'todo6:{0}:{1}:{2}:{3}' -f $Suite, $Mode, $Seed, $TestName
    $code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(1, "$testArgument")
return HttpService:JSONEncode(result)
"@
    $run = Invoke-Todo6McpSession -Session $session -Operation "RunCode" -StudioId $studioId `
        -Code $code -TimeoutSeconds $TestTimeoutSeconds
    if ($run.payload.isError) { throw "TODO6_STUDIO_TOOL_ERROR: $($run.payload.text)" }
    $testResult = Convert-Todo6EmbeddedJson -Value $run.payload.parsed
    if ($testResult.status -cne "FOOD_CHAIN_TESTS_OK") {
        throw "TODO6_TEST_STATUS_MISMATCH: expected=FOOD_CHAIN_TESTS_OK actual=$($testResult.status)"
    }
} catch {
    $failure = $_.Exception.Message
} finally {
    Stop-Todo6McpSession -Session $session
    $cleanup.requested = @($ownedPids)
    foreach ($processId in $ownedPids) {
        $owned = Get-Process -Id $processId -ErrorAction SilentlyContinue
        if ($owned) { try { $owned.CloseMainWindow() | Out-Null } catch {} }
    }
    Start-Sleep -Seconds 3
    foreach ($processId in $ownedPids) {
        if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {
            Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
            $cleanup.forced += $processId
        }
    }
    Start-Sleep -Seconds 1
    $cleanup.remaining = @($ownedPids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($null -eq $failure -and @($cleanup.remaining).Count -eq 0) { "PASS" } else { "FAIL" }
    failure = $failure
    root = $root
    place = $placePath
    placeSha256 = Get-FoodChainSha256 -Path $placePath
    invocation = [ordered]@{ suite = $Suite; mode = $Mode; seed = $Seed; testName = $TestName }
    studioId = $studioId
    baselinePids = $baselinePids
    ownedPids = $ownedPids
    registration = @($registration)
    testResult = $testResult
    cleanup = $cleanup
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson -Value $result -Path $output -Depth 100
$result | ConvertTo-Json -Depth 100
if ($result.status -cne "PASS") { exit 1 }
