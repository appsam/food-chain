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
            printf '%s\n' '{"jsonrpc":"2.0","id":2,"result":{"tools":[]}}'
            ;;
        *'"name":"list_roblox_studios"'*)
            printf '%s\n' '{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"{\"studios\":[]}"}],"isError":false}}'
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

        [IO.File]::WriteAllText($requestLog, "", [Text.UTF8Encoding]::new($false))
        $toolOutput = (& $pwsh -NoProfile -File $wrapper -Operation ListTools -TimeoutSeconds 5 2>&1 | Out-String)
        if ($LASTEXITCODE -eq 0) { throw "MAC_MCP_EMPTY_LISTTOOLS_UNEXPECTED_PASS: $toolOutput" }
        if (-not $toolOutput.Contains("ROBLOX_MCP_TOOLS_LIST_UNAVAILABLE", [StringComparison]::Ordinal)) {
            throw "MAC_MCP_NORMAL_VALIDATION_WEAKENED: $toolOutput"
        }
    } finally {
        [Environment]::SetEnvironmentVariable("ROBLOX_MCP_PATH", $originalMcpPath, "Process")
        [Environment]::SetEnvironmentVariable("ROBLOX_MCP_STUB_LOG", $originalStubLog, "Process")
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
