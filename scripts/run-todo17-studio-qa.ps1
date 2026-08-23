[CmdletBinding()]
param(
	[Parameter(Mandatory)][ValidateSet("happy", "failure")][string]$Mode,
	[Parameter(Mandatory)][string]$StudioId,
	[string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build/food-chain.rbxlx"),
	[int]$Seed = 7302026,
	[string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO17_QA_PLACE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO17_QA_PLACE_MISSING" }
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$sha = Get-FoodChainSha256 -Path $placePath
$bytes = (Get-Item -LiteralPath $placePath -Force).Length
$dirty = @(& git -C $root status --porcelain --untracked-files=all -- src tests scripts default.project.json |
	Where-Object { $_ -and $_ -notmatch '(^|/)\.DS_Store$' })
if ($dirty.Count -gt 0) { throw "TODO17_QA_TRACKED_SOURCE_DIRTY" }

$attestation = "${commit}.${tree}.${sha}.${bytes}"
$args = "todo17:persistence:${Mode}:${Seed}::${commit}:${tree}:${sha}:${bytes}:${attestation}"
$escaped = $args.Replace("\", "\\").Replace('"', '\"')
$code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(1, "$escaped")
return HttpService:JSONEncode(result)
"@
$startedAt = [DateTimeOffset]::UtcNow
$mcp = & (Get-FoodChainPowerShellPath) -NoLogo -NoProfile -File (Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1") `
	-Operation RunCode -StudioId $StudioId -Code $code -TimeoutSeconds 300 -AllowDirectExecutable
if ($LASTEXITCODE -ne 0) { throw "TODO17_QA_MCP_FAILED" }
$text = ($mcp | Out-String).Trim()
if ($text -notmatch 'FOOD_CHAIN_TESTS_OK') { throw "TODO17_QA_TESTS_NOT_OK: $text" }

$report = [ordered]@{
	schemaVersion = 1
	status = "PASS"
	mode = $Mode
	suite = "persistence"
	seed = $Seed
	commitSha = $commit
	treeSha = $tree
	placeSha256 = $sha
	placeBytes = $bytes
	players = 1
	testArgs = $args
	mcp = $text
	startedAt = $startedAt.ToString("o")
	capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
if ($ReportPath) {
	Write-FoodChainJson -Value $report -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO17_REPORT_OUTSIDE_ROOT") -Depth 40
}
$report | ConvertTo-Json -Depth 40
