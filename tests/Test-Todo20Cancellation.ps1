[CmdletBinding()]
param([string]$OutputDir = "")
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "../scripts/Project.Common.ps1")
$root = Get-FoodChainRoot
$pwsh = Get-FoodChainPowerShellPath
$expect = (Get-Command expect -ErrorAction Stop).Source
$simulation = Join-Path $root "scripts/BalanceSimulation.ps1"
$runRoot = if ($OutputDir) { Assert-FoodChainDescendant -Root $root -Path $OutputDir -FailureName "TODO20_CANCELLATION_OUTPUT_OUTSIDE_ROOT" } else { Join-Path $root ".omo/evidence/todo20-cancel-remediation/focused" }
New-Item -ItemType Directory -Path $runRoot -Force | Out-Null
$failures = [Collections.Generic.List[string]]::new()
for ($attempt = 1; $attempt -le 2; $attempt++) {
    $caseDir = Join-Path $runRoot "cancel-$attempt"
    New-Item -ItemType Directory -Path $caseDir -Force | Out-Null
    $output = & $expect (Join-Path $PSScriptRoot "Invoke-Todo20PtyCancellation.exp") $pwsh $simulation $caseDir 2>&1 | Out-String
    $match = [regex]::Match($output, 'exitCode=(\d+)')
    $exitCode = if ($match.Success) { [int]$match.Groups[1].Value } else { -1 }
    $report = Join-Path $caseDir "task-20-roblox-food-chain.json"
    if ($exitCode -ne 130) { $failures.Add("cancel-$attempt exit=$exitCode output=$($output.Trim())") }
    if (Test-Path -LiteralPath $report) { $failures.Add("cancel-$attempt accepted report exists: $report") }
}
if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
}
Write-Output "TODO20_CANCELLATION_PASS: two PTY Ctrl-C runs exit=130 and no report"
