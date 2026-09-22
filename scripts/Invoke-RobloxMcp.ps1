[CmdletBinding()]
param(
    [ValidateSet("ListTools", "ListStudios", "RunCode", "StopPlay", "ScreenCapture", "Session")][string]$Operation = "ListTools",
    [string]$StudioId,
    [string]$Code,
    [string]$CaptureId,
    [double[]]$CameraPosition,
    [double[]]$LookAtPosition,
    [ValidateSet("Edit", "Client", "Server")][string]$DataModelType = "Edit",
    [ValidateRange(5, 300)][int]$TimeoutSeconds = 30,
    [switch]$AllowDirectExecutable
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Bootstrap.Common.ps1")

function Read-McpResponse {
    param(
        [Parameter(Mandatory)][Diagnostics.Process]$Process,
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][int]$TimeoutSeconds
    )
    $deadline = [DateTimeOffset]::UtcNow.AddSeconds($TimeoutSeconds)
    while ([DateTimeOffset]::UtcNow -lt $deadline) {
        $remaining = [Math]::Max(1, [int][Math]::Ceiling(($deadline - [DateTimeOffset]::UtcNow).TotalMilliseconds))
        $readTask = $Process.StandardOutput.ReadLineAsync()
        if (-not $readTask.Wait($remaining)) {
            throw "ROBLOX_MCP_RESPONSE_TIMEOUT: request=$Id timeoutSeconds=$TimeoutSeconds"
        }
        $line = $readTask.Result
        if ($null -eq $line) {
            throw "ROBLOX_MCP_STREAM_CLOSED: request=$Id"
        }
        try { $message = $line | ConvertFrom-Json -Depth 30 } catch { continue }
        if ($message.PSObject.Properties.Name -contains "id" -and [int]$message.id -eq $Id) {
            if ($message.PSObject.Properties.Name -contains "error") {
                throw "ROBLOX_MCP_ERROR: request=$Id error=$($message.error | ConvertTo-Json -Compress -Depth 10)"
            }
            return $message.result
        }
    }
    throw "ROBLOX_MCP_RESPONSE_TIMEOUT: request=$Id timeoutSeconds=$TimeoutSeconds"
}

function Send-McpRequest {
    param(
        [Parameter(Mandatory)][Diagnostics.Process]$Process,
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][string]$Method,
        [Parameter(Mandatory)]$Params,
        [Parameter(Mandatory)][int]$TimeoutSeconds
    )
    $request = [ordered]@{ jsonrpc = "2.0"; id = $Id; method = $Method; params = $Params }
    $Process.StandardInput.WriteLine(($request | ConvertTo-Json -Compress -Depth 30))
    $Process.StandardInput.Flush()
    return Read-McpResponse -Process $Process -Id $Id -TimeoutSeconds $TimeoutSeconds
}

function Get-Tool {
    param([Parameter(Mandatory)]$Tools, [Parameter(Mandatory)][string]$Name)
    $matches = @($Tools | Where-Object { $_.name -ceq $Name })
    if ($matches.Count -ne 1) { throw "ROBLOX_MCP_TOOL_MISSING: expected exactly one '$Name', found $($matches.Count)" }
    return $matches[0]
}

function Get-PreferredTool {
    param(
        [Parameter(Mandatory)]$Tools,
        [Parameter(Mandatory)][string[]]$Names
    )
    foreach ($name in $Names) {
        $matches = @($Tools | Where-Object { $_.name -ceq $name })
        if ($matches.Count -eq 1) { return $matches[0] }
        if ($matches.Count -gt 1) {
            throw "ROBLOX_MCP_TOOL_AMBIGUOUS: expected at most one '$name', found $($matches.Count)"
        }
    }
    throw "ROBLOX_MCP_TOOL_MISSING: expected one of '$($Names -join ', ')'"
}

function Get-ToolProperty {
    param(
        [Parameter(Mandatory)]$Tool,
        [Parameter(Mandatory)][string[]]$Candidates
    )
    $properties = @($Tool.inputSchema.properties.PSObject.Properties.Name)
    foreach ($candidate in $Candidates) {
        if ($candidate -in $properties) { return $candidate }
    }
    throw "ROBLOX_MCP_SCHEMA_MISMATCH: tool=$($Tool.name) properties=$($properties -join ',')"
}

function Convert-McpToolPayload {
    param([Parameter(Mandatory)]$ToolResult)
    $texts = @($ToolResult.content | Where-Object { $_.type -ceq "text" } | ForEach-Object { $_.text })
    $text = ($texts -join [Environment]::NewLine).Trim()
    $parsed = $null
    $isError = $false
    if ($ToolResult.PSObject.Properties.Name -contains "isError") {
        $isError = [bool]$ToolResult.isError
    }
    if ($text) {
        try { $parsed = $text | ConvertFrom-Json -Depth 50 } catch { $parsed = $text }
    }
    return [ordered]@{ isError = $isError; text = $text; parsed = $parsed; raw = $ToolResult }
}

function Invoke-McpOperation {
    param(
        [Parameter(Mandatory)][Diagnostics.Process]$Process,
        [Parameter(Mandatory)]$Tools,
        [Parameter(Mandatory)][ValidateSet("ListTools", "ListStudios", "RunCode", "StopPlay", "ScreenCapture")][string]$Operation,
        [string]$StudioId,
        [string]$Code,
        [string]$CaptureId,
        [double[]]$CameraPosition,
        [double[]]$LookAtPosition,
        [Parameter(Mandatory)][ValidateSet("Edit", "Client", "Server")][string]$DataModelType,
        [Parameter(Mandatory)][ref]$NextRequestId,
        [Parameter(Mandatory)][ValidateRange(5, 600)][int]$TimeoutSeconds
    )
    if ($Operation -ceq "ListTools") {
        return $Tools
    }
    if ($Operation -ceq "ListStudios") {
        $requestId = $NextRequestId.Value
        $NextRequestId.Value++
        $toolResult = Send-McpRequest -Process $Process -Id $requestId -Method "tools/call" -Params ([ordered]@{
            name = "list_roblox_studios"
            arguments = [ordered]@{}
        }) -TimeoutSeconds $TimeoutSeconds
        return Convert-McpToolPayload -ToolResult $toolResult
    }

    if (-not $StudioId) { throw "ROBLOX_MCP_STUDIO_ID_REQUIRED: operation=$Operation" }

    if ($Operation -ceq "StopPlay") {
        $stopTool = Get-Tool -Tools $Tools -Name "start_stop_play"
        $studioProperty = Get-ToolProperty -Tool $stopTool -Candidates @("studio_id", "studioId", "id")
        $stopArguments = [ordered]@{ is_start = $false }
        $stopArguments[$studioProperty] = $StudioId
        $stopRequestId = $NextRequestId.Value
        $NextRequestId.Value++
        $stopResult = Send-McpRequest -Process $Process -Id $stopRequestId -Method "tools/call" -Params ([ordered]@{
            name = $stopTool.name
            arguments = $stopArguments
        }) -TimeoutSeconds $TimeoutSeconds
        return Convert-McpToolPayload -ToolResult $stopResult
    }

    if ($Operation -ceq "ScreenCapture") {
        if (-not $CaptureId) { throw "ROBLOX_MCP_CAPTURE_ID_REQUIRED" }
        if (@($CameraPosition).Count -ne 3 -or @($LookAtPosition).Count -ne 3) {
            throw "ROBLOX_MCP_CAPTURE_CAMERA_INVALID: camera and look-at positions require three numbers"
        }
        $captureTool = Get-Tool -Tools $Tools -Name "screen_capture"
        $studioProperty = Get-ToolProperty -Tool $captureTool -Candidates @("studio_id", "studioId", "id")
        $captureArguments = [ordered]@{
            capture_id = $CaptureId
            camera_position = @($CameraPosition)
            look_at_position = @($LookAtPosition)
        }
        $captureArguments[$studioProperty] = $StudioId
        $captureRequestId = $NextRequestId.Value
        $NextRequestId.Value++
        $captureResult = Send-McpRequest -Process $Process -Id $captureRequestId -Method "tools/call" -Params ([ordered]@{
            name = $captureTool.name
            arguments = $captureArguments
        }) -TimeoutSeconds $TimeoutSeconds
        return Convert-McpToolPayload -ToolResult $captureResult
    }

    if (-not $Code) { throw "ROBLOX_MCP_CODE_REQUIRED: -Code is required for RunCode" }

    $runTool = Get-PreferredTool -Tools $Tools -Names @("execute_luau", "run_code")
    $codeProperty = Get-ToolProperty -Tool $runTool -Candidates @("command", "code", "script")
    $studioProperty = Get-ToolProperty -Tool $runTool -Candidates @("studio_id", "studioId", "id")
    $codeArguments = [ordered]@{}
    $codeArguments[$codeProperty] = $Code
    $codeArguments[$studioProperty] = $StudioId
    $runProperties = @($runTool.inputSchema.properties.PSObject.Properties.Name)
    if ("datamodel_type" -in $runProperties) {
        $codeArguments["datamodel_type"] = $DataModelType
    }
    $runRequestId = $NextRequestId.Value
    $NextRequestId.Value++
    $runResult = Send-McpRequest -Process $Process -Id $runRequestId -Method "tools/call" -Params ([ordered]@{
        name = $runTool.name
        arguments = $codeArguments
    }) -TimeoutSeconds $TimeoutSeconds
    return Convert-McpToolPayload -ToolResult $runResult
}

function New-McpEnvelope {
    param(
        [Parameter(Mandatory)][string]$Operation,
        [Parameter(Mandatory)]$Payload,
        [Parameter(Mandatory)]$InitializeResult,
        [Parameter(Mandatory)][string]$Launcher,
        [Parameter(Mandatory)][int]$ProxyProcessId,
        [object]$SessionRequestId
    )
    return [ordered]@{
        schemaVersion = 1
        status = "PASS"
        operation = $Operation
        sessionRequestId = $SessionRequestId
        launcher = $Launcher
        proxyProcessId = $ProxyProcessId
        serverInfo = $InitializeResult.serverInfo
        protocolVersion = $InitializeResult.protocolVersion
        payload = $Payload
    }
}

$root = Get-FoodChainRoot
$realLocalAppData = [Environment]::GetEnvironmentVariable("LOCALAPPDATA", "Process")
$mcpBatch = if ($IsWindows -and $realLocalAppData) { Join-Path $realLocalAppData "Roblox\mcp.bat" } else { $null }
$directMcpName = if ($IsWindows) { "StudioMCP.exe" } else { "StudioMCP" }
$directMcp = Join-Path (Split-Path -Parent (Get-FoodChainStudioExecutable)) $directMcpName
$mcpOverride = [Environment]::GetEnvironmentVariable("ROBLOX_MCP_PATH", "Process")
if ($mcpOverride) {
    $mcpOverride = [IO.Path]::GetFullPath($mcpOverride)
    if (-not (Test-Path -LiteralPath $mcpOverride -PathType Leaf)) {
        throw "ROBLOX_MCP_PATH_INVALID: $mcpOverride"
    }
}
$psi = [Diagnostics.ProcessStartInfo]::new()
if ($mcpOverride) {
    $psi.FileName = $mcpOverride
    $launcher = $mcpOverride
} elseif (($AllowDirectExecutable -or -not $IsWindows) -and (Test-Path -LiteralPath $directMcp -PathType Leaf)) {
    $psi.FileName = $directMcp
    $launcher = $directMcp
} elseif ($mcpBatch -and (Test-Path -LiteralPath $mcpBatch -PathType Leaf)) {
    $psi.FileName = $env:ComSpec
    $psi.ArgumentList.Add("/d")
    $psi.ArgumentList.Add("/s")
    $psi.ArgumentList.Add("/c")
    $psi.ArgumentList.Add($mcpBatch)
    $launcher = $mcpBatch
} else {
    throw "ROBLOX_MCP_LAUNCHER_MISSING: expected direct=$directMcp batch=$mcpBatch; enable 'Studio as MCP server' in Roblox Studio"
}
$psi.UseShellExecute = $false
$psi.RedirectStandardInput = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.CreateNoWindow = $true
$process = [Diagnostics.Process]::new()
$process.StartInfo = $psi
$started = $process.Start()
if (-not $started) { throw "ROBLOX_MCP_START_FAILED: $launcher" }
$stderrTask = $process.StandardError.ReadToEndAsync()

try {
    $initialize = Send-McpRequest -Process $process -Id 1 -Method "initialize" -Params ([ordered]@{
        protocolVersion = "2025-06-18"
        capabilities = [ordered]@{}
        clientInfo = [ordered]@{ name = "food-chain-bootstrap"; version = "1.0.0" }
    }) -TimeoutSeconds $TimeoutSeconds
    $initialized = [ordered]@{ jsonrpc = "2.0"; method = "notifications/initialized"; params = [ordered]@{} }
    $process.StandardInput.WriteLine(($initialized | ConvertTo-Json -Compress -Depth 10))
    $process.StandardInput.Flush()

    $tools = @()
    $nextRequestId = 2
    if ($Operation -notin @("ListStudios", "Session")) {
        $toolList = Send-McpRequest -Process $process -Id $nextRequestId -Method "tools/list" -Params ([ordered]@{}) -TimeoutSeconds $TimeoutSeconds
        $nextRequestId++
        $tools = @($toolList.tools)
        if ($tools.Count -eq 0) {
            throw "ROBLOX_MCP_TOOLS_LIST_UNAVAILABLE: tools/list returned no tools"
        }
    }
    if ($Operation -ceq "Session") {
        while ($null -ne ($line = [Console]::In.ReadLine())) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $sessionRequestId = $null
            $requestedOperation = "unknown"
            try {
                $command = $line | ConvertFrom-Json -Depth 30
                $commandProperties = @($command.PSObject.Properties.Name)
                if ("sessionRequestId" -in $commandProperties) { $sessionRequestId = $command.sessionRequestId }
                if ("operation" -notin $commandProperties) { throw "ROBLOX_MCP_SESSION_OPERATION_REQUIRED" }
                $requestedOperation = [string]$command.operation
                if ($requestedOperation -notin @("ListTools", "ListStudios", "RunCode", "StopPlay", "ScreenCapture")) {
                    throw "ROBLOX_MCP_SESSION_OPERATION_INVALID: $requestedOperation"
                }
                $requestedStudioId = if ("studioId" -in $commandProperties) { [string]$command.studioId } else { $null }
                $requestedCode = if ("code" -in $commandProperties) { [string]$command.code } else { $null }
                $requestedCaptureId = if ("captureId" -in $commandProperties) { [string]$command.captureId } else { $null }
                $requestedCameraPosition = if ("cameraPosition" -in $commandProperties) { [double[]]$command.cameraPosition } else { $null }
                $requestedLookAtPosition = if ("lookAtPosition" -in $commandProperties) { [double[]]$command.lookAtPosition } else { $null }
                $requestedDataModelType = if ("dataModelType" -in $commandProperties) { [string]$command.dataModelType } else { "Edit" }
                if ($requestedDataModelType -notin @("Edit", "Client", "Server")) {
                    throw "ROBLOX_MCP_SESSION_DATAMODEL_INVALID: $requestedDataModelType"
                }
                $requestedTimeout = if ("timeoutSeconds" -in $commandProperties) { [int]$command.timeoutSeconds } else { $TimeoutSeconds }
                if ($requestedTimeout -lt 5 -or $requestedTimeout -gt 600) {
                    throw "ROBLOX_MCP_SESSION_TIMEOUT_INVALID: $requestedTimeout"
                }
                if ($requestedOperation -notin @("ListStudios")) {
                    $toolList = Send-McpRequest -Process $process -Id $nextRequestId -Method "tools/list" -Params ([ordered]@{}) -TimeoutSeconds $requestedTimeout
                    $nextRequestId++
                    $tools = @($toolList.tools)
                    if ($tools.Count -eq 0) {
                        throw "ROBLOX_MCP_TOOLS_LIST_UNAVAILABLE: tools/list returned no tools"
                    }
                }
                $payload = Invoke-McpOperation -Process $process -Tools $tools -Operation $requestedOperation `
                    -StudioId $requestedStudioId -Code $requestedCode -NextRequestId ([ref]$nextRequestId) `
                    -CaptureId $requestedCaptureId -CameraPosition $requestedCameraPosition `
                    -LookAtPosition $requestedLookAtPosition -DataModelType $requestedDataModelType `
                    -TimeoutSeconds $requestedTimeout
                if ($payload -is [Collections.IDictionary] -and $payload.Contains("isError") -and [bool]$payload.isError) {
                    throw "ROBLOX_MCP_TOOL_ERROR:${requestedOperation}:$($payload.text)"
                }
                $envelope = New-McpEnvelope -Operation $requestedOperation -Payload $payload `
                    -InitializeResult $initialize -Launcher $launcher -ProxyProcessId $process.Id `
                    -SessionRequestId $sessionRequestId
                [Console]::Out.WriteLine(($envelope | ConvertTo-Json -Compress -Depth 50))
                [Console]::Out.Flush()
            } catch {
                $failure = [ordered]@{
                    schemaVersion = 1
                    status = "FAIL"
                    operation = $requestedOperation
                    sessionRequestId = $sessionRequestId
                    error = $_.Exception.Message
                }
                [Console]::Out.WriteLine(($failure | ConvertTo-Json -Compress -Depth 20))
                [Console]::Out.Flush()
            }
        }
    } else {
        $payload = Invoke-McpOperation -Process $process -Tools $tools -Operation $Operation `
            -StudioId $StudioId -Code $Code -NextRequestId ([ref]$nextRequestId) `
            -CaptureId $CaptureId -CameraPosition $CameraPosition -LookAtPosition $LookAtPosition `
            -DataModelType $DataModelType -TimeoutSeconds $TimeoutSeconds
        if ($payload -is [Collections.IDictionary] -and $payload.Contains("isError") -and [bool]$payload.isError) {
            throw "ROBLOX_MCP_TOOL_ERROR:${Operation}:$($payload.text)"
        }
        New-McpEnvelope -Operation $Operation -Payload $payload -InitializeResult $initialize `
            -Launcher $launcher -ProxyProcessId $process.Id | ConvertTo-Json -Depth 50
    }
} finally {
    try { $process.StandardInput.Close() } catch {}
    if (-not $process.WaitForExit(2000)) {
        $process.Kill($true)
        $process.WaitForExit(2000) | Out-Null
    }
    $stderr = ""
    try { $stderr = $stderrTask.Result } catch {}
    if ($process.ExitCode -ne 0 -and $stderr) {
        [Console]::Error.WriteLine($stderr.Trim())
    }
    $process.Dispose()
}
