[CmdletBinding()]
param([string]$ReportPath = ".omo/evidence/todo18-red.json")

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$bundlePath = Join-Path $root (".tmp/todo18-red-" + [Guid]::NewGuid().ToString("N") + ".luau")
$startedAt = [DateTimeOffset]::UtcNow
$output = ""
$exitCode = 1
try {
	$economy = (Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Config/Economy.luau") -Raw).Replace("--!strict`n", "").Replace("export type ", "type ")
	$backend = (Get-Content -LiteralPath (Join-Path $root "tests/support/LocalAtomicUpdateBackend.luau") -Raw).Replace("--!strict`n", "").Replace("export type ", "type ")
	$data = (Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/DataService.luau") -Raw).Replace("--!strict`n", "").Replace("export type ", "type ")
	$data = $data.Replace('local HttpService = game:GetService("HttpService")', 'local HttpService = Todo18HttpService').Replace('local ReplicatedStorage = game:GetService("ReplicatedStorage")', '').Replace('local Economy = require(ReplicatedStorage.Shared.Config.Economy)', '')
	$bundle = @"
local Todo18HttpService = { GenerateGUID = function() return "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" end }
local Economy = (function() $economy end)()
local LocalAtomicUpdateBackend = (function() $backend end)()
local DataService = (function() $data end)()
local backend = LocalAtomicUpdateBackend.new({ environment = "red", now = 10 })
local service = DataService.new({ backend = backend, environment = "red", ownerToken = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" })
assert(service:load(18).ok, "profile load")
local first = service:commitEconomy(18, { economySeq = 1, coinDelta = 0, stockDeltas = { SealCharm = 1 }, receipt = { purchaseId = "purchase-red", productId = "1001", grantHash = "SealCharm:1:v1" } })
assert(first.ok, "first receipt durable")
local replay = service:commitEconomy(18, { economySeq = 2, coinDelta = 0, stockDeltas = { SealCharm = 1 }, receipt = { purchaseId = "purchase-red", productId = "1001", grantHash = "SealCharm:1:v1" } })
assert(replay.ok and replay.replay == true, "exact replay")
local conflict = service:commitEconomy(18, { economySeq = 2, coinDelta = 0, stockDeltas = { ThiefGlove = 1 }, receipt = { purchaseId = "purchase-red", productId = "1002", grantHash = "ThiefGlove:1:v1" } })
assert(conflict.reason == "RECEIPT_ID_CONFLICT", "conflict reason")
local profile = service:readProfile(18)
assert(profile.namedStock.SealCharm == 1 and (profile.namedStock.ThiefGlove or 0) == 0, "conflict no mutation")
local safety = backend:read("commerce-safety:red")
assert(type(safety) == "table", "durable commerce safety record missing")
assert(safety.disabledProductIds["1001"] == true and safety.disabledProductIds["1002"] == true, "both product ids not latched")
local restarted = LocalAtomicUpdateBackend.fromSnapshot(backend:exportSnapshot())
local restored = restarted:read("commerce-safety:red")
assert(type(restored) == "table" and restored.disabledProductIds["1001"] == true and restored.disabledProductIds["1002"] == true, "latch did not survive restart")
print("TODO18_RED_UNEXPECTED_PASS")
"@
	[IO.File]::WriteAllText($bundlePath, $bundle, [Text.UTF8Encoding]::new($false))
	$luau = (Get-Command luau -ErrorAction Stop).Source
	$output = (& $luau $bundlePath 2>&1 | Out-String).Trim()
	$exitCode = $LASTEXITCODE
} finally {
	if (Test-Path -LiteralPath $bundlePath) { Remove-Item -LiteralPath $bundlePath -Force }
}
$expectedFailure = $exitCode -ne 0 -and $output.Contains("durable commerce safety record missing")
$report = [ordered]@{
	schemaVersion = 1
	status = if ($expectedFailure) { "EXPECTED_RED" } else { "INVALID_RED" }
	scenario = "atomic receipt conflict must durably latch both product ids across snapshot restart"
	command = "./.tools/pwsh/pwsh -NoProfile -File scripts/run-todo18-red.ps1"
	exitCode = $exitCode
	observable = $output
	temporaryBundleRemoved = -not (Test-Path -LiteralPath $bundlePath)
	startedAt = $startedAt.ToString("o")
	capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
Write-FoodChainJson -Value $report -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO18_RED_REPORT_OUTSIDE_ROOT") -Depth 20
$report | ConvertTo-Json -Depth 20
if (-not $expectedFailure) { exit 1 }
