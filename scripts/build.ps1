[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path (Split-Path -Parent $PSScriptRoot) "build\food-chain.rbxlx"),
    [string]$SourcemapPath = (Join-Path (Split-Path -Parent $PSScriptRoot) "sourcemap.json"),
    [string]$ReportPath,
    [ValidateRange(15, 300)][int]$TimeoutSeconds = 90
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$projectPath = Join-Path $root "default.project.json"
$outputPath = Assert-FoodChainDescendant -Root $root -Path $OutputPath -FailureName "FOOD_CHAIN_BUILD_OUTSIDE_ROOT"
$sourcemapPath = Assert-FoodChainDescendant -Root $root -Path $SourcemapPath -FailureName "FOOD_CHAIN_SOURCEMAP_OUTSIDE_ROOT"
$runDirectory = Join-Path $root (".tmp\task-2-build-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $runDirectory -Force | Out-Null

try {
    $validatorPath = Join-Path $root "scripts\validate-topology.ps1"
    $validator = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments @("-NoProfile", "-NonInteractive", "-File", $validatorPath, "-Project", $projectPath) -WorkingDirectory $root -TimeoutSeconds 30
    if ($validator.exitCode -ne 0) { throw "FOOD_CHAIN_TOPOLOGY_INVALID: $($validator.stdout.Trim()) $($validator.stderr.Trim())" }
    $topology = $validator.stdout | ConvertFrom-Json
    if ($topology.status -cne "PASS") { throw "FOOD_CHAIN_TOPOLOGY_INVALID: status=$($topology.status)" }

    $rojo = Get-FoodChainToolPath -Name "rojo"
    $temporarySourcemap = Join-Path $runDirectory "sourcemap.json"
    $temporaryPlace = Join-Path $runDirectory "food-chain.rbxlx"
    $sourcemapResult = Invoke-FoodChainProcess -FileName $rojo -Arguments @("sourcemap", "--color", "never", "--include-non-scripts", "--output", $temporarySourcemap, $projectPath) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
    if ($sourcemapResult.exitCode -ne 0) { throw "FOOD_CHAIN_ROJO_SOURCEMAP_FAILED: $($sourcemapResult.stdout) $($sourcemapResult.stderr)" }
    $inspection = Get-FoodChainSourcemapInspection -Path $temporarySourcemap
    if ($inspection.status -cne "PASS") { throw "FOOD_CHAIN_SOURCEMAP_INVALID: $($inspection | ConvertTo-Json -Depth 20 -Compress)" }

    $buildResult = Invoke-FoodChainProcess -FileName $rojo -Arguments @("build", "--color", "never", "--output", $temporaryPlace, $projectPath) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
    if ($buildResult.exitCode -ne 0) { throw "FOOD_CHAIN_ROJO_BUILD_FAILED: $($buildResult.stdout) $($buildResult.stderr)" }
    if (-not (Test-Path -LiteralPath $temporaryPlace -PathType Leaf)) { throw "FOOD_CHAIN_BUILD_OUTPUT_MISSING: $temporaryPlace" }
    $placeBytes = (Get-Item -LiteralPath $temporaryPlace -Force).Length
    if ($placeBytes -le 0) { throw "FOOD_CHAIN_BUILD_OUTPUT_EMPTY: $temporaryPlace" }

    $outputParent = Split-Path -Parent $outputPath
    $sourcemapParent = Split-Path -Parent $sourcemapPath
    New-Item -ItemType Directory -Path $outputParent -Force | Out-Null
    New-Item -ItemType Directory -Path $sourcemapParent -Force | Out-Null
    Move-Item -LiteralPath $temporaryPlace -Destination $outputPath -Force
    Move-Item -LiteralPath $temporarySourcemap -Destination $sourcemapPath -Force
    $inspection = Get-FoodChainSourcemapInspection -Path $sourcemapPath
    if ($inspection.status -cne "PASS") { throw "FOOD_CHAIN_SOURCEMAP_FINAL_INVALID: $($inspection | ConvertTo-Json -Depth 20 -Compress)" }

    $result = [ordered]@{
        schemaVersion = 1
        status = "PASS"
        root = $root
        project = $projectPath
        output = $outputPath
        outputSha256 = Get-FoodChainSha256 -Path $outputPath
        outputBytes = $placeBytes
        sourcemap = $sourcemapPath
        sourcemapSha256 = Get-FoodChainSha256 -Path $sourcemapPath
        topology = $topology
        sourcemapInspection = $inspection
        tools = [ordered]@{ rojo = $rojo }
        capturedAt = [DateTimeOffset]::Now.ToString("o")
    }
    if ($ReportPath) {
        $report = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
        Write-FoodChainJson -Value $result -Path $report -Depth 20
    }
    $result | ConvertTo-Json -Depth 20
} finally {
    if (Test-Path -LiteralPath $runDirectory) { Remove-Item -LiteralPath $runDirectory -Recurse -Force }
}
