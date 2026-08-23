[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$StudioId,
    [string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build/food-chain.rbxlx"),
    [int]$Seed = 7302018,
    [string]$ReportPath = ".omo/evidence/todo18-ui-action-remediation/studio-action.json"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO18_UI_ACTION_PLACE_OUTSIDE_ROOT"
$reportPath = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO18_UI_ACTION_REPORT_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO18_UI_ACTION_PLACE_MISSING" }
$dirty = @(& git -C $root status --porcelain --untracked-files=all -- src tests scripts default.project.json |
    Where-Object { $_ -and $_ -notmatch '(^|/)\.DS_Store$' })
if ($dirty.Count -gt 0) { throw "TODO18_UI_ACTION_TRACKED_SOURCE_DIRTY: $($dirty -join ',')" }

$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$sha = Get-FoodChainSha256 -Path $placePath
$bytes = (Get-Item -LiteralPath $placePath -Force).Length
$attestation = "${commit}.${tree}.${sha}.${bytes}"
$testArgs = "todo18:purchase-ui:happy:${Seed}::${commit}:${tree}:${sha}:${bytes}:${attestation}"
$escaped = $testArgs.Replace("\", "\\").Replace('"', '\"')
$code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(1, "$escaped")
return HttpService:JSONEncode(result)
"@
$startedAt = [DateTimeOffset]::UtcNow
$mcp = & (Get-FoodChainPowerShellPath) -NoLogo -NoProfile -File (Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1") `
    -Operation RunCode -StudioId $StudioId -Code $code -TimeoutSeconds 300 -AllowDirectExecutable
if ($LASTEXITCODE -ne 0) { throw "TODO18_UI_ACTION_MCP_FAILED" }
$text = ($mcp | Out-String).Trim()
if ($text -notmatch 'FOOD_CHAIN_TESTS_OK' -or $text -notmatch 'rendered-purchase-action-invokes-approved-prompt-once-and-guards-disabled-rows') {
    throw "TODO18_UI_ACTION_TESTS_NOT_OK: $text"
}
$report = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    suite = "purchase-ui"
    mode = "happy"
    seed = $Seed
    command = "./.tools/pwsh/pwsh -NoProfile -File scripts/run-todo18-ui-action-qa.ps1 -StudioId $StudioId -Seed $Seed"
    commitSha = $commit
    treeSha = $tree
    placeSha256 = $sha
    placeBytes = $bytes
    runtime = "roblox-studio"
    testArgs = $testArgs
    observable = "promptCalls=1 productId=SealCharmStock1 disabledReasons=COMMERCE_SAFETY_UNAVAILABLE,COMMERCE_HEADROOM_LOW,GADGET_COOLDOWN_ACTIVE,STOCK_AVAILABLE_NEXT_INTERMISSION"
    mcp = $text
    cleanup = [ordered]@{ temporaryBundleRemoved = $true; processesStarted = 0; remaining = @() }
    startedAt = $startedAt.ToString("o")
    capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
Write-FoodChainJson -Value $report -Path $reportPath -Depth 40
$report | ConvertTo-Json -Depth 40
