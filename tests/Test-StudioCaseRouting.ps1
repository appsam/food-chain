[CmdletBinding()]
param(
    [string]$ReportPath,
    [switch]$SelectorsOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()
$fixtureRoot = $null

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

function Get-LuaMatchPattern([string]$Source, [string]$VariableName) {
    $line = @($Source -split "`r?`n" | Where-Object { $_ -match "local $VariableName = string\.match\(caseName," })
    if ($line.Count -ne 1) { throw "STUDIO_CASE_ROUTING_SELECTOR_LINE_INVALID:$VariableName" }
    $match = [regex]::Match($line[0], 'string\.match\(caseName, "([^"]+)"\)')
    if (-not $match.Success) { throw "STUDIO_CASE_ROUTING_SELECTOR_PATTERN_INVALID:$VariableName" }
    return $match.Groups[1].Value
}

try {
    $serverSource = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/StudioMultiplayerHarness.server.luau") -Raw
    $clientSource = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/BootstrapClientReady.client.luau") -Raw
    $serverBootstrap = Get-LuaMatchPattern -Source $serverSource -VariableName "isBootstrap"
    $serverFullRound = Get-LuaMatchPattern -Source $serverSource -VariableName "isSharedFullRound"
    $clientPatterns = @([regex]::Matches($clientSource, 'string\.match\(args, "([^"]+)"\)') | ForEach-Object { $_.Groups[1].Value })
    if ($clientPatterns.Count -ne 2) { throw "STUDIO_CASE_ROUTING_CLIENT_SELECTOR_COUNT_INVALID:$($clientPatterns.Count)" }

    $fixtureRoot = Join-Path $root ".tmp/studio-case-routing-$([Guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
    $luauPath = Join-Path $fixtureRoot "selectors.luau"
    $lua = @"
local function serverAccepts(caseName)
    local isBootstrap = string.match(caseName, "$serverBootstrap") ~= nil
    local isSharedFullRound = string.match(caseName, "$serverFullRound") ~= nil
    return isBootstrap or isSharedFullRound
end
local function clientAccepts(args)
    return string.match(args, "$($clientPatterns[0])") ~= nil or string.match(args, "$($clientPatterns[1])") ~= nil
end
local cases = {
    { "bootstrap-6", true },
    { "bootstrap-8", true },
    { "bootstrap-6:missing-ready", true },
    { "task22-round-6", true },
    { "task22-stress-8", true },
    { "task22-contract-1:readiness-contract", true },
    { "task23-round-6", true },
    { "task23-stress-8", true },
    { "task23bootstrap-round-6", false },
    { "F3-round-6", false },
    { "task23-round-six", false },
}
for _, item in cases do
    local name = item[1]
    local expected = item[2]
    local passed = serverAccepts(name) == expected and clientAccepts(name) == expected
    print("STUDIO_CASE_SELECTOR", name, passed)
    if not passed then
        error("STUDIO_CASE_SELECTOR_FAILED:" .. name)
    end
end
"@
    [IO.File]::WriteAllText($luauPath, $lua, [Text.UTF8Encoding]::new($false))
    $luau = (Get-Command "luau" -CommandType Application -ErrorAction Stop).Source
    $selectorOutput = & $luau $luauPath 2>&1
    $selectorExit = $LASTEXITCODE
    Add-Check "shared-server-client-selector-pins-and-rejects-stale-names" ($selectorExit -eq 0) "exit=$selectorExit selectors=$($selectorOutput | Out-String)"

    if (-not $SelectorsOnly) {
    $probePath = Join-Path $fixtureRoot "routing-probe.json"
    $probe = [ordered]@{
        bootstrapCases = @()
        task22Cases = @()
    }
    Write-FoodChainJson -Value $probe -Path $probePath -Depth 10
    $runnerOutput = & (Join-Path $root "scripts/run-studio-multiplayer.ps1") -ContractProbePath $probePath 2>&1
    $runnerExit = $LASTEXITCODE
    $runnerResult = $runnerOutput | Out-String | ConvertFrom-Json -Depth 30
    $routes = @($runnerResult.routingCases)
    $expectedRoutes = @(
        @{ name = "task22-round-6"; expectedCase = "task22-round-6" },
        @{ name = "task22-stress-8"; expectedCase = "task22-stress-8" },
        @{ name = "task23-round-6"; expectedCase = "task23-round-6" },
        @{ name = "task23-stress-8"; expectedCase = "task23-stress-8" },
        @{ name = "task23-bootstrap-round-6"; expectedCase = "task23-round-6" },
        @{ name = "task23-bootstrap-stress-8"; expectedCase = "task23-stress-8" },
        @{ name = "F3-round-6"; expectedCase = "task23-round-6" },
        @{ name = "F3-stress-8"; expectedCase = "task23-stress-8" }
    )
    $routePasses = 0
    $routeObservations = [System.Collections.Generic.List[string]]::new()
    foreach ($expected in $expectedRoutes) {
        $expectedName = [string]$expected["name"]
        $expectedCase = if ($expected.Contains("expectedCase")) { [string]$expected["expectedCase"] } else { "" }
        $matchCount = 0
        foreach ($route in $routes) {
            $routeName = [string]($route.PSObject.Properties["name"].Value)
            $routeCase = [string]($route.PSObject.Properties["case"].Value)
            $matchesName = $routeName -ceq $expectedName
            $matchesCase = ($expectedCase.Length -gt 0) -and ($routeCase -ceq $expectedCase)
            if ($matchesName -and $matchesCase) {
                $matchCount++
            }
        }
        $routeObservations.Add("${expectedName}:$matchCount")
        if ($matchCount -eq 1) { $routePasses++ }
    }
    Add-Check "runner-canonical-full-round-routing" ($runnerExit -eq 0 -and $runnerResult.status -ceq "PASS" -and $routes.Count -eq $expectedRoutes.Count -and $routePasses -eq $expectedRoutes.Count) "exit=$runnerExit matched=$routePasses/$($expectedRoutes.Count) observations=$($routeObservations -join ',') routes=$($routes | ConvertTo-Json -Compress -Depth 10)"
    $invalidLaneOutput = @()
    $invalidLaneError = ""
    try {
        $invalidLaneOutput = @(& (Join-Path $root "scripts/run-studio-multiplayer.ps1") -Place (Join-Path $root "build/food-chain.rbxlx") -Commit ((& git -C $root rev-parse HEAD).Trim()) -Lane "task-23-bootstrap-old" 2>&1)
    } catch {
        $invalidLaneError = $_.Exception.Message
    }
    $invalidLaneExit = $LASTEXITCODE
    $invalidLaneText = (($invalidLaneOutput | Out-String) + $invalidLaneError)
    Add-Check "runner-rejects-unknown-full-round-lane" $invalidLaneText.Contains("STUDIO_QA_WRONG_LANE") "exit=$invalidLaneExit output=$invalidLaneText"
    }
} catch {
    Add-Check "routing-test-execution" $false $_.Exception.Message
} finally {
    $cleanup = [ordered]@{ fixtureRemoved = $false; fixtureRoot = $fixtureRoot }
    if ($fixtureRoot -and (Test-Path -LiteralPath $fixtureRoot)) {
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
        $cleanup.fixtureRemoved = -not (Test-Path -LiteralPath $fixtureRoot)
    } elseif ($fixtureRoot) {
        $cleanup.fixtureRemoved = $true
    }
    $failed = @($checks | Where-Object { -not $_.passed })
    $result = [ordered]@{
        schemaVersion = 1
        status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
        studioCompletion = "NOT_CLAIMED"
        checks = @($checks)
        cleanup = $cleanup
        capturedAt = [DateTimeOffset]::Now.ToString("o")
    }
    if ($ReportPath) {
        Write-FoodChainJson -Value $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "STUDIO_CASE_ROUTING_REPORT_OUTSIDE_ROOT") 30
    }
    $result | ConvertTo-Json -Depth 30
    if ($failed.Count -gt 0) { exit 1 }
}
