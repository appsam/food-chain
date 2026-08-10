[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("happy", "failure", "nonstudio")][string]$Mode,
    [Parameter(Mandatory)][string]$StudioId,
    [string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build\food-chain.rbxlx"),
    [string]$ExpectedCommit,
    [string]$ExpectedTree,
    [string]$ExpectedPlaceSha256,
    [long]$ExpectedPlaceBytes = 0,
    [int]$Seed = 41001,
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO12_QA_PLACE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO12_QA_PLACE_MISSING" }
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$sha = Get-FoodChainSha256 -Path $placePath
$bytes = (Get-Item -LiteralPath $placePath -Force).Length
if ($ExpectedCommit -and $commit -cne $ExpectedCommit) { throw "TODO12_BUILD_COMMIT_MISMATCH" }
if ($ExpectedTree -and $tree -cne $ExpectedTree) { throw "TODO12_BUILD_TREE_MISMATCH" }
if ($ExpectedPlaceSha256 -and $sha -cne $ExpectedPlaceSha256) { throw "TODO12_BUILD_PLACE_SHA_MISMATCH" }
if ($ExpectedPlaceBytes -gt 0 -and $bytes -ne $ExpectedPlaceBytes) { throw "TODO12_BUILD_PLACE_BYTES_MISMATCH" }
$dirty = @(& git -C $root status --porcelain --untracked-files=all -- src tests scripts default.project.json |
    Where-Object { $_ -and $_ -notmatch '(^|/)\.DS_Store$' })
if ($dirty.Count -gt 0) { throw "TODO12_QA_TRACKED_SOURCE_DIRTY" }

$testMode = if ($Mode -ceq "nonstudio") { "all" } else { $Mode }
$testName = if ($Mode -ceq "nonstudio") { "nonstudio" } else { "" }
$players = if ($Mode -ceq "nonstudio") { 1 } else { 2 }
$attestation = "${commit}.${tree}.${sha}.${bytes}"
$startedAt = [DateTimeOffset]::UtcNow
$profiles = [System.Collections.Generic.List[object]]::new()
if ($Mode -ceq "happy") {
    foreach ($profileName in @("0", "50", "150")) { $profiles.Add($profileName) }
} elseif ($Mode -ceq "failure") {
    $profiles.Add("0")
} else {
    $profiles.Add($null)
}
$profileResults = [System.Collections.Generic.List[object]]::new()
$testArguments = [System.Collections.Generic.List[string]]::new()
foreach ($profile in $profiles) {
    $profileSuffix = if ($null -eq $profile) { "" } else { ":$profile" }
    $args = "todo12:combat:${testMode}:${Seed}:${testName}:${commit}:${tree}:${sha}:${bytes}:${attestation}${profileSuffix}"
    $testArguments.Add($args)
    $escaped = $args.Replace("\", "\\").Replace('"', '\"')
    $networkSetup = ""
    $networkRestore = ""
    $networkEvidence = "nil"
    if ($null -ne $profile) {
        $halfDelayMs = [int]([int]$profile / 2)
        $networkSetup = @"
local network = settings().Network
local originalInboundDelay = network.InboundNetworkMinDelayMs
local originalOutboundDelay = network.OutboundNetworkMinDelayMs
local originalInboundJitter = network.InboundNetworkJitterMs
local originalOutboundJitter = network.OutboundNetworkJitterMs
local originalInboundLoss = network.InboundNetworkLossPercent
local originalOutboundLoss = network.OutboundNetworkLossPercent
local configured, configurationError = pcall(function()
    network.InboundNetworkMinDelayMs = $halfDelayMs
    network.OutboundNetworkMinDelayMs = $halfDelayMs
    network.InboundNetworkJitterMs = 0
    network.OutboundNetworkJitterMs = 0
    network.InboundNetworkLossPercent = 0
    network.OutboundNetworkLossPercent = 0
    assert(network.InboundNetworkMinDelayMs == $halfDelayMs, "TODO12_NETWORK_INBOUND_READBACK_MISMATCH")
    assert(network.OutboundNetworkMinDelayMs == $halfDelayMs, "TODO12_NETWORK_OUTBOUND_READBACK_MISMATCH")
end)
if not configured then
    pcall(function()
        network.InboundNetworkMinDelayMs = originalInboundDelay
        network.OutboundNetworkMinDelayMs = originalOutboundDelay
        network.InboundNetworkJitterMs = originalInboundJitter
        network.OutboundNetworkJitterMs = originalOutboundJitter
        network.InboundNetworkLossPercent = originalInboundLoss
        network.OutboundNetworkLossPercent = originalOutboundLoss
    end)
    error("TODO12_NETWORK_PROFILE_CONFIGURATION_FAILED:" .. tostring(configurationError))
end
"@
        $networkRestore = @"
network.InboundNetworkMinDelayMs = originalInboundDelay
network.OutboundNetworkMinDelayMs = originalOutboundDelay
network.InboundNetworkJitterMs = originalInboundJitter
network.OutboundNetworkJitterMs = originalOutboundJitter
network.InboundNetworkLossPercent = originalInboundLoss
network.OutboundNetworkLossPercent = originalOutboundLoss
"@
        $networkEvidence = @"
{
    source = "StudioNetworkSettings",
    requestedRttMs = $profile,
    inboundDelayMs = $halfDelayMs,
    outboundDelayMs = $halfDelayMs,
}
"@
    }
    $code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
$networkSetup
local testOk, testResult = pcall(function()
    return StudioTestService:ExecuteMultiplayerTestAsync($players, "$escaped")
end)
$networkRestore
if not testOk then
    error(testResult)
end
return HttpService:JSONEncode({ test = testResult, networkProfile = $networkEvidence })
"@
    $result = & (Get-FoodChainPowerShellPath) -NoLogo -NoProfile -File (Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1") `
        -Operation RunCode -StudioId $StudioId -Code $code -TimeoutSeconds 300 -AllowDirectExecutable
    if ($LASTEXITCODE -ne 0) { throw "TODO12_QA_MCP_FAILED: profile=$profile" }
    $text = ($result | Out-String).Trim()
    if ($text -notmatch 'FOOD_CHAIN_TESTS_OK') { throw "TODO12_QA_TESTS_NOT_OK: profile=$profile result=$text" }
    $profileResults.Add([ordered]@{ profile = $profile; mcp = $text })
}
if ($Mode -ceq "nonstudio" -and ($testArguments.Count -ne 1 -or $profileResults.Count -ne 1)) {
    throw "TODO12_NONSTUDIO_EXECUTION_COUNT"
}
$report = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    mode = $Mode
    commitSha = $commit
    treeSha = $tree
    placeSha256 = $sha
    placeBytes = $bytes
    players = $players
    testArgs = @($testArguments)
    mcp = @($profileResults)
    startedAt = $startedAt.ToString("o")
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
if ($ReportPath) {
    Write-FoodChainJson -Value $report -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO12_REPORT_OUTSIDE_ROOT") -Depth 30
}
$report | ConvertTo-Json -Depth 30
