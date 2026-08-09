[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("happy", "failure")][string]$Mode,
    [string]$StudioId,
    [string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build\food-chain.rbxlx"),
    [string]$ExpectedCommit,
    [string]$ExpectedTree,
    [string]$ExpectedPlaceSha256,
    [long]$ExpectedPlaceBytes = 0,
    [int]$Seed = 10010,
    [switch]$IdentityOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO10_QA_PLACE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO10_QA_PLACE_MISSING" }
$actualCommit = (& git -C $root rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0) { throw "TODO10_QA_COMMIT_RESOLUTION_FAILED" }
$actualTree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
if ($LASTEXITCODE -ne 0) { throw "TODO10_QA_TREE_RESOLUTION_FAILED" }
$actualPlaceSha256 = Get-FoodChainSha256 -Path $placePath
$actualPlaceBytes = (Get-Item -LiteralPath $placePath -Force).Length

if ($ExpectedCommit -and $ExpectedCommit -cne $actualCommit) { throw "TODO10_BUILD_COMMIT_MISMATCH" }
if ($ExpectedTree -and $ExpectedTree -cne $actualTree) { throw "TODO10_BUILD_TREE_MISMATCH" }
if ($ExpectedPlaceSha256 -and $ExpectedPlaceSha256 -cne $actualPlaceSha256) { throw "TODO10_BUILD_PLACE_SHA_MISMATCH" }
if ($ExpectedPlaceBytes -gt 0 -and $ExpectedPlaceBytes -ne $actualPlaceBytes) { throw "TODO10_BUILD_PLACE_BYTES_MISMATCH" }

$scopedStatusLines = @(& git -C $root status --porcelain --untracked-files=all -- src tests scripts default.project.json)
if ($LASTEXITCODE -ne 0) { throw "TODO10_QA_STATUS_FAILED" }
$scopedStatus = @($scopedStatusLines | Where-Object { $_ -and $_ -notmatch '(^|/)\.DS_Store$' })
if ($scopedStatus.Count -gt 0) { throw "TODO10_QA_TRACKED_SOURCE_DIRTY" }

$testName = if ($Mode -ceq "happy") {
    "studio-four-client-production-crafting-boundary"
} else {
    "studio-four-client-production-crafting-failure-surfaces"
}
$testArgs = "todo10:crafting:${Mode}:${Seed}:${testName}:${actualCommit}:${actualTree}:${actualPlaceSha256}:${actualPlaceBytes}"
if ($testArgs.Length -gt 1024) { throw "TODO10_QA_TEST_ARGS_TOO_LONG" }
$identity = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    mode = $Mode
    commitSha = $actualCommit
    treeSha = $actualTree
    placePath = $placePath
    placeSha256 = $actualPlaceSha256
    placeBytes = $actualPlaceBytes
    testArgs = $testArgs
    testArgsLength = $testArgs.Length
}
if ($IdentityOnly) {
    $identity | ConvertTo-Json -Depth 8
    return
}
if (-not $StudioId) { throw "TODO10_QA_STUDIO_ID_REQUIRED" }

$escapedArgs = $testArgs.Replace("\", "\\").Replace('"', '\"')
$escapedSha = $actualPlaceSha256.Replace("\", "\\").Replace('"', '\"')
$code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
game:SetAttribute("FoodChainExpectedPlaceSha256", "$escapedSha")
game:SetAttribute("FoodChainExpectedPlaceBytes", $actualPlaceBytes)
local result = StudioTestService:ExecuteMultiplayerTestAsync(4, "$escapedArgs")
return HttpService:JSONEncode(result)
"@
$mcpResult = & (Get-FoodChainPowerShellPath) -NoLogo -NoProfile -File (Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1") `
    -Operation RunCode -StudioId $StudioId -Code $code -TimeoutSeconds 180 -AllowDirectExecutable
if ($LASTEXITCODE -ne 0) { throw "TODO10_QA_MCP_FAILED" }
[ordered]@{ identity = $identity; mcp = ($mcpResult | Out-String).Trim() } | ConvertTo-Json -Depth 12
