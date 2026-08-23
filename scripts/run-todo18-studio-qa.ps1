[CmdletBinding()]
param(
	[Parameter(Mandatory)][ValidateSet("happy", "failure")][string]$Mode,
	[string]$StudioId,
	[string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build/food-chain.rbxlx"),
	[int]$Seed = 7302018,
	[string]$ReportPath,
	[ValidateRange(10, 180)][int]$TimeoutSeconds = 90
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

if ($StudioId) { throw "TODO18_STUDIO_CONNECTED_PATH_DEFERRED_USE_LOCAL_FIXTURE" }
$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO18_QA_PLACE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO18_QA_PLACE_MISSING" }
$dirty = @(& git -C $root status --porcelain --untracked-files=all -- src tests scripts default.project.json | Where-Object { $_ -and $_ -notmatch '(^|/)\.DS_Store$' })
if ($dirty.Count -gt 0) { throw "TODO18_QA_TRACKED_SOURCE_DIRTY: $($dirty -join ',')" }

$bundlePath = Join-Path $root (".tmp/todo18-local-" + [Guid]::NewGuid().ToString("N") + ".luau")
$startedAt = [DateTimeOffset]::UtcNow
$raw = ""
$results = @()
try {
	function Get-Body([string]$Path, [hashtable]$Replace) {
		$body = (Get-Content -LiteralPath (Join-Path $root $Path) -Raw).Replace("--!strict`n", "").Replace("export type ", "type ")
		foreach ($entry in $Replace.GetEnumerator()) { $body = $body.Replace([string]$entry.Key, [string]$entry.Value) }
		return $body
	}
	$economy = Get-Body "src/ReplicatedStorage/Shared/Config/Economy.luau" @{}
	$backend = Get-Body "tests/support/LocalAtomicUpdateBackend.luau" @{}
	$data = Get-Body "src/ServerScriptService/Services/DataService.luau" @{
		'local HttpService = game:GetService("HttpService")' = 'local HttpService = Todo18HttpService'
		'local ReplicatedStorage = game:GetService("ReplicatedStorage")' = ''
		'local Economy = require(ReplicatedStorage.Shared.Config.Economy)' = ''
	}
	$monetization = Get-Body "src/ServerScriptService/Services/MonetizationService.luau" @{
		'local ServerScriptService = game:GetService("ServerScriptService")' = ''
		'local Players = game:GetService("Players")' = 'local Players = Todo18Players'
		'local DataServiceModule = require(ServerScriptService.Services.DataService)' = 'local DataServiceModule = DataService'
		'local AnalyticsRuntime = require(ServerScriptService.Services.AnalyticsRuntime)' = 'local AnalyticsRuntime = Todo18AnalyticsRuntime'
	}
	$suite = Get-Body "tests/server/MonetizationSuite.luau" @{
		'local ServerScriptService = game:GetService("ServerScriptService")' = ''
		'local DataService = require(ServerScriptService.Services.DataService)' = ''
		'local MonetizationService = require(ServerScriptService.Services.MonetizationService)' = ''
		'local LocalAtomicUpdateBackend = require(ServerScriptService.Tests.Support.LocalAtomicUpdateBackend)' = ''
	}
	$bundle = @"
local Todo18HttpService = { GenerateGUID = function() return "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" end }
local Todo18Players = { GetPlayerByUserId = function() return nil end }
local Todo18AnalyticsRuntime = { recordForPlayer = function() end }
local Economy = (function() $economy end)()
local LocalAtomicUpdateBackend = (function() $backend end)()
local DataService = (function() $data end)()
local MonetizationService = (function() $monetization end)()
local MonetizationSuite = (function() $suite end)()
local function serialize(value)
	if type(value) ~= "table" then return tostring(value) end
	local keys, rows = {}, {}
	for key in pairs(value) do table.insert(keys, key) end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for _, key in ipairs(keys) do table.insert(rows, tostring(key) .. "=" .. serialize(value[key])) end
	return "{" .. table.concat(rows, ",") .. "}"
end
local passed = 0
for _, testCase in ipairs(MonetizationSuite.tests) do
	if testCase.class == "$Mode" then
		local ok, observable = pcall(testCase.run, $Seed)
		if not ok then error("TODO18_LOCAL_TEST_FAILED:" .. testCase.name .. ":" .. tostring(observable)) end
		passed += 1
		print("TODO18_CASE_OK|" .. testCase.class .. "|" .. testCase.name .. "|" .. serialize(observable))
	end
end
print("FOOD_CHAIN_TESTS_OK|receipts|$Mode|" .. tostring(passed))
"@
	[IO.File]::WriteAllText($bundlePath, $bundle, [Text.UTF8Encoding]::new($false))
	$process = Invoke-FoodChainProcess -FileName (Get-Command luau -ErrorAction Stop).Source -Arguments @($bundlePath) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
	$raw = ($process.stdout + "`n" + $process.stderr).Trim()
	if ($process.exitCode -ne 0 -or $process.timedOut) { throw "TODO18_LOCAL_LUAU_FAILED: $raw" }
	foreach ($line in ($raw -split "`r?`n")) {
		if ($line -notlike "TODO18_CASE_OK|*") { continue }
		$parts = $line.Split('|', 4)
		$results += [ordered]@{ class = $parts[1]; test = $parts[2]; status = "PASS"; observable = $parts[3] }
	}
	if ($results.Count -eq 0 -or $raw -notmatch "FOOD_CHAIN_TESTS_OK\|receipts\|$Mode") { throw "TODO18_PARSED_SUCCESS_MISSING" }
} finally {
	if (Test-Path -LiteralPath $bundlePath) { Remove-Item -LiteralPath $bundlePath -Force }
}

$report = [ordered]@{
	schemaVersion = 1
	status = "PASS"
	suite = "receipts"
	mode = $Mode
	seed = $Seed
	commitSha = (& git -C $root rev-parse HEAD).Trim()
	treeSha = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
	placeSha256 = Get-FoodChainSha256 -Path $placePath
	placeBytes = (Get-Item -LiteralPath $placePath).Length
	runtime = "luau-cli"
	testResult = [ordered]@{ status = "FOOD_CHAIN_TESTS_OK"; passed = $results.Count; failed = 0; results = $results; raw = $raw }
	cleanup = [ordered]@{ temporaryBundleRemoved = -not (Test-Path -LiteralPath $bundlePath); processesStarted = 1; remaining = @() }
	startedAt = $startedAt.ToString("o")
	capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
if ($ReportPath) { Write-FoodChainJson -Value $report -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO18_REPORT_OUTSIDE_ROOT") -Depth 60 }
$report | ConvertTo-Json -Depth 60
