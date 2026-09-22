[CmdletBinding()]
param(
    [string]$ReportPath,
    [switch]$PinOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

$runner = Get-Content -LiteralPath (Join-Path $root "tests/TestRunner.server.luau") -Raw
$prefixes = @("todo7:", "todo9:", "todo10:", "todo11:", "todo12:", "todo13:", "todo14:", "todo23:")
$missingPrefixes = @($prefixes | Where-Object { -not $runner.Contains('string.sub(rawArgs, 1, ' + $(if ($_.Length -eq 6) { '6' } else { '7' }) + ') ~= "' + $_ + '"') })
Add-Check "pin-test-runner-feature-prefixes" ($missingPrefixes.Count -eq 0) "missing=$($missingPrefixes -join ',')"

$selectionTokens = @(
    '(requestedMode == "all" or requestedMode == testCase.class)',
    'requestedTest == testCase.name',
    'pcall(testCase.run, seed)',
    'StudioTestService:EndTest(report)'
)
$missingSelectionTokens = @($selectionTokens | Where-Object { -not $runner.Contains($_) })
Add-Check "pin-class-exact-test-and-terminal-selection" ($missingSelectionTokens.Count -eq 0) "missing=$($missingSelectionTokens -join ',')"

if (-not $PinOnly) {
    $fixtureRoot = Join-Path $root ".tmp/studio-catalog-routing-$([Guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
    try {
    function Get-SelectorFunction([string]$Source) {
        $start = $Source.IndexOf('local function selectedByNonStudioMatrix(testName: string): boolean', [StringComparison]::Ordinal)
        $finish = $Source.IndexOf('local function finishEarly(reason: string)', $start, [StringComparison]::Ordinal)
        if ($start -lt 0 -or $finish -le $start) { throw "STUDIO_CATALOG_SELECTOR_SOURCE_INVALID" }
        return $Source.Substring($start, $finish - $start)
    }
    function Invoke-SelectorFixture([string]$Name, [string]$SelectorSource, [string]$CatalogExpected) {
        $path = Join-Path $fixtureRoot "$Name.luau"
        $source = @"
local StudioCatalogRouting = require("../../src/ReplicatedStorage/Shared/Net/StudioCatalogRouting")
$SelectorSource
local cases = {
    { name = "ordinary-happy", class = "happy" },
    { name = "ordinary-failure", class = "failure" },
    { name = "studio-shortened-happy-round-traverses-normal-edges-once", class = "happy" },
    { name = "model-atomic-race-and-replacement-drop-regression", class = "happy" },
}
local function selected(rawArgs)
    local parts = string.split(rawArgs, ":")
    requestedSuite = parts[2] or "all"
    requestedMode = parts[3] or "all"
    requestedTest = parts[5]
    nonStudioRoundMatrix = requestedSuite == "round" and requestedTest == "nonstudio"
    nonStudioSpawnMatrix = requestedSuite == "spawn" and requestedTest == "nonstudio"
    nonStudioCraftingMatrix = requestedSuite == "crafting" and requestedTest == "nonstudio"
    nonStudioCombatMatrix = requestedSuite == "combat" and requestedTest == "nonstudio"
    nonStudioMatchMatrix = requestedSuite == "match" and requestedTest == "nonstudio"
    releaseCatalogMatrix = requestedSuite == "all" and requestedTest == "catalog"
    local names = {}
    for _, testCase in cases do
        if (requestedMode == "all" or requestedMode == testCase.class) and (
            requestedTest == nil or requestedTest == "" or requestedTest == testCase.name or selectedByNonStudioMatrix(testCase.name)
        ) then
            table.insert(names, testCase.name)
        end
    end
    return table.concat(names, ",")
end
local function equal(actual, expected, label)
    if actual ~= expected then error(label .. ": expected=" .. expected .. " actual=" .. actual) end
end
equal(selected("todo3:all:happy:1:ordinary-happy"), "ordinary-happy", "exact happy")
equal(selected("todo3:all:failure:1:ordinary-happy"), "", "class mismatch")
equal(selected("todo3:all:all:1:ordinary-failure"), "ordinary-failure", "exact all mode")
equal(selected("todo23:all:all:1:catalog"), "$CatalogExpected", "catalog selection")
print("STUDIO_CATALOG_SELECTOR_$($Name.ToUpperInvariant())", selected("todo3:all:happy:1:ordinary-happy"), selected("todo23:all:all:1:catalog"))
"@
        [IO.File]::WriteAllText($path, $source, [Text.UTF8Encoding]::new($false))
        $result = @(& (Get-Command "luau" -CommandType Application -ErrorAction Stop).Source $path 2>&1)
        return [ordered]@{ exitCode = $LASTEXITCODE; output = ($result | Out-String).Trim() }
    }

    $baseRunner = (& git -C $root show "a5f253ffe4ef5b7f964262d1d80bd3339b99a619:tests/TestRunner.server.luau" | Out-String)
    if ($LASTEXITCODE -ne 0) { throw "STUDIO_CATALOG_BASE_RUNNER_MISSING" }
    $baseSelector = Invoke-SelectorFixture -Name "base" -SelectorSource (Get-SelectorFunction $baseRunner) -CatalogExpected "ordinary-happy,ordinary-failure,model-atomic-race-and-replacement-drop-regression"
    $currentSelector = Invoke-SelectorFixture -Name "current" -SelectorSource (Get-SelectorFunction $runner) -CatalogExpected "ordinary-happy,ordinary-failure"
    Add-Check "pin-base-and-current-ordinary-selection-behavior" ($baseSelector.exitCode -eq 0 -and $currentSelector.exitCode -eq 0) "base=$($baseSelector.output) current=$($currentSelector.output)"

    $gadgetClient = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo11GadgetStudioClient.client.luau") -Raw
    $spawnClient = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo8SpawnStudioClient.client.luau") -Raw
    $roundClient = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo7RoundStudioClient.client.luau") -Raw
    $inventoryClient = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo9InventoryStudioClient.client.luau") -Raw
    $craftClient = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo10CraftingStudioClient.client.luau") -Raw
    $combatClient = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo12CombatStudioClient.client.luau") -Raw
    $gadgetPrefixMatch = [regex]::Match($gadgetClient, 'string\.sub\(args, 1, 7\) ~= "([^"]+)"')
    $spawnPrefixMatch = [regex]::Match($spawnClient, 'string\.find\(rawArgs, "([^"]+)"')
    $roundPrefixMatch = [regex]::Match($roundClient, 'string\.find\(rawArgs, "([^"]+)", 1, true\)')
    $roundTestMatch = [regex]::Match($roundClient, 'string\.find\(rawArgs, "(studio-[^"]+)", 1, true\)')
    $inventoryPrefixMatch = [regex]::Match($inventoryClient, 'string\.sub\(rawArgs, 1, 16\) ~= "([^"]+)"')
    $craftPrefixMatch = [regex]::Match($craftClient, 'string\.sub\(args, 1, 7\) ~= "([^"]+)"')
    $combatPrefixMatch = [regex]::Match($combatClient, 'string\.sub\(args, 1, 7\) ~= "([^"]+)"')
    if (@($gadgetPrefixMatch, $spawnPrefixMatch, $roundPrefixMatch, $roundTestMatch, $inventoryPrefixMatch, $craftPrefixMatch, $combatPrefixMatch | Where-Object { -not $_.Success }).Count -gt 0) { throw "STUDIO_CATALOG_CLIENT_SELECTOR_SOURCE_INVALID" }
    $clientFixturePath = Join-Path $fixtureRoot "client-selectors.luau"
    $clientFixture = @"
local function gadgetAccepts(args)
    if type(args) ~= "string" or string.sub(args, 1, 7) ~= "$($gadgetPrefixMatch.Groups[1].Value)" then return false end
    local mode = string.split(args, ":")[3]
    return mode == "happy" or mode == "failure"
end
local function spawnAccepts(args)
    return type(args) == "string" and string.find(args, "$($spawnPrefixMatch.Groups[1].Value)", 1, true) ~= nil
end
local function roundAccepts(args)
    return type(args) == "string" and string.find(args, "$($roundPrefixMatch.Groups[1].Value)", 1, true) ~= nil and string.find(args, "$($roundTestMatch.Groups[1].Value)", 1, true) ~= nil
end
local function inventoryAccepts(args)
    return type(args) == "string" and string.sub(args, 1, 16) == "$($inventoryPrefixMatch.Groups[1].Value)"
end
local function craftAccepts(args)
    return type(args) == "string" and string.sub(args, 1, 7) == "$($craftPrefixMatch.Groups[1].Value)"
end
local function combatAccepts(args)
    return type(args) == "string" and string.sub(args, 1, 7) == "$($combatPrefixMatch.Groups[1].Value)"
end
assert(gadgetAccepts("todo11:gadget-transactions:happy:1:test"))
assert(gadgetAccepts("todo11:gadget-transactions:failure:1:test"))
assert(not gadgetAccepts("todo11:gadget-transactions:all:1:test"))
assert(not gadgetAccepts("todo23:gadget-transactions:happy:1:test"))
assert(spawnAccepts("todo7:spawn:happy:1:test"))
assert(spawnAccepts("todo7:spawn:failure:1:test"))
assert(not spawnAccepts("todo7:round:happy:1:test"))
assert(not spawnAccepts("todo23:spawn:happy:1:test"))
assert(roundAccepts("todo7:round:failure:1:studio-forged-intents-and-transition-drop-recover"))
assert(not roundAccepts("todo7:round:failure:1:other"))
assert(inventoryAccepts("todo9:inventory:happy:1:test"))
assert(not inventoryAccepts("todo23:inventory:happy:1:test"))
assert(craftAccepts("todo10:crafting:happy:1:test"))
assert(not craftAccepts("todo23:crafting:happy:1:test"))
assert(combatAccepts("todo12:combat:happy:1:test"))
assert(not combatAccepts("todo23:combat:happy:1:test"))
print("STUDIO_CATALOG_CLIENT_SELECTORS_GREEN", "todo7round/spawn", "todo9/10/11/12", "todo23=reject")
"@
    [IO.File]::WriteAllText($clientFixturePath, $clientFixture, [Text.UTF8Encoding]::new($false))
    $clientOutput = @(& (Get-Command "luau" -CommandType Application -ErrorAction Stop).Source $clientFixturePath 2>&1)
    $clientExit = $LASTEXITCODE
    Add-Check "client-helper-selector-behavior" ($clientExit -eq 0) "exit=$clientExit output=$(($clientOutput | Out-String).Trim())"

    $luau = (Get-Command "luau" -CommandType Application -ErrorAction Stop).Source
    $spec = Join-Path $root "tests/bootstrap/StudioCatalogRouting.spec.luau"
    $output = @(& $luau $spec 2>&1)
    $exitCode = $LASTEXITCODE
    Add-Check "catalog-routing-luau-seam" ($exitCode -eq 0 -and ($output | Out-String).Contains("STUDIO_CATALOG_ROUTING_GREEN")) "exit=$exitCode output=$($output | Out-String)"

    $routingPath = Join-Path $root "src/ReplicatedStorage/Shared/Net/StudioCatalogRouting.luau"
    $routing = Get-Content -LiteralPath $routingPath -Raw
    $routeMatches = @([regex]::Matches($routing, 'route\(\s*"([^"]+)",\s*(\d+),\s*"(todo\d+)",\s*"([^"]+)",\s*"(happy|failure)"'))
    $catalogSource = @(
        Get-ChildItem -LiteralPath (Join-Path $root "tests/round"), (Join-Path $root "tests/spawn"), (Join-Path $root "tests/inventory"), (Join-Path $root "tests/gadgets"), (Join-Path $root "tests/combat"), (Join-Path $root "tests/match"), (Join-Path $root "tests/active"), (Join-Path $root "tests/security") -File -Filter "*.luau"
        | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }
    ) -join "`n"
    $missingCases = [System.Collections.Generic.List[string]]::new()
    $duplicateCases = [System.Collections.Generic.List[string]]::new()
    $seenRoutes = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($match in $routeMatches) {
        $testName = $match.Groups[1].Value
        if (-not $seenRoutes.Add($testName)) { $duplicateCases.Add($testName) }
        $actualCount = [regex]::Matches($catalogSource, 'name\s*=\s*"' + [regex]::Escape($testName) + '"').Count
        if ($actualCount -eq 0) { $missingCases.Add($testName) }
        if ($actualCount -gt 1) { $duplicateCases.Add("${testName}:$actualCount") }
    }
    Add-Check "all-routed-cases-exist-once-in-real-catalog" ($routeMatches.Count -gt 0 -and $missingCases.Count -eq 0 -and $duplicateCases.Count -eq 0) "routes=$($routeMatches.Count) missing=$($missingCases -join ',') duplicates=$($duplicateCases -join ',')"

    $runnerUsesRouting = $runner.Contains('StudioCatalogRouting.isOneClientCatalogTest(testName)') -and
        $runner.Contains('StudioCatalogRouting.matches(')
    Add-Check "one-client-selector-uses-complete-route-definition" $runnerUsesRouting "sharedSelector=$($runner.Contains('StudioCatalogRouting.isOneClientCatalogTest(testName)'))"

    $clientSources = [ordered]@{
        todo7round = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo7RoundStudioClient.client.luau") -Raw
        todo7spawn = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo8SpawnStudioClient.client.luau") -Raw
        todo9 = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo9InventoryStudioClient.client.luau") -Raw
        todo10 = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo10CraftingStudioClient.client.luau") -Raw
        todo11 = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo11GadgetStudioClient.client.luau") -Raw
        todo12 = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo12CombatStudioClient.client.luau") -Raw
        todo14 = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo14ActiveStudioClient.client.luau") -Raw
    }
    $callbackTokens = [ordered]@{
        todo7round = "FoodChainTodo7FailureReady"
        todo7spawn = "FoodChainTodo8ClientReady"
        todo9 = "FoodChainTodo9InventoryClientCommand"
        todo10 = "FoodChainTodo10CraftCommand"
        todo11 = "FoodChainGadgetClientReady"
        todo12 = "FoodChainCombatClientReady"
        todo14 = "Todo14ActiveIngressNonce"
    }
    $helperFailures = [System.Collections.Generic.List[string]]::new()
    foreach ($match in $routeMatches) {
        $testName = $match.Groups[1].Value
        $players = [int]$match.Groups[2].Value
        $prefix = $match.Groups[3].Value
        $suite = $match.Groups[4].Value
        $mode = $match.Groups[5].Value
        if (-not $runner.Contains('"' + $prefix + ':"')) { $helperFailures.Add("${testName}:server-prefix") }
        if ($prefix -eq "todo23") {
            foreach ($clientKey in @("todo7round", "todo7spawn", "todo9", "todo10", "todo11", "todo12")) {
                if ([string]$clientSources[$clientKey] -match 'todo23:') { $helperFailures.Add("${testName}:unexpected-helper=$clientKey") }
            }
        } else {
            $clientKey = if ($prefix -eq "todo7") { "todo7$suite" } else { $prefix }
            $client = [string]$clientSources[$clientKey]
            $callback = [string]$callbackTokens[$clientKey]
            if ([string]::IsNullOrEmpty($client) -or [string]::IsNullOrEmpty($callback) -or -not $client.Contains($callback)) {
                $helperFailures.Add("${testName}:callback=$clientKey/$callback")
            }
            if ($prefix -ne "todo14" -and -not $client.Contains($prefix + ':')) { $helperFailures.Add("${testName}:client-prefix") }
        }
        if ($players -notin @(1, 2, 4, 6)) { $helperFailures.Add("${testName}:players=$players") }
        if ($suite.Length -eq 0 -or $mode -notin @("happy", "failure")) { $helperFailures.Add("${testName}:route-shape") }
    }
    Add-Check "each-route-uses-required-callback-or-helperless-prefix" ($helperFailures.Count -eq 0) "routes=$($routeMatches.Count) failures=$($helperFailures -join ',')"

    $probePath = Join-Path $fixtureRoot "runner-probe.json"
    [IO.File]::WriteAllText($probePath, '{"bootstrapCases":[],"task22Cases":[]}', [Text.UTF8Encoding]::new($false))
    $probeOutput = @(& (Join-Path $root "scripts/run-studio-multiplayer.ps1") -ContractProbePath $probePath 2>&1)
    $probeExit = $LASTEXITCODE
    $probeResult = ($probeOutput | Out-String) | ConvertFrom-Json -Depth 40
    $runnerRoutes = @($probeResult.catalogRoutes)
    $runnerLaunches = @($probeResult.catalogLaunches)
    $launchFailures = [System.Collections.Generic.List[string]]::new()
    foreach ($match in $routeMatches) {
        $testName = $match.Groups[1].Value
        $route = @($runnerRoutes | Where-Object { $_.test -ceq $testName })
        $launches = @($runnerLaunches | Where-Object { $_.test -ceq $testName })
        if ($route.Count -ne 1 -or $launches.Count -lt 1) { $launchFailures.Add("${testName}:route=$($route.Count)/launch=$($launches.Count)"); continue }
        foreach ($launch in $launches) {
            $parts = @(([string]$launch.argument).Split(':'))
            if ($parts.Count -lt 10 -or $parts[0] -cne $match.Groups[3].Value -or $parts[1] -cne $match.Groups[4].Value -or
                $parts[2] -cne $match.Groups[5].Value -or $parts[4] -cne $testName -or [int]$launch.players -ne [int]$match.Groups[2].Value) {
                $launchFailures.Add("${testName}:argument-or-player-mismatch")
            }
        }
    }
    Add-Check "runner-builds-unique-exact-n-targeted-launches" ($probeExit -eq 0 -and $probeResult.status -ceq "PASS" -and [int]$probeResult.catalogRoutingSchema -eq 1 -and $runnerRoutes.Count -eq $routeMatches.Count -and $launchFailures.Count -eq 0) "exit=$probeExit schema=$($probeResult.catalogRoutingSchema) routes=$($runnerRoutes.Count) launches=$($runnerLaunches.Count) failures=$($launchFailures -join ',')"
    } finally {
        if (Test-Path -LiteralPath $fixtureRoot) { Remove-Item -LiteralPath $fixtureRoot -Recurse -Force }
        Add-Check "routing-fixture-cleanup" (-not (Test-Path -LiteralPath $fixtureRoot)) "removed=$(-not (Test-Path -LiteralPath $fixtureRoot))"
    }
}

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    checks = @($checks)
    cleanup = [ordered]@{ temporaryArtifacts = 0 }
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "STUDIO_CATALOG_ROUTING_REPORT_OUTSIDE_ROOT") -Depth 20
}
$result | ConvertTo-Json -Depth 20
if ($failed.Count -gt 0) { exit 1 }
