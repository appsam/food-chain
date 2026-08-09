[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Project.Common.ps1")

$root = Get-FoodChainRoot
$runner = Get-Content -LiteralPath (Join-Path $root "tests/TestRunner.server.luau") -Raw
$build = Get-Content -LiteralPath (Join-Path $root "scripts/build.ps1") -Raw
$wrapperPath = Join-Path $root "scripts/run-todo10-studio-qa.ps1"
$wrapper = Get-Content -LiteralPath $wrapperPath -Raw
$failures = [System.Collections.Generic.List[string]]::new()
foreach ($token in @(
    'BootstrapBuildBinding',
    'TODO10_BUILD_IDENTITY_MISSING',
    'TODO10_BUILD_COMMIT_MISMATCH',
    'TODO10_BUILD_TREE_MISMATCH',
    'TODO10_BUILD_PLACE_SHA_MISMATCH',
    'TODO10_BUILD_PLACE_BYTES_MISMATCH'
)) {
    if (-not $runner.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_RUNTIME_IDENTITY_GATE_MISSING:$token")
    }
}
foreach ($token in @('git', 'rev-parse', 'HEAD^{tree}', 'BootstrapBuildBinding.luau', 'treeSha')) {
    if (-not $build.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_BUILD_BINDING_GENERATION_MISSING:$token")
    }
}
foreach ($token in @(
    'Get-FoodChainSha256 -Path $placePath',
    'FoodChainExpectedPlaceSha256',
    'FoodChainExpectedPlaceBytes',
    'TODO10_BUILD_COMMIT_MISMATCH',
    'TODO10_BUILD_TREE_MISMATCH',
    'TODO10_BUILD_PLACE_SHA_MISMATCH',
    'TODO10_BUILD_PLACE_BYTES_MISMATCH',
    'ExecuteMultiplayerTestAsync(4,',
    'testArgs.Length -gt 1024'
)) {
    if (-not $wrapper.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_EXACT_ARTIFACT_WRAPPER_MISSING:$token")
    }
}
$pwsh = Get-FoodChainPowerShellPath
$actualCommit = (& git -C $root rev-parse HEAD).Trim()
$actualTree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$actualBytes = (Get-Item -LiteralPath (Join-Path $root "build/food-chain.rbxlx") -Force).Length
$negativeCases = @(
    @{ name = "commit"; marker = "TODO10_BUILD_COMMIT_MISMATCH"; arguments = @("-ExpectedCommit", ("0" * 40)) },
    @{ name = "tree"; marker = "TODO10_BUILD_TREE_MISMATCH"; arguments = @("-ExpectedCommit", $actualCommit, "-ExpectedTree", ("0" * 40)) },
    @{ name = "place-sha"; marker = "TODO10_BUILD_PLACE_SHA_MISMATCH"; arguments = @("-ExpectedCommit", $actualCommit, "-ExpectedTree", $actualTree, "-ExpectedPlaceSha256", ("0" * 64)) },
    @{ name = "place-bytes"; marker = "TODO10_BUILD_PLACE_BYTES_MISMATCH"; arguments = @("-ExpectedCommit", $actualCommit, "-ExpectedTree", $actualTree, "-ExpectedPlaceBytes", ($actualBytes + 1)) }
)
$negativeResults = [System.Collections.Generic.List[object]]::new()
foreach ($case in $negativeCases) {
    $arguments = @("-NoLogo", "-NoProfile", "-File", $wrapperPath, "-Mode", "happy", "-IdentityOnly") + $case.arguments
    $negative = Invoke-FoodChainProcess -FileName $pwsh -Arguments $arguments -WorkingDirectory $root -TimeoutSeconds 20
    $output = $negative.stderr + $negative.stdout
    $passed = $negative.exitCode -ne 0 -and $output.Contains($case.marker, [StringComparison]::Ordinal)
    $negativeResults.Add([ordered]@{ name = $case.name; passed = $passed; expectedMarker = $case.marker; exitCode = $negative.exitCode })
    if (-not $passed) {
        $failures.Add("TODO10_STALE_IDENTITY_NEGATIVE_DID_NOT_FAIL_CLOSED:$($case.name)")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    negativeCases = @($negativeResults)
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO10_IDENTITY_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
