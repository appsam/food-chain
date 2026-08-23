[CmdletBinding()]
param(
    [ValidateSet("pin", "red", "happy", "failure")][string]$Mode = "happy",
    [int]$Seed = 7302018,
    [string]$ReportPath = ".omo/evidence/todo18-ui-green/ui-$Mode.json",
    [ValidateRange(10, 120)][int]$TimeoutSeconds = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$reportPath = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO18_UI_REPORT_OUTSIDE_ROOT"
$startedAt = [DateTimeOffset]::UtcNow
$bundlePath = Join-Path $root (".tmp/todo18-ui-" + [Guid]::NewGuid().ToString("N") + ".luau")
$raw = ""
$exitCode = 1
$results = @()

function Get-Todo18UiBody([string]$Path, [hashtable]$Replace) {
    $body = (Get-Content -LiteralPath (Join-Path $root $Path) -Raw).Replace("--!strict`n", "").Replace("export type ", "type ")
    foreach ($entry in $Replace.GetEnumerator()) { $body = $body.Replace([string]$entry.Key, [string]$entry.Value) }
    return $body
}

try {
    if ($Mode -eq "pin") {
        $config = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Config/ExternalIds.luau") -Raw
        $modal = Get-Content -LiteralPath (Join-Path $root "src/StarterGui/App/ModalView.luau") -Raw
        $allDisabled = ([regex]::Matches($config, "(?m)^\s*Enabled = false")).Count -eq 1 -and ([regex]::Matches($config, "(?m)^\s*PromptEnabled = false")).Count -eq 1 -and ([regex]::Matches($config, "(?m)^\s*PurchaseUiEnabled = false")).Count -eq 1 -and ([regex]::Matches($config, 'disabled\("[A-Za-z0-9]+"\)')).Count -eq 4
        $defaultDisabledShop = $modal.Contains('"modal.shop.disabled"') -and $modal.Contains("PurchasePresentation.resolve(ExternalIds.Products, preview.purchase)")
        $pinPassed = $allDisabled -and $defaultDisabledShop
        $results += [ordered]@{ class = "pin"; test = "disabled-commerce-default-renders-zero-prompt-cards"; status = if ($pinPassed) { "PASS" } else { "FAIL" }; observable = "disabledProducts=4 resolverConsumer=$defaultDisabledShop expectedVisibleRows=0" }
        $exitCode = if ($pinPassed) { 0 } else { 1 }
    } elseif ($Mode -eq "red" -and -not (Test-Path -LiteralPath (Join-Path $root "src/StarterGui/App/PurchasePresentation.luau"))) {
        $results += [ordered]@{ class = "red"; test = "approved-stock-presentation-consumer-is-absent"; status = "EXPECTED_RED"; observable = "UI_IMPLEMENTATION_ABSENT:PurchasePresentation" }
        $raw = "UI_IMPLEMENTATION_ABSENT:PurchasePresentation"
        $exitCode = 1
    } else {
        $presentation = Get-Todo18UiBody "src/StarterGui/App/PurchasePresentation.luau" @{}
        $suite = Get-Todo18UiBody "tests/integration/PurchaseUiSuite.luau" @{
            'local StarterGui = game:GetService("StarterGui")' = ''
            'local ModalView = require(StarterGui.App.ModalView)' = 'local ModalView = {}'
            'local PurchasePresentation = require(StarterGui.App.PurchasePresentation)' = 'local PurchasePresentation = Todo18PurchasePresentation'
        }
        $class = if ($Mode -eq "failure") { "failure" } else { "happy" }
        $bundle = @"
local Todo18PurchasePresentation = (function() $presentation end)()
local PurchaseUiSuite = (function() $suite end)()
local function serialize(value)
    if type(value) ~= "table" then return tostring(value) end
    local keys, rows = {}, {}
    for key in pairs(value) do table.insert(keys, key) end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do table.insert(rows, tostring(key) .. "=" .. serialize(value[key])) end
    return "{" .. table.concat(rows, ",") .. "}"
end
local passed = 0
for _, testCase in ipairs(PurchaseUiSuite.tests) do
    if testCase.class == "$class" and testCase.runtime ~= "studio" then
        local ok, observable = pcall(testCase.run, $Seed)
        if not ok then error("TODO18_UI_TEST_FAILED:" .. testCase.name .. ":" .. tostring(observable)) end
        passed += 1
        print("TODO18_UI_CASE_OK|" .. testCase.class .. "|" .. testCase.name .. "|" .. serialize(observable))
    end
end
print("FOOD_CHAIN_TESTS_OK|todo18-ui|$class|" .. tostring(passed))
"@
        [IO.File]::WriteAllText($bundlePath, $bundle, [Text.UTF8Encoding]::new($false))
        $process = Invoke-FoodChainProcess -FileName (Get-Command luau -ErrorAction Stop).Source -Arguments @($bundlePath) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
        $raw = ($process.stdout + "`n" + $process.stderr).Trim()
        $exitCode = $process.exitCode
        if ($process.timedOut -or $exitCode -ne 0) { throw "TODO18_UI_LUAU_FAILED:$raw" }
        foreach ($line in ($raw -split "`r?`n")) {
            if ($line -like "TODO18_UI_CASE_OK|*") {
                $parts = $line.Split('|', 4)
                $results += [ordered]@{ class = $parts[1]; test = $parts[2]; status = "PASS"; observable = $parts[3] }
            }
        }
        if ($results.Count -eq 0 -or $raw -notmatch "FOOD_CHAIN_TESTS_OK\|todo18-ui\|$class") { throw "TODO18_UI_PARSED_SUCCESS_MISSING" }
    }
} catch {
    $exitCode = 1
    $failure = $_.Exception.Message
    $raw = if ($raw) { "$raw`n$failure" } else { $failure }
} finally {
    if (Test-Path -LiteralPath $bundlePath) { Remove-Item -LiteralPath $bundlePath -Force }
}

$expectedRed = $Mode -eq "red" -and $exitCode -ne 0 -and $raw.Contains("UI_IMPLEMENTATION_ABSENT:PurchasePresentation")
$status = if ($Mode -eq "red") { if ($expectedRed) { "EXPECTED_RED" } else { "INVALID_RED" } } elseif ($exitCode -eq 0) { "PASS" } else { "FAIL" }
$report = [ordered]@{
    schemaVersion = 1
    status = $status
    suite = "todo18-ui"
    mode = $Mode
    seed = $Seed
    command = "./.tools/pwsh/pwsh -NoProfile -File scripts/run-todo18-ui-qa.ps1 -Mode $Mode -Seed $Seed"
    commitSha = (& git -C $root rev-parse HEAD).Trim()
    treeSha = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    runtime = "luau-cli"
    testResult = [ordered]@{ status = if ($status -eq "PASS") { "FOOD_CHAIN_TESTS_OK" } else { $status }; passed = $results.Count; results = $results; raw = $raw }
    cleanup = [ordered]@{ temporaryBundleRemoved = -not (Test-Path -LiteralPath $bundlePath); processesStarted = if ($Mode -in @("happy", "failure")) { 1 } else { 0 }; remaining = @() }
    startedAt = $startedAt.ToString("o")
    capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
Write-FoodChainJson -Value $report -Path $reportPath -Depth 40
$report | ConvertTo-Json -Depth 40
if ($status -notin @("PASS", "EXPECTED_RED")) { exit 1 }
