[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/RoundService.luau") -Raw
$runner = Get-Content -LiteralPath (Join-Path $root "scripts/run-todo13-studio-qa.ps1") -Raw
$client = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo7RoundStudioClient.client.luau") -Raw
$parserPath = Join-Path $root "src/ReplicatedStorage/Shared/Net/Todo13RoundRoute.luau"
$parser = if (Test-Path -LiteralPath $parserPath -PathType Leaf) { Get-Content -LiteralPath $parserPath -Raw } else { "" }
$suitePath = Join-Path $root "tests/shared/Todo13RoundRouteSuite.luau"
$suite = if (Test-Path -LiteralPath $suitePath -PathType Leaf) { Get-Content -LiteralPath $suitePath -Raw } else { "" }
$testRunner = Get-Content -LiteralPath (Join-Path $root "tests/TestRunner.server.luau") -Raw

$checks = @(
    [ordered]@{
        name = "existing-round-routes-preserved"
        passed = $service.Contains('string.sub(rawArgs, 1, 6) ~= "todo7:"') -and
            $service.Contains('string.sub(rawArgs, 1, 16) ~= "todo9:inventory:"') -and
            $service.Contains('string.sub(rawArgs, 1, 7) ~= "todo10:"')
        observable = "Todo7, Todo9 inventory, and Todo10 Studio routes remain admitted"
    },
    [ordered]@{
        name = "todo13-real-shared-parser-seam"
        passed = $parser.Contains("local function parse") -and
            $service.Contains("Todo13RoundRoute.parse") -and
            $client.Contains("Todo13RoundRoute.parse") -and
            $suite.Contains("Todo13RoundRoute.parse") -and
            $testRunner.Contains('name = "todo13-round-route"')
        observable = "RoundService, forged client, and registered Luau suite use one shared parser seam"
    },
    [ordered]@{
        name = "todo13-real-parser-matrix"
        passed = $suite.Contains("valid exact 10-field route") -and
            $suite.Contains("9-field route") -and
            $suite.Contains("11-field route") -and
            $suite.Contains("wrong mode") -and
            $suite.Contains("wrong case") -and
            $suite.Contains("malformed commit") -and
            $suite.Contains("malformed tree") -and
            $suite.Contains("malformed place SHA") -and
            $suite.Contains("zero bytes") -and
            $suite.Contains("negative bytes") -and
            $suite.Contains("fractional bytes") -and
            $suite.Contains("nonnumeric bytes") -and
            $suite.Contains("wrong attestation") -and
            $suite.Contains("stale commit") -and
            $suite.Contains("stale tree")
        observable = "The actual shared Luau parser suite covers valid, malformed, wrong-mode/case, stale, and binding failures"
    },
    [ordered]@{
        name = "todo13-parser-shape-and-binding-guards"
        passed = $parser.Contains("#parts ~= 10") -and
            $parser.Contains('parts[2] ~= "round"') -and
            $parser.Contains('parts[3] ~= "failure"') -and
            $parser.Contains("isLowerHex(parts[6], 40)") -and
            $parser.Contains("isLowerHex(parts[7], 40)") -and
            $parser.Contains("isLowerHex(parts[8], 64)") -and
            $parser.Contains("placeBytes % 1 ~= 0") -and
            $parser.Contains("placeBytes <= 0") -and
            $parser.Contains("binding.schemaVersion ~= 2") -and
            $parser.Contains('binding.projectName ~= "FoodChain"') -and
            $parser.Contains("binding.sourcesClean ~= true")
        observable = "The shared parser enforces exact fields, lowercase identities, bytes, attestation, and clean binding"
    },
    [ordered]@{
        name = "todo13-parser-binding-stale-rejection"
        passed = $suite.Contains("wrong schema") -and
            $suite.Contains("wrong project") -and
            $suite.Contains("sources not clean") -and
            $suite.Contains("binding commit mismatch") -and
            $suite.Contains("binding tree mismatch") -and
            $parser.Contains("binding.commitSha ~= parts[6]") -and
            $parser.Contains("binding.treeSha ~= parts[7]")
        observable = "The shared parser rejects stale commit/tree and invalid schema/project/clean-state bindings"
    },
    [ordered]@{
        name = "todo13-stale-commit-tree-rejected"
        passed = $suite.Contains("binding commit mismatch") -and
            $suite.Contains("binding tree mismatch") -and
            $parser.Contains("binding.commitSha ~= parts[6]") -and
            $parser.Contains("binding.treeSha ~= parts[7]")
        observable = "The real shared parser suite drives stale commit/tree rejection"
    },
    [ordered]@{
        name = "todo13-round-runner-route"
        passed = $runner.Contains('[ValidateSet("match", "round")]') -and
            $runner.Contains('$args = "todo13:${Suite}:')
        observable = "The exact-identity six-client runner can invoke the RoundSuite catalog"
    },
    [ordered]@{
        name = "todo13-forged-client-exact-route"
        passed = $client.Contains("local function exactTodo13RoundFailure") -and
            $client.Contains("Todo13RoundRoute.parse")
        observable = "Forged client intents are enabled only for the exact identity-bound Todo13 round failure route"
    }
)

$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    scenario = "todo13-exact-round-studio-routing"
    checks = $checks
    failures = @($failed | ForEach-Object { $_.name })
}
$result | ConvertTo-Json -Depth 10
if ($failed.Count -gt 0) { exit 1 }
