[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/RoundService.luau") -Raw
$runner = Get-Content -LiteralPath (Join-Path $root "scripts/run-todo13-studio-qa.ps1") -Raw
$client = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo7RoundStudioClient.client.luau") -Raw

$checks = @(
    [ordered]@{
        name = "existing-round-routes-preserved"
        passed = $service.Contains('string.sub(rawArgs, 1, 6) ~= "todo7:"') -and
            $service.Contains('string.sub(rawArgs, 1, 16) ~= "todo9:inventory:"') -and
            $service.Contains('string.sub(rawArgs, 1, 7) ~= "todo10:"')
        observable = "Todo7, Todo9 inventory, and Todo10 Studio routes remain admitted"
    },
    [ordered]@{
        name = "todo13-exact-round-failure-route"
        passed = $service.Contains("local function exactTodo13RoundArgs") -and
            $service.Contains("#parts ~= 11") -and
            $service.Contains('parts[2] ~= "round"') -and
            $service.Contains('parts[3] ~= "failure"') -and
            $service.Contains('studio-forged-intents-and-transition-drop-recover')
        observable = "Todo13 admits only the round failure catalog or its exact Studio case"
    },
    [ordered]@{
        name = "todo13-stale-identity-rejected"
        passed = $service.Contains("bindingValue.commitSha == parts[6]") -and
            $service.Contains("bindingValue.treeSha == parts[7]") -and
            $service.Contains('table.concat({ parts[6], parts[7], parts[8], parts[9] }, ".")')
        observable = "Todo13 compares commit/tree to the embedded binding and validates the complete attestation"
    },
    [ordered]@{
        name = "todo13-malformed-or-wrong-mode-rejected"
        passed = $service.Contains("#parts ~= 11") -and
            $service.Contains('parts[3] ~= "failure"') -and
            $service.Contains('string.find(parts[8], "[^0-9a-f]")') -and
            $service.Contains("placeBytes % 1 ~= 0")
        observable = "Wrong-mode, wrong-length, malformed SHA, and non-integral byte identities are rejected"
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
            $client.Contains("#parts ~= 11") -and
            $client.Contains("bindingValue.commitSha == parts[6]") -and
            $client.Contains("bindingValue.treeSha == parts[7]")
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
