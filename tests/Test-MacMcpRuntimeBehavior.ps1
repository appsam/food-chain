[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($IsWindows) {
    throw "MAC_MCP_BEHAVIOR_MACOS_REQUIRED"
}

$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$wrapper = Join-Path $root "scripts/Invoke-RobloxMcp.ps1"
$pwsh = Join-Path $PSHOME "pwsh"
$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ("food-chain-mcp-contract-" + [Guid]::NewGuid().ToString("N"))
$stub = Join-Path $temporaryRoot "StudioMCP"
$requestLog = Join-Path $temporaryRoot "requests.jsonl"

function Start-McpSession {
    param([Parameter(Mandatory)][string]$Pwsh, [Parameter(Mandatory)][string]$Wrapper)
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $Pwsh
    $psi.ArgumentList.Add("-NoProfile")
    $psi.ArgumentList.Add("-File")
    $psi.ArgumentList.Add($Wrapper)
    $psi.ArgumentList.Add("-Operation")
    $psi.ArgumentList.Add("Session")
    $psi.ArgumentList.Add("-TimeoutSeconds")
    $psi.ArgumentList.Add("5")
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $session = [Diagnostics.Process]::new()
    $session.StartInfo = $psi
    if (-not $session.Start()) { throw "MAC_MCP_SESSION_START_FAILED" }
    return $session
}

function Send-McpSessionCommand {
    param([Parameter(Mandatory)][Diagnostics.Process]$Session, [Parameter(Mandatory)]$Command)
    $Session.StandardInput.WriteLine(($Command | ConvertTo-Json -Compress -Depth 20))
    $Session.StandardInput.Flush()
    $readTask = $Session.StandardOutput.ReadLineAsync()
    if (-not $readTask.Wait(10000)) { throw "MAC_MCP_SESSION_RESPONSE_TIMEOUT" }
    if ($null -eq $readTask.Result) { throw "MAC_MCP_SESSION_STREAM_CLOSED" }
    return $readTask.Result | ConvertFrom-Json -Depth 50
}

function Stop-McpSession {
    param([Parameter(Mandatory)][Diagnostics.Process]$Session)
    try { $Session.StandardInput.Close() } catch {}
    if (-not $Session.WaitForExit(2000)) {
        $Session.Kill($true)
        $Session.WaitForExit(2000) | Out-Null
    }
    $Session.Dispose()
}

New-Item -ItemType Directory -Path $temporaryRoot | Out-Null
try {
    $stubSource = @'
#!/bin/bash
set -euo pipefail
next_response_id=1
while IFS= read -r line; do
    printf '%s\n' "$line" >> "$ROBLOX_MCP_STUB_LOG"
    if [[ "${ROBLOX_MCP_STUB_HANG:-0}" == "1" && "$line" == *'"name":"execute_luau"'* ]]; then
        sleep 6
        continue
    fi
    case "$line" in
        *'"method":"initialize"'*)
            printf '{"jsonrpc":"2.0","id":%s,"result":{"protocolVersion":"2025-06-18","capabilities":{"tools":{"listChanged":true}},"serverInfo":{"name":"RobloxStudioStub","version":"1.0.0"}}}\n' "$next_response_id"
            next_response_id=$((next_response_id + 1))
            ;;
        *'"method":"notifications/initialized"'*)
            ;;
        *'"method":"tools/list"'*)
            if [[ "${ROBLOX_MCP_STUB_RUN_CODE:-0}" == "1" ]]; then
                printf '{"jsonrpc":"2.0","id":%s,"result":{"tools":[{"name":"execute_luau","inputSchema":{"type":"object","properties":{"command":{"type":"string"},"datamodel_type":{"type":"string"},"studio_id":{"type":"string"}},"required":["command","datamodel_type","studio_id"]}},{"name":"start_stop_play","inputSchema":{"type":"object","properties":{"is_start":{"type":"boolean"},"studio_id":{"type":"string"}},"required":["is_start","studio_id"]}}]}}\n' "$next_response_id"
            else
                printf '{"jsonrpc":"2.0","id":%s,"result":{"tools":[]}}\n' "$next_response_id"
            fi
            next_response_id=$((next_response_id + 1))
            ;;
        *'"name":"list_roblox_studios"'*)
            if [[ "${ROBLOX_MCP_STUB_TOOL_ERROR:-0}" == "1" ]]; then
                printf '{"jsonrpc":"2.0","id":%s,"result":{"content":[{"type":"text","text":"stub tool failure"}],"isError":true}}\n' "$next_response_id"
            else
                printf '%s%s%s\n' '{"jsonrpc":"2.0","id":' "$next_response_id" ',"result":{"content":[{"type":"text","text":"{\"studios\":[]}"}],"isError":false}}'
            fi
            next_response_id=$((next_response_id + 1))
            ;;
        *'"name":"execute_luau"'*)
            sentinel="FOOD_CHAIN_MCP_OK"
            if [[ "$line" == *"FOOD_CHAIN_SESSION_300_OK"* ]]; then sentinel="FOOD_CHAIN_SESSION_300_OK"; fi
            if [[ "$line" == *"FOOD_CHAIN_SESSION_CLIENT_OK"* ]]; then sentinel="FOOD_CHAIN_SESSION_CLIENT_OK"; fi
            if [[ "$line" == *"FOOD_CHAIN_SESSION_600_OK"* ]]; then sentinel="FOOD_CHAIN_SESSION_600_OK"; fi
            if [[ "$line" == *"FOOD_CHAIN_SESSION_AFTER_INVALID_OK"* ]]; then sentinel="FOOD_CHAIN_SESSION_AFTER_INVALID_OK"; fi
            printf '{"jsonrpc":"2.0","id":%s,"result":{"content":[{"type":"text","text":"%s"}],"isError":false}}\n' "$next_response_id" "$sentinel"
            next_response_id=$((next_response_id + 1))
            ;;
        *'"name":"start_stop_play"'*)
            printf '{"jsonrpc":"2.0","id":%s,"result":{"content":[{"type":"text","text":"Game Stopped"}],"isError":false}}\n' "$next_response_id"
            next_response_id=$((next_response_id + 1))
            ;;
        *)
            printf '{"jsonrpc":"2.0","id":%s,"error":{"code":-32601,"message":"unexpected request"}}\n' "$next_response_id"
            next_response_id=$((next_response_id + 1))
            ;;
    esac
done
'@
    [IO.File]::WriteAllText($stub, $stubSource, [Text.UTF8Encoding]::new($false))
    & /bin/chmod +x $stub
    if ($LASTEXITCODE -ne 0) { throw "MAC_MCP_STUB_CHMOD_FAILED: $LASTEXITCODE" }

    $originalMcpPath = [Environment]::GetEnvironmentVariable("ROBLOX_MCP_PATH", "Process")
    $originalStubLog = [Environment]::GetEnvironmentVariable("ROBLOX_MCP_STUB_LOG", "Process")
    $originalStubToolError = [Environment]::GetEnvironmentVariable("ROBLOX_MCP_STUB_TOOL_ERROR", "Process")
    $originalStubRunCode = [Environment]::GetEnvironmentVariable("ROBLOX_MCP_STUB_RUN_CODE", "Process")
    $originalStubHang = [Environment]::GetEnvironmentVariable("ROBLOX_MCP_STUB_HANG", "Process")
    try {
        $env:ROBLOX_MCP_PATH = $stub
        $env:ROBLOX_MCP_STUB_LOG = $requestLog
        $listOutput = (& $pwsh -NoProfile -File $wrapper -Operation ListStudios -TimeoutSeconds 5 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "MAC_MCP_LIST_STUDIOS_EXIT: $LASTEXITCODE output=$listOutput" }
        $listEnvelope = $listOutput | ConvertFrom-Json -Depth 50
        if ($listEnvelope.status -cne "PASS") { throw "MAC_MCP_LIST_STUDIOS_STATUS: $($listEnvelope.status)" }
        if ($listEnvelope.protocolVersion -cne "2025-06-18") { throw "MAC_MCP_PROTOCOL_MISMATCH: $($listEnvelope.protocolVersion)" }
        if ($listEnvelope.launcher -cne $stub) { throw "MAC_MCP_OVERRIDE_IGNORED: $($listEnvelope.launcher)" }
        if ($listEnvelope.payload.isError -or @($listEnvelope.payload.parsed.studios).Count -ne 0) {
            throw "MAC_MCP_EMPTY_STUDIOS_DIAGNOSTIC_INVALID: $listOutput"
        }
        $listRequests = @(Get-Content -LiteralPath $requestLog)
        if (@($listRequests | Where-Object { $_ -like '*"method":"tools/list"*' }).Count -ne 0) {
            throw "MAC_MCP_LIST_STUDIOS_CALLED_DYNAMIC_LIST"
        }
        if (@($listRequests | Where-Object { $_ -like '*"name":"list_roblox_studios"*' }).Count -ne 1) {
            throw "MAC_MCP_LIST_STUDIOS_CONTROL_CALL_COUNT_INVALID"
        }

        $env:ROBLOX_MCP_STUB_TOOL_ERROR = "1"
        $errorOutput = (& $pwsh -NoProfile -File $wrapper -Operation ListStudios -TimeoutSeconds 5 2>&1 | Out-String)
        if ($LASTEXITCODE -eq 0) { throw "MAC_MCP_TOOL_ERROR_EXIT_ZERO: $errorOutput" }
        if (-not $errorOutput.Contains("ROBLOX_MCP_TOOL_ERROR:ListStudios", [StringComparison]::Ordinal)) {
            throw "MAC_MCP_TOOL_ERROR_NOT_NAMED: $errorOutput"
        }
        $env:ROBLOX_MCP_STUB_TOOL_ERROR = $null

        [IO.File]::WriteAllText($requestLog, "", [Text.UTF8Encoding]::new($false))
        $env:ROBLOX_MCP_STUB_RUN_CODE = "1"
        $runOutput = (& $pwsh -NoProfile -File $wrapper -Operation RunCode -StudioId "current-studio" `
            -Code 'return "FOOD_CHAIN_MCP_OK"' -TimeoutSeconds 5 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "MAC_MCP_RUN_CODE_EXIT: $LASTEXITCODE output=$runOutput" }
        $runEnvelope = $runOutput | ConvertFrom-Json -Depth 50
        if ($runEnvelope.payload.text -cne "FOOD_CHAIN_MCP_OK") {
            throw "MAC_MCP_RUN_CODE_SENTINEL_MISSING: $runOutput"
        }
        $runRequests = @(Get-Content -LiteralPath $requestLog)
        if (@($runRequests | Where-Object { $_ -like '*"name":"execute_luau"*' -and $_ -like '*"studio_id":"current-studio"*' }).Count -ne 1) {
            throw "MAC_MCP_RUN_CODE_STUDIO_ID_NOT_ROUTED"
        }
        if (@($runRequests | Where-Object { $_ -like '*"name":"set_active_studio"*' }).Count -ne 0) {
            throw "MAC_MCP_OBSOLETE_SET_ACTIVE_CALLED"
        }

        [IO.File]::WriteAllText($requestLog, "", [Text.UTF8Encoding]::new($false))
        $clientOutput = (& $pwsh -NoProfile -File $wrapper -Operation RunCode -StudioId "current-studio" `
            -DataModelType Client -Code 'return "FOOD_CHAIN_MCP_OK"' -TimeoutSeconds 5 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "MAC_MCP_CLIENT_RUN_CODE_EXIT: $LASTEXITCODE output=$clientOutput" }
        $clientEnvelope = $clientOutput | ConvertFrom-Json -Depth 50
        $clientRequests = @(Get-Content -LiteralPath $requestLog)
        if ($clientEnvelope.payload.text -cne "FOOD_CHAIN_MCP_OK" -or
            @($clientRequests | Where-Object { $_ -like '*"name":"execute_luau"*' -and $_ -like '*"datamodel_type":"Client"*' }).Count -ne 1) {
            throw "MAC_MCP_CLIENT_DATAMODEL_NOT_ROUTED: $clientOutput"
        }

        [IO.File]::WriteAllText($requestLog, "", [Text.UTF8Encoding]::new($false))
        $stopOutput = (& $pwsh -NoProfile -File $wrapper -Operation StopPlay -StudioId "current-studio" -TimeoutSeconds 5 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "MAC_MCP_STOP_PLAY_EXIT: $LASTEXITCODE output=$stopOutput" }
        $stopEnvelope = $stopOutput | ConvertFrom-Json -Depth 50
        $stopRequests = @(Get-Content -LiteralPath $requestLog)
        if ($stopEnvelope.payload.text -cne "Game Stopped" -or
            @($stopRequests | Where-Object { $_ -like '*"name":"start_stop_play"*' -and $_ -like '*"is_start":false*' }).Count -ne 1) {
            throw "MAC_MCP_STOP_PLAY_NOT_ROUTED: $stopOutput"
        }

        $session = Start-McpSession -Pwsh $pwsh -Wrapper $wrapper
        try {
            $roundTrip300 = Send-McpSessionCommand -Session $session -Command ([ordered]@{
                sessionRequestId = "session-300"; operation = "RunCode"; studioId = "current-studio"
                code = 'return "FOOD_CHAIN_SESSION_300_OK"'; timeoutSeconds = 300
            })
            if ($roundTrip300.status -cne "PASS" -or $roundTrip300.payload.text -cne "FOOD_CHAIN_SESSION_300_OK") {
                throw "MAC_MCP_SESSION_300_REGRESSED: $($roundTrip300 | ConvertTo-Json -Compress -Depth 50)"
            }

            $roundTripClient = Send-McpSessionCommand -Session $session -Command ([ordered]@{
                sessionRequestId = "session-client"; operation = "RunCode"; studioId = "current-studio"
                dataModelType = "Client"; code = 'return "FOOD_CHAIN_SESSION_CLIENT_OK"'; timeoutSeconds = 5
            })
            $sessionClientRequests = @(Get-Content -LiteralPath $requestLog)
            if ($roundTripClient.status -cne "PASS" -or $roundTripClient.payload.text -cne "FOOD_CHAIN_SESSION_CLIENT_OK" -or
                @($sessionClientRequests | Where-Object { $_ -like '*FOOD_CHAIN_SESSION_CLIENT_OK*' -and $_ -like '*"datamodel_type":"Client"*' }).Count -ne 1) {
                throw "MAC_MCP_SESSION_CLIENT_DATAMODEL_NOT_ROUTED: $($roundTripClient | ConvertTo-Json -Compress -Depth 50)"
            }

            $roundTripStop = Send-McpSessionCommand -Session $session -Command ([ordered]@{
                sessionRequestId = "session-stop"; operation = "StopPlay"; studioId = "current-studio"; timeoutSeconds = 5
            })
            if ($roundTripStop.status -cne "PASS" -or $roundTripStop.payload.text -cne "Game Stopped") {
                throw "MAC_MCP_SESSION_STOP_PLAY_NOT_ROUTED: $($roundTripStop | ConvertTo-Json -Compress -Depth 50)"
            }

            $malformed = Send-McpSessionCommand -Session $session -Command ([ordered]@{
                sessionRequestId = "session-malformed"; operation = "RunCode"; timeoutSeconds = "not-a-number"
            })
            if ($malformed.status -cne "FAIL") { throw "MAC_MCP_SESSION_MALFORMED_ACCEPTED" }

            $belowBound = Send-McpSessionCommand -Session $session -Command ([ordered]@{
                sessionRequestId = "session-4"; operation = "RunCode"; timeoutSeconds = 4
            })
            if ($belowBound.status -cne "FAIL" -or $belowBound.error -cne "ROBLOX_MCP_SESSION_TIMEOUT_INVALID: 4") {
                throw "MAC_MCP_SESSION_LOWER_BOUND_WEAKENED: $($belowBound | ConvertTo-Json -Compress -Depth 50)"
            }

            $aboveBound = Send-McpSessionCommand -Session $session -Command ([ordered]@{
                sessionRequestId = "session-601"; operation = "RunCode"; timeoutSeconds = 601
            })
            if ($aboveBound.status -cne "FAIL" -or $aboveBound.error -cne "ROBLOX_MCP_SESSION_TIMEOUT_INVALID: 601") {
                throw "MAC_MCP_SESSION_UPPER_BOUND_WEAKENED: $($aboveBound | ConvertTo-Json -Compress -Depth 50)"
            }

            $roundTrip600 = Send-McpSessionCommand -Session $session -Command ([ordered]@{
                sessionRequestId = "session-600"; operation = "RunCode"; studioId = "current-studio"
                code = 'return "FOOD_CHAIN_SESSION_600_OK"'; timeoutSeconds = 600
            })
            if ($roundTrip600.status -cne "PASS" -or $roundTrip600.payload.text -cne "FOOD_CHAIN_SESSION_600_OK") {
                throw "MAC_MCP_SESSION_TIMEOUT_600_REJECTED: $($roundTrip600 | ConvertTo-Json -Compress -Depth 50)"
            }

            $afterInvalid = Send-McpSessionCommand -Session $session -Command ([ordered]@{
                sessionRequestId = "session-after-invalid"; operation = "RunCode"; studioId = "current-studio"
                code = 'return "FOOD_CHAIN_SESSION_AFTER_INVALID_OK"'; timeoutSeconds = 5
            })
            if ($afterInvalid.status -cne "PASS" -or $afterInvalid.payload.text -cne "FOOD_CHAIN_SESSION_AFTER_INVALID_OK") {
                throw "MAC_MCP_SESSION_DID_NOT_RECOVER: $($afterInvalid | ConvertTo-Json -Compress -Depth 50)"
            }
        } finally {
            Stop-McpSession -Session $session
        }

        $env:ROBLOX_MCP_STUB_HANG = "1"
        $hungSession = Start-McpSession -Pwsh $pwsh -Wrapper $wrapper
        try {
            $hungResponse = Send-McpSessionCommand -Session $hungSession -Command ([ordered]@{
                sessionRequestId = "session-hung"; operation = "RunCode"; studioId = "current-studio"
                code = 'return "FOOD_CHAIN_SESSION_HUNG"'; timeoutSeconds = 5
            })
            if ($hungResponse.status -cne "FAIL" -or -not $hungResponse.error.StartsWith("ROBLOX_MCP_RESPONSE_TIMEOUT:")) {
                throw "MAC_MCP_SESSION_HUNG_WATCHDOG_MISSING: $($hungResponse | ConvertTo-Json -Compress -Depth 50)"
            }
        } finally {
            Stop-McpSession -Session $hungSession
            $env:ROBLOX_MCP_STUB_HANG = $null
        }
        $env:ROBLOX_MCP_STUB_RUN_CODE = $null

        [IO.File]::WriteAllText($requestLog, "", [Text.UTF8Encoding]::new($false))
        $toolOutput = (& $pwsh -NoProfile -File $wrapper -Operation ListTools -TimeoutSeconds 5 2>&1 | Out-String)
        if ($LASTEXITCODE -eq 0) { throw "MAC_MCP_EMPTY_LISTTOOLS_UNEXPECTED_PASS: $toolOutput" }
        if (-not $toolOutput.Contains("ROBLOX_MCP_TOOLS_LIST_UNAVAILABLE", [StringComparison]::Ordinal)) {
            throw "MAC_MCP_NORMAL_VALIDATION_WEAKENED: $toolOutput"
        }
    } finally {
        [Environment]::SetEnvironmentVariable("ROBLOX_MCP_PATH", $originalMcpPath, "Process")
        [Environment]::SetEnvironmentVariable("ROBLOX_MCP_STUB_LOG", $originalStubLog, "Process")
        [Environment]::SetEnvironmentVariable("ROBLOX_MCP_STUB_TOOL_ERROR", $originalStubToolError, "Process")
        [Environment]::SetEnvironmentVariable("ROBLOX_MCP_STUB_RUN_CODE", $originalStubRunCode, "Process")
        [Environment]::SetEnvironmentVariable("ROBLOX_MCP_STUB_HANG", $originalStubHang, "Process")
    }

    [ordered]@{
        schemaVersion = 1
        status = "PASS"
        scenario = "empty dynamic tools with raw ListStudios diagnostic"
        protocolVersion = "2025-06-18"
        normalToolValidation = "ROBLOX_MCP_TOOLS_LIST_UNAVAILABLE"
    } | ConvertTo-Json -Compress
} finally {
    Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}
