[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("happy", "failure", "nonstudio")][string]$Mode,
    [Parameter(Mandatory)][string]$StudioId,
    [ValidateSet("match", "round")][string]$Suite = "match",
    [string]$TestName = "",
    [string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build/food-chain.rbxlx"),
    [string]$ExpectedCommit,
    [string]$ExpectedTree,
    [string]$ExpectedPlaceSha256,
    [long]$ExpectedPlaceBytes = 0,
    [int]$Seed = 41004,
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO13_QA_PLACE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO13_QA_PLACE_MISSING" }
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$sha = Get-FoodChainSha256 -Path $placePath
$bytes = (Get-Item -LiteralPath $placePath -Force).Length
if ($ExpectedCommit -and $commit -cne $ExpectedCommit) { throw "TODO13_BUILD_COMMIT_MISMATCH" }
if ($ExpectedTree -and $tree -cne $ExpectedTree) { throw "TODO13_BUILD_TREE_MISMATCH" }
if ($ExpectedPlaceSha256 -and $sha -cne $ExpectedPlaceSha256) { throw "TODO13_BUILD_PLACE_SHA_MISMATCH" }
if ($ExpectedPlaceBytes -gt 0 -and $bytes -ne $ExpectedPlaceBytes) { throw "TODO13_BUILD_PLACE_BYTES_MISMATCH" }
$dirty = @(& git -C $root status --porcelain --untracked-files=all -- src tests scripts default.project.json |
    Where-Object { $_ -and $_ -notmatch '(^|/)\.DS_Store$' })
if ($dirty.Count -gt 0) { throw "TODO13_QA_TRACKED_SOURCE_DIRTY" }

$testMode = if ($Mode -ceq "nonstudio") { "all" } else { $Mode }
$testName = if ($Mode -ceq "nonstudio") { "nonstudio" } else { $TestName }
$players = if ($Mode -ceq "nonstudio") { 1 } else { 6 }
$attestation = "${commit}.${tree}.${sha}.${bytes}"
$args = "todo13:${Suite}:${testMode}:${Seed}:${testName}:${commit}:${tree}:${sha}:${bytes}:${attestation}"
$escaped = $args.Replace("\", "\\").Replace('"', '\"')
$code = if ($Mode -ceq "nonstudio") {
@"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(1, "$escaped")
return HttpService:JSONEncode(result)
"@
} else {
@"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(6, "$escaped")
return HttpService:JSONEncode(result)
"@
}
$startedAt = [DateTimeOffset]::UtcNow
$mcp = & (Get-FoodChainPowerShellPath) -NoLogo -NoProfile -File (Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1") `
    -Operation RunCode -StudioId $StudioId -Code $code -TimeoutSeconds 300 -AllowDirectExecutable
if ($LASTEXITCODE -ne 0) { throw "TODO13_QA_MCP_FAILED" }
$text = ($mcp | Out-String).Trim()
if ($text -notmatch 'FOOD_CHAIN_TESTS_OK') { throw "TODO13_QA_TESTS_NOT_OK: $text" }
$report = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    mode = $Mode
    suite = $Suite
    commitSha = $commit
    treeSha = $tree
    placeSha256 = $sha
    placeBytes = $bytes
    players = $players
    testArgs = $args
    mcp = $text
    startedAt = $startedAt.ToString("o")
    capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
if ($ReportPath) {
    Write-FoodChainJson -Value $report -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO13_REPORT_OUTSIDE_ROOT") -Depth 30
}
$report | ConvertTo-Json -Depth 30
