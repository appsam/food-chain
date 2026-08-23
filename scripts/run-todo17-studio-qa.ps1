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
