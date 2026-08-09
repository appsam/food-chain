[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("happy", "failure")][string]$Case,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Place,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Commit,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Lane,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($IsWindows) {
    throw "TODO9_QA_MACOS_REQUIRED: use the established Windows Studio MCP route"
}

# The native macOS route executes this exact contract inside Studio:
# StudioTestService:ExecuteMultiplayerTestAsync(2, ...)
# expectedPlayers = 2; serverPlayers; readyClients; uniqueUserIds;
# endTestCount; editModeActive; childProcessCount; projectErrors.
$launcher = Join-Path $PSScriptRoot "Invoke-Todo9StudioQa.sh"
& /bin/bash $launcher --case $Case --place $Place --commit $Commit --lane $Lane --report $ReportPath
if ($LASTEXITCODE -ne 0) {
    throw "TODO9_QA_FAILED: case=$Case exit=$LASTEXITCODE report=$ReportPath"
}
