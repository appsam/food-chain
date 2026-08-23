[CmdletBinding()]
param(
	[Parameter(Mandatory)][ValidateSet("happy", "failure", "all")][string]$Mode,
	[string]$StudioId,
	[string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build/food-chain.rbxlx"),
	[int]$Seed = 7302026,
	[string]$ReportPath,
	[ValidateRange(10, 90)][int]$RegistrationTimeoutSeconds = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

function Convert-Todo17EmbeddedJson {
	param([Parameter(Mandatory)]$Value)
	if ($Value -isnot [string]) { return $Value }
	$text = $Value.Trim()
	try { return $text | ConvertFrom-Json -Depth 60 } catch {}
	for ($start = 0; $start -lt $text.Length; $start++) {
		if ($text[$start] -ne '{' -and $text[$start] -ne '[') { continue }
		for ($end = $text.Length; $end -gt $start; $end--) {
			try { return $text.Substring($start, $end - $start) | ConvertFrom-Json -Depth 60 } catch {}
		}
	}
	throw "TODO17_QA_JSON_MISSING"
}

function Invoke-Todo17Mcp {
	param(
		[Parameter(Mandatory)][ValidateSet("ListStudios", "RunCode")][string]$Operation,
		[string]$SelectedStudioId,
		[string]$Code,
		[int]$TimeoutSeconds = 30
	)
	$arguments = @(
		"-NoLogo", "-NoProfile", "-NonInteractive", "-File",
		(Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1"), "-Operation", $Operation,
		"-TimeoutSeconds", $TimeoutSeconds, "-AllowDirectExecutable"
	)
	if ($SelectedStudioId) { $arguments += @("-StudioId", $SelectedStudioId) }
	if ($Code) { $arguments += @("-Code", $Code) }
	$text = (& (Get-FoodChainPowerShellPath) @arguments 2>&1 | Out-String).Trim()
	if ($LASTEXITCODE -ne 0) { throw "TODO17_QA_MCP_FAILED: $text" }
	$envelope = $text | ConvertFrom-Json -Depth 60
	if ($envelope.payload.isError) { throw "TODO17_QA_MCP_TOOL_ERROR: $($envelope.payload.text)" }
	return Convert-Todo17EmbeddedJson -Value $envelope.payload.parsed
}

function Invoke-Todo17Local {
	param([Parameter(Mandatory)][string]$ProjectRoot, [Parameter(Mandatory)][int]$TestSeed)
	$luau = (Get-Command luau -ErrorAction Stop).Source
	$bundlePath = Join-Path $ProjectRoot (".tmp/todo17-local-" + [Guid]::NewGuid().ToString("N") + ".luau")
	function Get-ModuleBody {
		param([string]$Path, [hashtable]$Replace)
		$body = Get-Content -LiteralPath (Join-Path $ProjectRoot $Path) -Raw
		$body = $body.Replace("--!strict`n", "").Replace("export type ", "type ")
		foreach ($entry in $Replace.GetEnumerator()) {
			$body = $body.Replace([string]$entry.Key, [string]$entry.Value)
		}
		return $body
	}
	$economy = Get-ModuleBody "src/ReplicatedStorage/Shared/Config/Economy.luau" @{}
	$profileStorePort = Get-ModuleBody "src/ReplicatedStorage/Shared/Ports/ProfileStore.luau" @{}
	$gadgets = Get-ModuleBody "src/ReplicatedStorage/Shared/Config/Gadgets.luau" @{}
	$localBackend = Get-ModuleBody "tests/support/LocalAtomicUpdateBackend.luau" @{}
	$virtualStore = Get-ModuleBody "tests/support/VirtualProfileStore.luau" @{}
	$virtualInventory = Get-ModuleBody "tests/support/VirtualGadgetInventory.luau" @{}
	$dataService = Get-ModuleBody "src/ServerScriptService/Services/DataService.luau" @{
		'local HttpService = game:GetService("HttpService")' = 'local HttpService = Todo17HttpService'
		'local ReplicatedStorage = game:GetService("ReplicatedStorage")' = ''
		'local Economy = require(ReplicatedStorage.Shared.Config.Economy)' = ''
	}
	$gadgetModel = Get-ModuleBody "src/ReplicatedStorage/Shared/Gadgets/GadgetModel.luau" @{
		'local ReplicatedStorage = game:GetService("ReplicatedStorage")' = ''
		'local Gadgets = require(ReplicatedStorage.Shared.Config.Gadgets)' = ''
		'local ProfileStorePort = require(ReplicatedStorage.Shared.Ports.ProfileStore)' = ''
	}
	$rewardService = Get-ModuleBody "src/ServerScriptService/Services/RewardService.luau" @{
		'local ReplicatedStorage = game:GetService("ReplicatedStorage")' = ''
		'local Economy = require(ReplicatedStorage.Shared.Config.Economy)' = ''
		'local ProfileStorePort = require(ReplicatedStorage.Shared.Ports.ProfileStore)' = ''
	}
	$gadgetSuite = Get-ModuleBody "tests/gadgets/GadgetSuite.luau" @{
		'local ReplicatedStorage = game:GetService("ReplicatedStorage")' = 'local ReplicatedStorage = Todo17ReplicatedStorage'
		'local ServerScriptService = game:GetService("ServerScriptService")' = 'local ServerScriptService = Todo17ServerScriptService'
		'local Players = game:GetService("Players")' = 'local Players = Todo17Players'
		'local HttpService = game:GetService("HttpService")' = 'local HttpService = Todo17HttpService'
		'local GadgetModel = require(ReplicatedStorage.Shared.Gadgets.GadgetModel)' = ''
		'local VirtualProfileStore = require(ServerScriptService.Tests.Support.VirtualProfileStore)' = ''
		'local VirtualGadgetInventory = require(ServerScriptService.Tests.Support.VirtualGadgetInventory)' = ''
		'local GadgetService = require(ServerScriptService.Services.GadgetService)' = 'local GadgetService = Todo17GadgetService'
	}
	$rewardSuite = Get-ModuleBody "tests/server/RewardSuite.luau" @{
		'local ServerScriptService = game:GetService("ServerScriptService")' = 'local ServerScriptService = Todo17ServerScriptService'
		'local ReplicatedStorage = game:GetService("ReplicatedStorage")' = 'local ReplicatedStorage = Todo17ReplicatedStorage'
		'local VirtualProfileStore = require(ServerScriptService.Tests.Support.VirtualProfileStore)' = ''
		'local Economy = require(ReplicatedStorage.Shared.Config.Economy)' = ''
		'local RewardService = require(ServerScriptService.Services.RewardService)' = ''
	}
	$persistenceSuite = Get-ModuleBody "tests/server/PersistenceSuite.luau" @{
		'local ServerScriptService = game:GetService("ServerScriptService")' = 'local ServerScriptService = Todo17ServerScriptService'
		'local ReplicatedStorage = game:GetService("ReplicatedStorage")' = 'local ReplicatedStorage = Todo17ReplicatedStorage'
		'local DataService = require(ServerScriptService.Services.DataService)' = ''
		'local LocalAtomicUpdateBackend = require(ServerScriptService.Tests.Support.LocalAtomicUpdateBackend)' = ''
		'local VirtualProfileStore = require(ServerScriptService.Tests.Support.VirtualProfileStore)' = ''
		'local GadgetSuite = require(ServerScriptService.Tests.Gadgets.GadgetSuite)' = ''
		'local RewardSuite = require(ServerScriptService.Tests.Server.RewardSuite)' = ''
		'local ProfileStorePort = require(ReplicatedStorage.Shared.Ports.ProfileStore)' = ''
	}
	$bundle = @"
local Todo17HttpService = { GenerateGUID = function() return "11111111-1111-1111-1111-111111111111" end, JSONEncode = function(_, value) return tostring(value) end }
local Todo17Players = { GetPlayers = function() return {} end }
local Todo17ReplicatedStorage, Todo17ServerScriptService = {}, {}
local Todo17GadgetService = { getStudioDiagnosticsForStudioTests = function() return { users = {} } end, getStudioTraceForStudioTests = function() return {} end, getWorldSnapshotForStudioTests = function() return {} end }
local Economy = (function() $economy end)()
local ProfileStorePort = (function() $profileStorePort end)()
local Gadgets = (function() $gadgets end)()
local LocalAtomicUpdateBackend = (function() $localBackend end)()
local VirtualProfileStore = (function() $virtualStore end)()
local VirtualGadgetInventory = (function() $virtualInventory end)()
local DataService = (function() $dataService end)()
local GadgetModel = (function() $gadgetModel end)()
local RewardService = (function() $rewardService end)()
local GadgetSuite = (function() $gadgetSuite end)()
local RewardSuite = (function() $rewardSuite end)()
local PersistenceSuite = (function() $persistenceSuite end)()
local function serialize(value)
	if type(value) ~= "table" then return tostring(value) end
	local keys, rows = {}, {}
	for key in pairs(value) do table.insert(keys, key) end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for _, key in ipairs(keys) do table.insert(rows, tostring(key) .. "=" .. serialize(value[key])) end
	return "{" .. table.concat(rows, ",") .. "}"
end
local passed = 0
for _, testCase in ipairs(PersistenceSuite.tests) do
	local ok, observable = pcall(testCase.run, $TestSeed)
	if not ok then error("TODO17_LOCAL_TEST_FAILED:" .. testCase.name .. ":" .. tostring(observable)) end
	passed += 1
	print("TODO17_CASE_OK|" .. testCase.class .. "|" .. testCase.name .. "|" .. serialize(observable))
end
print("TODO17_LOCAL_TESTS_OK|" .. tostring(passed))
"@
	try {
		[IO.File]::WriteAllText($bundlePath, $bundle, [Text.UTF8Encoding]::new($false))
		$output = (& $luau $bundlePath 2>&1 | Out-String).Trim()
		if ($LASTEXITCODE -ne 0) { throw "TODO17_LOCAL_LUAU_FAILED: $output" }
		$results = @()
		foreach ($line in ($output -split "`r?`n")) {
			if ($line -notlike "TODO17_CASE_OK|*") { continue }
			$parts = $line.Split('|', 4)
			$results += [ordered]@{ class = $parts[1]; test = $parts[2]; status = "PASS"; observable = $parts[3] }
		}
		if ($results.Count -eq 0 -or $output -notmatch 'TODO17_LOCAL_TESTS_OK') {
			throw "TODO17_LOCAL_RESULT_MISSING"
		}
		return [ordered]@{
			status = "FOOD_CHAIN_TESTS_OK"
			suite = "persistence"
			mode = "all"
			seed = $TestSeed
			testCount = $results.Count
			passed = $results.Count
			failed = 0
			results = $results
			runtime = "luau-cli"
			raw = $output
		}
	} finally {
		if (Test-Path -LiteralPath $bundlePath) { Remove-Item -LiteralPath $bundlePath -Force }
	}
}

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

if (-not $StudioId) {
	$startedAt = [DateTimeOffset]::UtcNow
	$testResult = Invoke-Todo17Local -ProjectRoot $root -TestSeed $Seed
	$localReport = [ordered]@{
		schemaVersion = 1
		status = "PASS"
		mode = $Mode
		suite = "persistence"
		seed = $Seed
		commitSha = $commit
		treeSha = $tree
		placeSha256 = $sha
		placeBytes = $bytes
		players = 0
		runtime = "luau-cli"
		testResult = $testResult
		cleanup = [ordered]@{ temporaryBundleRemoved = $true; processesStarted = 0; remaining = @() }
		startedAt = $startedAt.ToString("o")
		capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
	}
	if ($ReportPath) {
		Write-FoodChainJson -Value $localReport -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO17_REPORT_OUTSIDE_ROOT") -Depth 60
	}
	$localReport | ConvertTo-Json -Depth 60
	return
}

$processName = if ($IsWindows) { "RobloxStudioBeta" } else { "RobloxStudio" }
$baselinePids = @(Get-Process -Name $processName -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
$taskOwnedPids = @()
$launchedStudio = $null
$cleanup = [ordered]@{ requested = @(); forced = @(); remaining = @() }
$registrationAttempts = 0
$report = $null

try {
	if (-not $StudioId) {
		$launch = Get-FoodChainLocalPlaceLaunch -Place $placePath
		$launchedStudio = Start-Process -FilePath $launch.executable -ArgumentList $launch.arguments -PassThru
		$deadline = [DateTimeOffset]::UtcNow.AddSeconds($RegistrationTimeoutSeconds)
		do {
			Start-Sleep -Seconds 2
			$registrationAttempts++
			$currentPids = @(Get-Process -Name $processName -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
			$taskOwnedPids = @($currentPids | Where-Object { $_ -notin $baselinePids })
			try {
				$list = Invoke-Todo17Mcp -Operation ListStudios -TimeoutSeconds 20
				$matches = @($list.studios | Where-Object { $_.name -ceq [IO.Path]::GetFileName($placePath) })
				if ($matches.Count -eq 1) { $StudioId = [string]$matches[0].id }
			} catch {}
		} while (-not $StudioId -and [DateTimeOffset]::UtcNow -lt $deadline)
		if (-not $StudioId) { throw "TODO17_QA_STUDIO_REGISTRATION_TIMEOUT" }
	}

$attestation = "${commit}.${tree}.${sha}.${bytes}"
$testArgs = "todo17:persistence:${Mode}:${Seed}::${commit}:${tree}:${sha}:${bytes}:${attestation}"
$escaped = $testArgs.Replace("\", "\\").Replace('"', '\"')
$code = @"
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(1, "$escaped")
return HttpService:JSONEncode(result)
"@
$startedAt = [DateTimeOffset]::UtcNow
$testResult = Invoke-Todo17Mcp -Operation RunCode -SelectedStudioId $StudioId -Code $code -TimeoutSeconds 300
if ($testResult.status -cne "FOOD_CHAIN_TESTS_OK") {
	throw "TODO17_QA_TESTS_NOT_OK: $($testResult | ConvertTo-Json -Depth 60 -Compress)"
}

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
	testArgs = $testArgs
	studioId = $StudioId
	launchedStudio = $null -ne $launchedStudio
	registrationAttempts = $registrationAttempts
	testResult = $testResult
	startedAt = $startedAt.ToString("o")
	capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
} finally {
	if ($null -ne $launchedStudio) {
		$cleanup.requested = @($taskOwnedPids)
		foreach ($processId in $taskOwnedPids) {
			$owned = Get-Process -Id $processId -ErrorAction SilentlyContinue
			if ($owned) { try { $owned.CloseMainWindow() | Out-Null } catch {} }
		}
		Start-Sleep -Seconds 3
		foreach ($processId in $taskOwnedPids) {
			if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {
				Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
				$cleanup.forced += $processId
			}
		}
		$cleanup.remaining = @($taskOwnedPids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
	}
}
if ($null -eq $report) { throw "TODO17_QA_REPORT_MISSING" }
$report.cleanup = $cleanup
if ($ReportPath) {
	Write-FoodChainJson -Value $report -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO17_REPORT_OUTSIDE_ROOT") -Depth 60
}
$report | ConvertTo-Json -Depth 60
if (@($cleanup.remaining).Count -ne 0) { exit 1 }
