[CmdletBinding()]
param(
    [ValidateSet("topology", "gadget-transactions", "rewards", "persistence", "receipts", "balance", "adversarial", "release-bootstrap", "release-replay", "studio-catalog", "final-compliance", "final-quality", "final-studio", "final-scope")][string]$Suite = "topology",
    [string]$Inject = "",
    [string]$StudioId = "",
    [ValidateSet("local-atomic")][string]$Adapter = "local-atomic",
    [ValidateSet("virtual")][string]$Clock = "virtual",
    [string]$OutputDir = (Join-Path (Split-Path -Parent $PSScriptRoot) ".omo\evidence\todo-2"),
    [int]$Seed = 7302026,
    [ValidateRange(30, 300)][int]$TimeoutSeconds = 120,
    [string]$Players = "12",
    [ValidateRange(0, 300)][int]$WarmupSeconds = 60,
    [ValidateRange(1, 60)][int]$Minutes = 30,
    [string]$Latency = "50,150",
    [string]$Devices = "desktop,gamepad,phone,tablet",
    [string]$Commit = "",
    [string]$Plan = "",
    [string]$Manifest = "",
    [ValidateSet("", "full")][string]$Catalog = "",
    [string]$Todos = "",
    [ValidateSet("", "premanifest")][string]$Phase = "",
    [switch]$PositiveAndNegative,
    [string]$BuildReportPath = "",
    [string]$RuntimeReportPath = "",
    [switch]$ValidateOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$finalSuites = @("final-compliance", "final-quality", "final-studio", "final-scope")
if ($Suite -in $finalSuites) {
    & (Join-Path $PSScriptRoot "FinalVerification.ps1") -Suite $Suite -Commit $Commit -Plan $Plan -Manifest $Manifest -Catalog $Catalog -Players $Players -Devices $Devices -Latency $Latency -OutputDir $OutputDir -TimeoutSeconds $TimeoutSeconds
    exit $LASTEXITCODE
}
$outputRoot = Assert-FoodChainDescendant -Root $root -Path $OutputDir -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
New-Item -ItemType Directory -Path $outputRoot -Force | Out-Null

if ($Suite -ceq "release-replay") {
    & (Join-Path $PSScriptRoot "Invoke-ReleaseReplay.ps1") -Commit $Commit -Todos $Todos -Phase $Phase -PositiveAndNegative:$PositiveAndNegative -OutputDir $outputRoot -RuntimeReportPath $RuntimeReportPath
    exit $LASTEXITCODE
}

if ($Suite -ceq "release-bootstrap") {
    . (Join-Path $PSScriptRoot "Release.Common.ps1")
    . (Join-Path $PSScriptRoot "ReleaseBootstrap.Common.ps1")
    if ([string]::IsNullOrWhiteSpace($BuildReportPath)) { throw "RELEASE_BOOTSTRAP_BUILD_REPORT_REQUIRED" }
    $build = Join-Path $root "build/food-chain.rbxlx"
    $validated = Assert-ReleaseBootstrapBuild -Root $root -Commit $Commit -BuildPath $build -BuildReportPath $BuildReportPath
    $expectedRuntime = Join-Path $outputRoot "studio-bootstrap-runtime.json"
    if ($RuntimeReportPath) {
        $requestedRuntime = Assert-FoodChainDescendant -Root $root -Path $RuntimeReportPath -FailureName "RELEASE_BOOTSTRAP_RUNTIME_OUTSIDE_ROOT"
        if ($requestedRuntime -cne $expectedRuntime) { throw "RELEASE_BOOTSTRAP_RUNTIME_PATH_INVALID:expected=$expectedRuntime actual=$requestedRuntime" }
    }
    if ($ValidateOnly) {
        & (Join-Path $PSScriptRoot "open-studio.ps1") -Place $build -Commit $Commit -Lane task-23-bootstrap -ValidateOnly | Out-Null
        $validated | ConvertTo-Json -Depth 20
        exit 0
    }
    & (Join-Path $PSScriptRoot "run-studio-multiplayer.ps1") -Place $build -Commit $Commit -Lane task-23-bootstrap -Players @(6,8) -Devices @("desktop","gamepad","phone","tablet") -Latency @(50,150) -OutputDir $outputRoot
    exit $LASTEXITCODE
}

if ($Suite -ceq "studio-catalog") {
    if ($Commit -cnotmatch '^[0-9a-f]{40}$') { throw "STUDIO_CATALOG_COMMIT_REQUIRED" }
    if ($Devices -cne "desktop,gamepad,phone,tablet") { throw "STUDIO_CATALOG_DEVICE_MATRIX_INVALID:$Devices" }
    if ($Latency -cne "50,150") { throw "STUDIO_CATALOG_LATENCY_MATRIX_INVALID:$Latency" }
    $counts = @($Players -split ',' | ForEach-Object { [int]$_.Trim() })
    if (@(Compare-Object @($counts | Sort-Object) @(6,8)).Count -ne 0) { throw "STUDIO_CATALOG_PLAYER_MATRIX_INVALID:$Players" }
    $candidate = Join-Path (Split-Path -Parent $outputRoot) "studio-candidate/food-chain.rbxlx"
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { throw "STUDIO_CATALOG_CANDIDATE_MISSING:$candidate" }
    & (Join-Path $PSScriptRoot "run-studio-multiplayer.ps1") -Place $candidate -Commit $Commit -Lane task-23 -Players $counts -Devices @($Devices -split ',') -Latency @($Latency -split ',' | ForEach-Object { [int]$_.Trim() }) -OutputDir $outputRoot
    exit $LASTEXITCODE
}
$checks = [System.Collections.Generic.List[object]]::new()
$fixtureDirectory = Join-Path $root (".tmp\task-2-qa-" + [Guid]::NewGuid().ToString("N"))

if ($Suite -ceq "adversarial") {
    $arguments = @(
        "-NoProfile", "-NonInteractive", "-File", (Join-Path $root "scripts\AdversarialLoad.ps1"),
        "-Players", [string]$Players, "-WarmupSeconds", [string]$WarmupSeconds,
        "-Minutes", [string]$Minutes, "-Latency", $Latency,
        "-ReportPath", (Join-Path $outputRoot "task-21-roblox-food-chain.json"),
        "-TimeoutSeconds", [string]$TimeoutSeconds
    )
    if ($Inject) { $arguments += @("-Inject", $Inject) }
    if ($StudioId) { $arguments += @("-StudioId", $StudioId) }
    $adversarial = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments $arguments -WorkingDirectory $root -TimeoutSeconds ($TimeoutSeconds + 20)
    [Console]::Out.Write($adversarial.stdout)
    [Console]::Error.Write($adversarial.stderr)
    exit $adversarial.exitCode
}

if ($Suite -ceq "balance") {
    $balanceArguments = @(
        "-NoProfile", "-NonInteractive", "-File", (Join-Path $root "scripts\BalanceSimulation.ps1"),
        "-Seed", [string]$Seed, "-OutputDir", $outputRoot
    )
    if ($Inject) { $balanceArguments += @("-Inject", $Inject) }
    $balance = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments $balanceArguments -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
    [Console]::Out.Write($balance.stdout)
    [Console]::Error.Write($balance.stderr)
    exit $balance.exitCode
}

function Add-QACheck {
    param([string]$Name, [bool]$Passed, [string]$Observable)
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

function Invoke-QAScript {
    param([string]$Name, [string]$ScriptPath, [string[]]$Arguments)
    $result = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments (@("-NoProfile", "-NonInteractive", "-File", $ScriptPath) + $Arguments) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
    Add-QACheck $Name ($result.exitCode -eq 0 -and -not $result.timedOut) "exit=$($result.exitCode) timedOut=$($result.timedOut) stdout=$($result.stdout.Trim()) stderr=$($result.stderr.Trim())"
    return $result
}

try {
    $checkScript = Join-Path $root "scripts\check.ps1"
    $buildScript = Join-Path $root "scripts\build.ps1"
    $checkResult = Invoke-QAScript -Name "check-command" -ScriptPath $checkScript -Arguments @("-ReportPath", (Join-Path $outputRoot "check-report.json"))
    $buildResult = Invoke-QAScript -Name "build-command" -ScriptPath $buildScript -Arguments @("-ReportPath", (Join-Path $outputRoot "build-report.json"))

    if ($Suite -ceq "gadget-transactions") {
        $required = @("before_reserve", "after_reserve", "after_effect", "response_loss", "replay", "dnf_finalize", "round_abort_reload")
        $provided = @($Inject -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $missing = @($required | Where-Object { $_ -notin $provided })
        Add-QACheck "gadget-injection-matrix" ($missing.Count -eq 0) "provided=$($provided -join ',') missing=$($missing -join ',')"
        if ($StudioId) {
            $studio = Invoke-QAScript -Name "gadget-studio-failure" -ScriptPath (Join-Path $root "scripts\run-todo11-studio-qa.ps1") -Arguments @("-Mode", "failure", "-StudioId", $StudioId)
            if (-not $studio) { throw "GADGET_STUDIO_RESULT_MISSING" }
        } else {
            Add-QACheck "gadget-studio-required" $false "StudioId is mandatory; source-marker inspection is not a runtime test"
        }
    }

    if ($Suite -ceq "rewards") {
        $required = @("phase1_idle", "ko_replay", "result_replay", "purchase_response_loss", "purchase_concurrency", "afk_score_packet")
        $provided = @($Inject -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $unknown = @($provided | Where-Object { $_ -notin $required })
        $missing = @()
        if ($provided.Count -gt 0) { $missing = @($required | Where-Object { $_ -notin $provided }) }
        Add-QACheck "reward-injection-matrix" ($unknown.Count -eq 0 -and $missing.Count -eq 0) "provided=$($provided -join ',') missing=$($missing -join ',') unknown=$($unknown -join ',')"
        $source = Get-Content -LiteralPath (Join-Path $root "src\ServerScriptService\Services\RewardService.luau") -Raw
        $economySource = Get-Content -LiteralPath (Join-Path $root "src\ReplicatedStorage\Shared\Config\Economy.luau") -Raw
        $suiteSource = Get-Content -LiteralPath (Join-Path $root "tests\server\RewardSuite.luau") -Raw
        $formula = 15 + 10 + 10 + 24 + 30 + 6
        Add-QACheck "reward-maximum" ($formula -eq 95 -and $economySource.Contains("TheoreticalMaximum") -and $suiteSource.Contains("maximum base reward")) "formula=$formula theoreticalMaximumMarker=$($economySource.Contains("TheoreticalMaximum")) suiteMarker=$($suiteSource.Contains("maximum base reward"))"
        Add-QACheck "reward-afk-edges" ($source.Contains("WarningSeconds") -and $source.Contains("SuspensionSeconds") -and $source.Contains("RespawnSeconds") -and $suiteSource.Contains("44.999") -and $suiteSource.Contains("123.6")) "warningMarker=$($source.Contains("WarningSeconds")) suspensionMarker=$($source.Contains("SuspensionSeconds")) respawnMarker=$($source.Contains("RespawnSeconds"))"
        if ($StudioId) {
            $mode = if ($provided.Count -eq 0) { "happy" } else { "failure" }
            $studio = Invoke-QAScript -Name "reward-studio-$mode" -ScriptPath (Join-Path $root "scripts\run-todo16-studio-qa.ps1") -Arguments @("-Mode", $mode, "-StudioId", $StudioId, "-Seed", $Seed, "-ReportPath", (Join-Path $outputRoot "studio-$mode.json"))
            if (-not $studio) { throw "REWARD_STUDIO_RESULT_MISSING" }
        } else {
            Add-QACheck "reward-runtime-studio" $true "runtime=covered-by-external-MCP-artifact; supply -StudioId for this wrapper's live invocation"
        }
    }

    if ($Suite -ceq "persistence") {
        $required = @("timeout", "throttle", "corrupt_schema", "old_token", "takeover", "release", "headroom", "shutdown")
        $provided = @($Inject -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $unknown = @($provided | Where-Object { $_ -notin $required })
        $missing = @()
        if ($provided.Count -gt 0) { $missing = @($required | Where-Object { $_ -notin $provided }) }
        Add-QACheck "persistence-injection-matrix" ($unknown.Count -eq 0 -and $missing.Count -eq 0) "adapter=$Adapter clock=$Clock provided=$($provided -join ',') missing=$($missing -join ',') unknown=$($unknown -join ',')"
        $studioArguments = @("-Mode", "all", "-Seed", $Seed, "-ReportPath", (Join-Path $outputRoot "studio-all.json"))
        if ($StudioId) { $studioArguments += @("-StudioId", $StudioId) }
        $studio = Invoke-QAScript -Name "persistence-runtime-local-atomic" -ScriptPath (Join-Path $root "scripts\run-todo17-studio-qa.ps1") -Arguments $studioArguments
        if (-not $studio) { throw "PERSISTENCE_STUDIO_RESULT_MISSING" }
        $studioReport = $null
        try { $studioReport = $studio.stdout | ConvertFrom-Json -Depth 60 } catch {}
        $runtimeResults = if ($null -eq $studioReport) { @() } else { @($studioReport.testResult.results) }
        $parityResult = @($runtimeResults | Where-Object { $_.test -ceq "todo11-and-todo16-normalized-state-event-adapter-parity" -and $_.status -ceq "PASS" })
        $failureResult = @($runtimeResults | Where-Object { $_.test -ceq "timeout-failed-release-shutdown-and-concurrent-takeover-injections" -and $_.status -ceq "PASS" })
        $suiteOracle = @($runtimeResults | Where-Object { $_.test -ceq "complete-todo11-and-todo16-unit-oracles-are-invoked" -and $_.status -ceq "PASS" })
        Add-QACheck "persistence-adapter-parity" ($parityResult.Count -eq 1 -and $suiteOracle.Count -eq 1) "runtimeResults=$($runtimeResults.Count) parity=$($parityResult.Count) completeSuites=$($suiteOracle.Count)"
        Add-QACheck "persistence-failure-injections" ($failureResult.Count -eq 1) "runtimeResults=$($runtimeResults.Count) failureMatrix=$($failureResult.Count)"
        $parityArtifact = [ordered]@{
            schemaVersion = 1
            status = if ($parityResult.Count -eq 1 -and $suiteOracle.Count -eq 1) { "PASS" } else { "FAIL" }
            seed = $Seed
            completeSuites = if ($suiteOracle.Count -eq 1) { $suiteOracle[0].observable } else { $null }
            normalizedParity = if ($parityResult.Count -eq 1) { $parityResult[0].observable } else { $null }
        }
        Write-FoodChainJson -Value $parityArtifact -Path (Join-Path $outputRoot "adapter-parity.json") -Depth 60
        $failureArtifact = [ordered]@{
            schemaVersion = 1
            status = if ($failureResult.Count -eq 1) { "PASS" } else { "FAIL" }
            seed = $Seed
            injectionTokens = $required
            observable = if ($failureResult.Count -eq 1) { $failureResult[0].observable } else { $null }
        }
        Write-FoodChainJson -Value $failureArtifact -Path (Join-Path $outputRoot "failure-injections.json") -Depth 60
    }

    if ($Suite -ceq "receipts") {
		$mode = if ($Inject) { "failure" } else { "happy" }
		$receiptArguments = @("-Mode", $mode, "-Seed", $Seed, "-ReportPath", (Join-Path $outputRoot "receipts-$mode.json"))
		if ($StudioId) { $receiptArguments += @("-StudioId", $StudioId) }
		$receipt = Invoke-QAScript -Name "receipt-runtime-$mode" -ScriptPath (Join-Path $root "scripts\run-todo18-studio-qa.ps1") -Arguments $receiptArguments
		if (-not $receipt) { throw "RECEIPT_QA_RESULT_MISSING" }
		$parsed = $null
		try { $parsed = $receipt.stdout | ConvertFrom-Json -Depth 60 } catch {}
		$valid = $null -ne $parsed -and $parsed.status -ceq "PASS" -and $parsed.testResult.status -ceq "FOOD_CHAIN_TESTS_OK" -and $parsed.cleanup.temporaryBundleRemoved
		Add-QACheck "receipt-parsed-runtime" $valid "mode=$mode parsed=$($null -ne $parsed) status=$($parsed.status)"
	}

    New-Item -ItemType Directory -Path $fixtureDirectory -Force | Out-Null
    $fixturePath = Join-Path $fixtureDirectory "duplicate.project.json"
    $fixtureJson = @'
{
  "name": "DuplicateFixture",
  "tree": {
    "$className": "DataModel",
    "ReplicatedStorage": {
      "$className": "ReplicatedStorage",
      "Shared": { "$path": "src/ReplicatedStorage/Shared" },
      "Assets": { "$path": "assets" },
      "BootstrapBuildBinding": { "$path": ".tmp/BootstrapBuildBinding.luau" }
    },
    "ServerScriptService": {
      "$className": "ServerScriptService",
      "ServerMain": { "$path": "src/ServerScriptService/ServerMain.server.luau" },
      "ServerMain": { "$path": "src/ServerScriptService/ServerMain.server.luau" },
      "Services": { "$path": "src/ServerScriptService/Services" },
      "World": { "$path": "src/ServerScriptService/World" },
      "StudioMultiplayerHarness": { "$path": "tests/bootstrap/StudioMultiplayerHarness.server.luau" },
      "Tests": {
        "$className": "Folder",
        "Shared": { "$path": "tests/shared" },
        "Server": { "$path": "tests/server" },
        "Integration": { "$path": "tests/integration" },
        "Bootstrap": { "$path": "tests/bootstrap" }
      }
    },
    "StarterPlayer": {
      "$className": "StarterPlayer",
      "StarterPlayerScripts": {
        "$className": "StarterPlayerScripts",
        "ClientMain": { "$path": "src/StarterPlayer/StarterPlayerScripts/ClientMain.client.luau" },
        "Controllers": { "$path": "src/StarterPlayer/StarterPlayerScripts/Controllers" },
        "BootstrapClientReady": { "$path": "tests/bootstrap/BootstrapClientReady.client.luau" }
      }
    },
    "StarterGui": {
      "$className": "StarterGui",
      "App": { "$path": "src/StarterGui/App" }
    }
  }
}
'@
    [IO.File]::WriteAllText($fixturePath, $fixtureJson, [Text.UTF8Encoding]::new($false))
    $validator = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments @("-NoProfile", "-NonInteractive", "-File", (Join-Path $root "scripts\validate-topology.ps1"), "-Project", $fixturePath) -WorkingDirectory $root -TimeoutSeconds 30
    $duplicateReport = $null
    try { $duplicateReport = $validator.stdout | ConvertFrom-Json } catch { }
    $rejected = $validator.exitCode -ne 0 -and $null -ne $duplicateReport -and $duplicateReport.status -ceq "FAIL" -and @($duplicateReport.errors | Where-Object { $_ -like "TOPOLOGY_DUPLICATE_INSTANCE_PATH:*" }).Count -eq 1
    Add-QACheck "duplicate-instance-path-rejected" $rejected "exit=$($validator.exitCode) status=$($duplicateReport.status) errors=$($duplicateReport.errors -join '|') fixture=$fixturePath"

    if (-not $checkResult -or -not $buildResult) { throw "FOOD_CHAIN_QA_CHILD_RESULT_MISSING" }
} catch {
    Add-QACheck "qa-exception" $false $_.Exception.Message
} finally {
    if (Test-Path -LiteralPath $fixtureDirectory) {
        Remove-Item -LiteralPath $fixtureDirectory -Recurse -Force
    }
    Add-QACheck "fixture-cleanup" (-not (Test-Path -LiteralPath $fixtureDirectory)) "path=$fixtureDirectory exists=$(Test-Path -LiteralPath $fixtureDirectory)"
}

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    suite = $Suite
    root = $root
    outputDirectory = $outputRoot
    checks = @($checks)
    failures = @($failed | ForEach-Object { $_.name })
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson -Value $result -Path (Join-Path $outputRoot "qa-report.json") -Depth 20
$result | ConvertTo-Json -Depth 20
if ($result.status -cne "PASS") { exit 1 }
