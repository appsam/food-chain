[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Place,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Commit,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Lane,
    [switch]$ValidateOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$expectedPlace = [IO.Path]::GetFullPath((Join-Path $root "build\bootstrap-smoke.rbxlx"))
$requestedPlace = [IO.Path]::GetFullPath($(if ([IO.Path]::IsPathRooted($Place)) { $Place } else { Join-Path $root $Place }))
if (-not (Test-Path -LiteralPath $requestedPlace -PathType Leaf)) {
    throw "OPEN_STUDIO_PLACE_NOT_FOUND: $requestedPlace"
}
if ($requestedPlace -cne $expectedPlace) {
    throw "OPEN_STUDIO_WRONG_PLACE: expected=$expectedPlace actual=$requestedPlace"
}
if ($Lane -cne "task-1") { throw "OPEN_STUDIO_WRONG_LANE: expected=task-1 actual=$Lane" }
Assert-FoodChainCleanHead -Root $root -Commit $Commit | Out-Null

$bindingPath = Join-Path $root "build\bootstrap-smoke.binding.json"
if (-not (Test-Path -LiteralPath $bindingPath -PathType Leaf)) {
    throw "OPEN_STUDIO_BINDING_MISSING: $bindingPath"
}
$binding = Get-Content -LiteralPath $bindingPath -Raw | ConvertFrom-Json
$placeHash = Get-FoodChainSha256 -Path $expectedPlace
if ($binding.placePath -cne $expectedPlace) { throw "OPEN_STUDIO_UNBOUND_PLACE: expected=$expectedPlace bound=$($binding.placePath)" }
if ($binding.placeSha256 -cne $placeHash) { throw "OPEN_STUDIO_BAD_PLACE_SHA: expected=$($binding.placeSha256) actual=$placeHash" }
if ($binding.commitSha -cne $Commit) { throw "OPEN_STUDIO_STALE_BINDING: requested=$Commit bound=$($binding.commitSha)" }
if ($binding.lane -cne $Lane) { throw "OPEN_STUDIO_BOUND_LANE_MISMATCH: requested=$Lane bound=$($binding.lane)" }

$studioPath = Get-FoodChainStudioExecutable
$result = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    validationOnly = [bool]$ValidateOnly
    placePath = $expectedPlace
    placeSha256 = $placeHash
    commitSha = $Commit
    lane = $Lane
    studioExecutable = $studioPath
    launchCommand = @($studioPath, "--task", "EditFile", "--localPlaceFile", $expectedPlace)
    processId = $null
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
if (-not $ValidateOnly) {
    $process = Start-Process -FilePath $studioPath -ArgumentList @("--task", "EditFile", "--localPlaceFile", $expectedPlace) -PassThru
    Start-Sleep -Milliseconds 750
    if ($process.HasExited) { throw "OPEN_STUDIO_PROCESS_EXITED: pid=$($process.Id) exit=$($process.ExitCode)" }
    $result.processId = $process.Id
    Write-FoodChainJson -Value $result -Path (Join-Path $root ".omo\start-work\artifacts\todo-1\open-studio-launch.json")
}
$result | ConvertTo-Json -Depth 8
