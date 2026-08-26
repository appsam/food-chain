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

New-Item -ItemType Directory -Path $temporaryRoot | Out-Null
try {
    $stubSource = @'
#!/bin/bash
set -euo pipefail
while IFS= read -r line; do
    printf '%s\n' "$line" >> "$ROBLOX_MCP_STUB_LOG"
    case "$line" in
        *'"method":"initialize"'*)
            printf '%s\n' '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-06-18","capabilities":{"tools":{"listChanged":true}},"serverInfo":{"name":"RobloxStudioStub","version":"1.0.0"}}}'
            ;;
        *'"method":"notifications/initialized"'*)
            ;;
        *'"method":"tools/list"'*)
            if [[ "${ROBLOX_MCP_STUB_RUN_CODE:-0}" == "1" ]]; then
                printf '%s\n' '{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"execute_luau","inputSchema":{"type":"object","properties":{"command":{"type":"string"},"datamodel_type":{"type":"string"},"studio_id":{"type":"string"}},"required":["command","datamodel_type","studio_id"]}}]}}'
            else
                printf '%s\n' '{"jsonrpc":"2.0","id":2,"result":{"tools":[]}}'
            fi
            ;;
        *'"name":"list_roblox_studios"'*)
            if [[ "${ROBLOX_MCP_STUB_TOOL_ERROR:-0}" == "1" ]]; then
                printf '%s\n' '{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"stub tool failure"}],"isError":true}}'
            else
                printf '%s\n' '{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"{\"studios\":[]}"}],"isError":false}}'
            fi
            ;;
        *'"name":"execute_luau"'*)
            printf '%s\n' '{"jsonrpc":"2.0","id":3,"result":{"content":[{"type":"text","text":"FOOD_CHAIN_MCP_OK"}],"isError":false}}'
            ;;
        *)
            printf '%s\n' '{"jsonrpc":"2.0","id":999,"error":{"code":-32601,"message":"unexpected request"}}'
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
