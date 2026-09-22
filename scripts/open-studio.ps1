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
$task1 = $Lane -ceq "task-1"
$task21 = $Lane -ceq "task-21"
$task22 = $Lane -ceq "task-22"
$task23 = $Lane -ceq "task-23"
$task23Bootstrap = $Lane -ceq "task-23-bootstrap"
$final3 = $Lane -ceq "F3"
if (-not $task1 -and -not $task21 -and -not $task22 -and -not $task23 -and -not $task23Bootstrap -and -not $final3) {
    throw "OPEN_STUDIO_WRONG_LANE: expected=task-1|task-21|task-22|task-23-bootstrap|task-23|F3 actual=$Lane"
}
$expectedPlace = [IO.Path]::GetFullPath($(if ($task23 -or $task23Bootstrap -or $final3) { $Place } else { Join-Path $root $(if ($task1) { "build\bootstrap-smoke.rbxlx" } else { "build\food-chain.rbxlx" }) }))
$requestedPlace = [IO.Path]::GetFullPath($(if ([IO.Path]::IsPathRooted($Place)) { $Place } else { Join-Path $root $Place }))
if (-not (Test-Path -LiteralPath $requestedPlace -PathType Leaf)) {
    throw "OPEN_STUDIO_PLACE_NOT_FOUND: $requestedPlace"
}
if ($requestedPlace -cne $expectedPlace) {
    throw "OPEN_STUDIO_WRONG_PLACE: expected=$expectedPlace actual=$requestedPlace"
}
Assert-FoodChainCleanHead -Root $root -Commit $Commit | Out-Null

$placeHash = Get-FoodChainSha256 -Path $expectedPlace
if ($task1) {
    $bindingPath = Join-Path $root "build\bootstrap-smoke.binding.json"
    if (-not (Test-Path -LiteralPath $bindingPath -PathType Leaf)) {
        throw "OPEN_STUDIO_BINDING_MISSING: $bindingPath"
    }
    $binding = Get-Content -LiteralPath $bindingPath -Raw | ConvertFrom-Json
    if ($binding.placePath -cne $expectedPlace) { throw "OPEN_STUDIO_UNBOUND_PLACE: expected=$expectedPlace bound=$($binding.placePath)" }
    if ($binding.placeSha256 -cne $placeHash) { throw "OPEN_STUDIO_BAD_PLACE_SHA: expected=$($binding.placeSha256) actual=$placeHash" }
    if ($binding.commitSha -cne $Commit) { throw "OPEN_STUDIO_STALE_BINDING: requested=$Commit bound=$($binding.commitSha)" }
    if ($binding.lane -cne $Lane) { throw "OPEN_STUDIO_BOUND_LANE_MISMATCH: requested=$Lane bound=$($binding.lane)" }
} else {
    $bindingPath = Join-Path $root ".tmp\BootstrapBuildBinding.luau"
    if (-not (Test-Path -LiteralPath $bindingPath -PathType Leaf)) {
        throw "OPEN_STUDIO_BINDING_MISSING: $bindingPath"
    }
    $bindingText = Get-Content -LiteralPath $bindingPath -Raw
    $commitMatch = [regex]::Match($bindingText, 'commitSha\s*=\s*"([0-9a-f]{40})"')
    $treeMatch = [regex]::Match($bindingText, 'treeSha\s*=\s*"([0-9a-f]{40})"')
    $cleanMatch = [regex]::Match($bindingText, 'sourcesClean\s*=\s*(true|false)')
    $laneMatch = [regex]::Match($bindingText, 'lane\s*=\s*"([^"]*)"')
    if (-not $commitMatch.Success -or -not $treeMatch.Success -or -not $cleanMatch.Success -or -not $laneMatch.Success) {
        throw "OPEN_STUDIO_BINDING_INVALID: $bindingPath"
    }
    if ($commitMatch.Groups[1].Value -cne $Commit) {
        throw "OPEN_STUDIO_STALE_BINDING: requested=$Commit bound=$($commitMatch.Groups[1].Value)"
    }
    $actualTree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    if ($treeMatch.Groups[1].Value -cne $actualTree) {
        throw "OPEN_STUDIO_STALE_TREE: expected=$actualTree bound=$($treeMatch.Groups[1].Value)"
    }
    if ($cleanMatch.Groups[1].Value -cne "true") {
        throw "OPEN_STUDIO_DIRTY_BUILD_BINDING"
    }
    $expectedBindingLane = if ($final3 -or $task23Bootstrap) { "task-23" } else { $Lane }
    if (($task22 -or $task23 -or $task23Bootstrap -or $final3) -and $laneMatch.Groups[1].Value -cne $expectedBindingLane) {
        throw "OPEN_STUDIO_BOUND_LANE_MISMATCH: requested=$Lane bound=$($laneMatch.Groups[1].Value)"
    }
    if ($task23) {
        . (Join-Path $PSScriptRoot "Release.Common.ps1")
        try {
            Assert-StudioCandidateIdentity -CandidatePath $expectedPlace -Commit $Commit -TreeSha $actualTree | Out-Null
        } catch {
            throw "OPEN_STUDIO_CANDIDATE_IDENTITY_INVALID:$($_.Exception.Message)"
        }
    }
    if ($final3) {
        . (Join-Path $PSScriptRoot "Release.Common.ps1")
        try {
            Assert-FrozenCandidateIdentity -CandidatePath $expectedPlace -Commit $Commit -TreeSha $actualTree | Out-Null
        } catch {
            throw "OPEN_STUDIO_FROZEN_CANDIDATE_IDENTITY_INVALID:$($_.Exception.Message)"
        }
    }
}

$localLaunch = Get-FoodChainLocalPlaceLaunch -Place $expectedPlace
$studioPath = $localLaunch.executable
$result = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    validationOnly = [bool]$ValidateOnly
    placePath = $expectedPlace
    placeSha256 = $placeHash
    commitSha = $Commit
    lane = $Lane
    studioExecutable = $studioPath
    launchCommand = @($studioPath) + @($localLaunch.arguments)
    processId = $null
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
if (-not $ValidateOnly) {
    $process = Start-Process -FilePath $studioPath -ArgumentList $localLaunch.arguments -PassThru
    Start-Sleep -Milliseconds 750
    if ($process.HasExited) { throw "OPEN_STUDIO_PROCESS_EXITED: pid=$($process.Id) exit=$($process.ExitCode)" }
    $result.processId = $process.Id
    $artifactDirectory = Join-Path $root $(if ($task1) { ".omo\start-work\artifacts\todo-1" } elseif ($task21) { ".omo\evidence\todo21-repair\studio-load" } elseif ($task23Bootstrap) { ".omo\evidence\todo23-bootstrap" } elseif ($task23) { ".omo\evidence\todo23-final\task-23\studio" } elseif ($final3) { ".omo\evidence\final-f3-open" } else { ".omo\evidence\todo22-final\positive\raw" })
    New-Item -ItemType Directory -Path $artifactDirectory -Force | Out-Null
    Write-FoodChainJson -Value $result -Path (Join-Path $artifactDirectory "open-studio-launch.json")
}
$result | ConvertTo-Json -Depth 8
