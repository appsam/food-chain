[CmdletBinding()]
param(
    [ValidateSet("topology")][string]$Suite = "topology",
    [string]$OutputDir = (Join-Path (Split-Path -Parent $PSScriptRoot) ".omo\evidence\todo-2"),
    [ValidateRange(30, 300)][int]$TimeoutSeconds = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$outputRoot = Assert-FoodChainDescendant -Root $root -Path $OutputDir -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
New-Item -ItemType Directory -Path $outputRoot -Force | Out-Null
$checks = [System.Collections.Generic.List[object]]::new()
$fixtureDirectory = Join-Path $root (".tmp\task-2-qa-" + [Guid]::NewGuid().ToString("N"))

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
