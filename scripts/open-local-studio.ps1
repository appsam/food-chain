[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Place,
    [string]$ExpectedSha256,
    [string]$ReportPath,
    [switch]$ValidateOnly
)
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Bootstrap.Common.ps1")
$root = Get-FoodChainRoot
$launch = Get-FoodChainLocalPlaceLaunch -Place $Place
if ($ExpectedSha256 -and $launch.placeSha256 -cne $ExpectedSha256) { throw "LOCAL_STUDIO_PLACE_SHA_MISMATCH: expected=$ExpectedSha256 actual=$($launch.placeSha256)" }
$processId = $null
if (-not $ValidateOnly) {
    $process = Start-Process -FilePath $launch.executable -ArgumentList $launch.arguments -PassThru
    Start-Sleep -Milliseconds 750
    if ($process.HasExited) { throw "LOCAL_STUDIO_PROCESS_EXITED: exit=$($process.ExitCode)" }
    $processId = $process.Id
}
$result = [ordered]@{ status="PASS"; validationOnly=[bool]$ValidateOnly; executable=$launch.executable; arguments=@($launch.arguments); place=$launch.place; placeSha256=$launch.placeSha256; processId=$processId; cloudFallback=$false; capturedAt=[DateTimeOffset]::Now.ToString("o") }
if ($ReportPath) { Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "LOCAL_STUDIO_REPORT_OUTSIDE_ROOT") }
$result | ConvertTo-Json -Depth 8
