[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("happy", "failure")][string]$Mode,
    [Parameter(Mandatory)][string]$StudioId,
    [string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build\food-chain.rbxlx"),
    [string]$ExpectedCommit,
    [string]$ExpectedTree,
    [string]$ExpectedPlaceSha256,
    [long]$ExpectedPlaceBytes = 0,
    [int]$Seed = 11011
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO11_QA_PLACE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO11_QA_PLACE_MISSING" }
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$sha = Get-FoodChainSha256 -Path $placePath
$bytes = (Get-Item -LiteralPath $placePath -Force).Length
if ($ExpectedCommit -and $commit -cne $ExpectedCommit) { throw "TODO11_BUILD_COMMIT_MISMATCH" }
if ($ExpectedTree -and $tree -cne $ExpectedTree) { throw "TODO11_BUILD_TREE_MISMATCH" }
if ($ExpectedPlaceSha256 -and $sha -cne $ExpectedPlaceSha256) { throw "TODO11_BUILD_PLACE_SHA_MISMATCH" }
if ($ExpectedPlaceBytes -gt 0 -and $bytes -ne $ExpectedPlaceBytes) { throw "TODO11_BUILD_PLACE_BYTES_MISMATCH" }
$dirty = @(& git -C $root status --porcelain --untracked-files=all -- src tests scripts default.project.json |
    Where-Object { $_ -and $_ -notmatch '(^|/)\.DS_Store$' })
if ($dirty.Count -gt 0) { throw "TODO11_QA_TRACKED_SOURCE_DIRTY" }

$testName = if ($Mode -ceq "happy") { "" } else { "" }
$attestation = "${commit}.${tree}.${sha}.${bytes}"
$args = "todo11:gadget-transactions:${Mode}:${Seed}:${testName}:${commit}:${tree}:${sha}:${bytes}:${attestation}"
$escaped = $args.Replace("\", "\\").Replace('"', '\"')
$code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(6, "$escaped")
return HttpService:JSONEncode(result)
"@
$result = & (Get-FoodChainPowerShellPath) -NoLogo -NoProfile -File (Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1") `
    -Operation RunCode -StudioId $StudioId -Code $code -TimeoutSeconds 240 -AllowDirectExecutable
if ($LASTEXITCODE -ne 0) { throw "TODO11_QA_MCP_FAILED" }
[ordered]@{
    schemaVersion = 1
    status = "PASS"
    mode = $Mode
    commitSha = $commit
    treeSha = $tree
    placeSha256 = $sha
    placeBytes = $bytes
    players = 6
    testArgs = $args
    mcp = ($result | Out-String).Trim()
} | ConvertTo-Json -Depth 30
