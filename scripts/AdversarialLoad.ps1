[CmdletBinding()]
param(
    [ValidateRange(1, 12)][int]$Players = 12,
    [ValidateRange(0, 300)][int]$WarmupSeconds = 60,
    [ValidateRange(1, 60)][int]$Minutes = 30,
    [string]$Latency = "50,150",
    [string]$Inject = "",
    [string]$StudioId = "",
    [Parameter(Mandatory)][string]$ReportPath,
    [ValidateRange(30, 300)][int]$TimeoutSeconds = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$arguments = @(
    "-NoProfile", "-NonInteractive", "-File", (Join-Path $root "scripts/run-todo21-studio-load.ps1"),
    "-Players", [string]$Players, "-WarmupSeconds", [string]$WarmupSeconds,
    "-Minutes", [string]$Minutes, "-Latency", $Latency,
    "-ReportPath", $ReportPath, "-TimeoutSeconds", [string]$TimeoutSeconds
)
if ($Inject) { $arguments += @("-Inject", $Inject) }
if ($StudioId) { $arguments += @("-StudioId", $StudioId) }
$result = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments $arguments -WorkingDirectory $root -TimeoutSeconds ($TimeoutSeconds + 15)
[Console]::Out.Write($result.stdout)
[Console]::Error.Write($result.stderr)
if ($result.timedOut) { throw "ADVERSARIAL_STUDIO_WATCHDOG_TIMEOUT" }
exit $result.exitCode
