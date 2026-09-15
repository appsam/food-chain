[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Registry,
    [Parameter(Mandatory)][string]$Commit,
    [string]$F3StudioReport,
    [ValidateRange(60, 1800)][int]$TimeoutSeconds = 900
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
. (Join-Path $PSScriptRoot "Release.Common.ps1")

$root = Get-FoodChainRoot
$registryPath = Assert-FoodChainDescendant -Root $root -Path $Registry -FailureName "FINAL_RUN_REGISTRY_OUTSIDE_ROOT"
$value = Get-ReleaseJson $registryPath
if ((Get-ReleaseProperty $value "status") -cne "PREPARED" -or (Get-ReleaseProperty $value "rcSha") -cne $Commit) { throw "FINAL_RUN_REGISTRY_IDENTITY_INVALID" }
$records = @(Get-ReleaseProperty $value "lanes")
if ($records.Count -ne 4) { throw "FINAL_RUN_LANE_COUNT_INVALID" }
$pwsh = Get-FoodChainPowerShellPath
$running = [System.Collections.Generic.List[object]]::new()
foreach ($record in $records) {
    $lane = [string](Get-ReleaseProperty $record "lane")
    $worktree = [string](Get-ReleaseProperty $record "worktree")
    $output = [string](Get-ReleaseProperty $record "output")
    $candidate = [string](Get-ReleaseProperty $record "candidate")
    $suite = @{F1="final-compliance";F2="final-quality";F3="final-studio";F4="final-scope"}[$lane]
    if (-not $suite) { throw "FINAL_RUN_UNKNOWN_LANE:$lane" }
    $arguments = @("-NoProfile","-NonInteractive","-File",(Join-Path $worktree "scripts/qa.ps1"),"-Suite",$suite,"-Commit",$Commit,"-OutputDir",$output)
    if ($lane -in @("F1","F4")) { $arguments += @("-Plan",".omo/plans/roblox-food-chain.md","-Manifest",(Join-Path $candidate "release-manifest.json")) }
    if ($lane -ceq "F3") {
        $arguments += @("-Catalog","full","-Players","6,8","-Devices","desktop,gamepad,phone,tablet","-Latency","50,150")
        if ($F3StudioReport) { $arguments += @("-StudioReport",$F3StudioReport) }
    }
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $pwsh
    foreach ($argument in $arguments) { $start.ArgumentList.Add($argument) }
    $start.WorkingDirectory = $worktree
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($start)
    $running.Add([ordered]@{lane=$lane;process=$process;stdout=$process.StandardOutput.ReadToEndAsync();stderr=$process.StandardError.ReadToEndAsync();candidate=$candidate;buildSha256=(Get-FoodChainSha256 (Join-Path $candidate "food-chain.rbxlx"));manifestSha256=(Get-FoodChainSha256 (Join-Path $candidate "release-manifest.json"))})
}
$watch = [Diagnostics.Stopwatch]::StartNew()
while (@($running | Where-Object { -not $_.process.HasExited }).Count -gt 0 -and $watch.Elapsed.TotalSeconds -le $TimeoutSeconds) { Start-Sleep -Milliseconds 100 }
$results = [System.Collections.Generic.List[object]]::new()
foreach ($run in $running) {
    if (-not $run.process.HasExited) { $run.process.Kill($true); $run.process.WaitForExit(); $timedOut=$true } else { $timedOut=$false }
    $stdout = $run.stdout.GetAwaiter().GetResult()
    $stderr = $run.stderr.GetAwaiter().GetResult()
    $unchanged = (Get-FoodChainSha256 (Join-Path $run.candidate "food-chain.rbxlx")) -ceq $run.buildSha256 -and (Get-FoodChainSha256 (Join-Path $run.candidate "release-manifest.json")) -ceq $run.manifestSha256
    $results.Add([ordered]@{lane=$run.lane;status=if(-not $timedOut -and $run.process.ExitCode -eq 0 -and $unchanged){"PASS"}else{"FAIL"};exitCode=$run.process.ExitCode;timedOut=$timedOut;candidateUnchanged=$unchanged;stdout=$stdout;stderr=$stderr})
    $run.process.Dispose()
}
$watch.Stop()
$result = [ordered]@{schemaVersion=1;status=if(@($results|Where-Object{$_.status -cne "PASS"}).Count-eq 0){"PASS"}else{"FAIL"};decision="PENDING_INDEPENDENT_REVIEW";rcSha=$Commit;lanes=@($results);wallSeconds=[Math]::Round($watch.Elapsed.TotalSeconds,3);capturedAt=[DateTimeOffset]::Now.ToString("o")}
$outputRoot = Split-Path -Parent ([string](Get-ReleaseProperty $records[0] "output"))
Write-FoodChainJson $result (Join-Path $outputRoot "final-lane-execution.json") 30
$result | ConvertTo-Json -Depth 30
if ($result.status -cne "PASS") { exit 1 }
