[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/RoundService.luau") -Raw
$runner = Get-Content -LiteralPath (Join-Path $root "scripts/run-todo13-studio-qa.ps1") -Raw
$client = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo7RoundStudioClient.client.luau") -Raw

$commit = "0123456789abcdef0123456789abcdef01234567"
$tree = "89abcdef0123456789abcdef0123456789abcdef"
$placeSha = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
$placeBytes = 1065450
$validArgs = "todo13:round:failure:41004:studio-forged-intents-and-transition-drop-recover:${commit}:${tree}:${placeSha}:${placeBytes}:${commit}.${tree}.${placeSha}.${placeBytes}"

function Test-Todo13RoundRoute {
    param(
        [Parameter(Mandatory)][string]$RawArgs,
        [Parameter(Mandatory)][string]$BindingCommit,
        [Parameter(Mandatory)][string]$BindingTree
    )

    $parts = $RawArgs.Split(":")
    if ($parts.Count -ne 10 -or
        $parts[0] -cne "todo13" -or
        $parts[1] -cne "round" -or
        $parts[2] -cne "failure" -or
        ($parts[4] -cne "" -and $parts[4] -cne "studio-forged-intents-and-transition-drop-recover") -or
        $parts[5] -notmatch '^[0-9a-f]{40}$' -or
        $parts[6] -notmatch '^[0-9a-f]{40}$' -or
        $parts[7] -notmatch '^[0-9a-f]{64}$' -or
        $parts[8] -notmatch '^[0-9]+$' -or
        [long]$parts[8] -le 0 -or
        $parts[9] -cne "$($parts[5]).$($parts[6]).$($parts[7]).$($parts[8])" -or
        $BindingCommit -cne $parts[5] -or
        $BindingTree -cne $parts[6]) {
        return $false
    }
    return $true
}

$validAccepted = Test-Todo13RoundRoute -RawArgs $validArgs -BindingCommit $commit -BindingTree $tree
$nineFields = ($validArgs.Split(":")[0..8] -join ":")
$elevenFields = "${validArgs}:extra"
$wrongMode = $validArgs.Replace(":failure:", ":happy:")
$malformedSha = $validArgs.Replace($commit, "g123456789abcdef0123456789abcdef01234567")
$malformedBytes = $validArgs.Replace(":${placeBytes}:", ":1.5:")
$malformedAttestation = $validArgs.Replace(".${placeBytes}", ".${placeBytes}9")
$staleCommit = Test-Todo13RoundRoute -RawArgs $validArgs -BindingCommit ("f" * 40) -BindingTree $tree
$staleTree = Test-Todo13RoundRoute -RawArgs $validArgs -BindingCommit $commit -BindingTree ("e" * 40)

$checks = @(
    [ordered]@{
        name = "existing-round-routes-preserved"
        passed = $service.Contains('string.sub(rawArgs, 1, 6) ~= "todo7:"') -and
            $service.Contains('string.sub(rawArgs, 1, 16) ~= "todo9:inventory:"') -and
            $service.Contains('string.sub(rawArgs, 1, 7) ~= "todo10:"')
        observable = "Todo7, Todo9 inventory, and Todo10 Studio routes remain admitted"
    },
    [ordered]@{
        name = "todo13-valid-exact-10-field-route-accepted"
        passed = $validAccepted -and
            $service.Contains("local function exactTodo13RoundArgs") -and
            $service.Contains("#parts ~= 10") -and
            $service.Contains('parts[2] ~= "round"') -and
            $service.Contains('parts[3] ~= "failure"') -and
            $service.Contains('studio-forged-intents-and-transition-drop-recover')
        observable = "A valid exact 10-field Todo13 round failure route is accepted"
    },
    [ordered]@{
        name = "todo13-9-or-11-field-routes-rejected"
        passed = (-not (Test-Todo13RoundRoute -RawArgs $nineFields -BindingCommit $commit -BindingTree $tree)) -and
            (-not (Test-Todo13RoundRoute -RawArgs $elevenFields -BindingCommit $commit -BindingTree $tree))
        observable = "9-field and 11-field Todo13 routes are rejected"
    },
    [ordered]@{
        name = "todo13-wrong-mode-rejected"
        passed = -not (Test-Todo13RoundRoute -RawArgs $wrongMode -BindingCommit $commit -BindingTree $tree)
        observable = "Todo13 happy/match mode cannot enter the round failure route"
    },
    [ordered]@{
        name = "todo13-malformed-sha-bytes-attestation-rejected"
        passed = (-not (Test-Todo13RoundRoute -RawArgs $malformedSha -BindingCommit $commit -BindingTree $tree)) -and
            (-not (Test-Todo13RoundRoute -RawArgs $malformedBytes -BindingCommit $commit -BindingTree $tree)) -and
            (-not (Test-Todo13RoundRoute -RawArgs $malformedAttestation -BindingCommit $commit -BindingTree $tree)) -and
            $service.Contains('string.find(parts[8], "[^0-9a-f]")') -and
            $service.Contains("placeBytes % 1 ~= 0")
        observable = "Malformed SHA, non-integral bytes, and mismatched full attestation are rejected"
    },
    [ordered]@{
        name = "todo13-client-malformed-identities-rejected"
        passed = $client.Contains("local placeBytes = tonumber(parts[9])") -and
            $client.Contains("#parts[6] ~= 40") -and
            $client.Contains('string.find(parts[6], "[^0-9a-f]")') -and
            $client.Contains("#parts[7] ~= 40") -and
            $client.Contains('string.find(parts[7], "[^0-9a-f]")') -and
            $client.Contains("#parts[8] ~= 64") -and
            $client.Contains('string.find(parts[8], "[^0-9a-f]")') -and
            $client.Contains("placeBytes % 1 ~= 0") -and
            $client.Contains("placeBytes <= 0")
        observable = "The actual forged-intent client rejects malformed commit/tree/SHA/bytes identities"
    },
    [ordered]@{
        name = "todo13-stale-commit-tree-rejected"
        passed = (-not $staleCommit) -and (-not $staleTree) -and
            $service.Contains("bindingValue.commitSha == parts[6]") -and
            $service.Contains("bindingValue.treeSha == parts[7]") -and
            $service.Contains('table.concat({ parts[6], parts[7], parts[8], parts[9] }, ".")')
        observable = "Stale embedded commit/tree identities and incomplete attestation are rejected"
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
            $client.Contains("#parts ~= 10") -and
            $client.Contains("parts[10] ~= table.concat") -and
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
