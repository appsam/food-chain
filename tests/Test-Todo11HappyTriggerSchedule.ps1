[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$catalog = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Config/Gadgets.luau") -Raw
$client = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo11GadgetStudioClient.client.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()

$armMatch = [regex]::Match($catalog, 'entry\("VineSnare",\s*0,\s*2700,\s*\{\s*armTicks\s*=\s*(\d+)')
if (-not $armMatch.Success) {
    $failures.Add('TODO11_VINE_ARM_TICKS_MISSING')
    $armTicks = 0
} else {
    $armTicks = [int]$armMatch.Groups[1].Value
}
$delayMatch = [regex]::Match($client, 'local HAPPY_SECOND_INTENT_DELAY_SECONDS\s*=\s*([0-9]+(?:\.[0-9]+)?)')
if (-not $delayMatch.Success) {
    $failures.Add('TODO11_HAPPY_SECOND_INTENT_DELAY_CONSTANT_MISSING')
    $delaySeconds = 0.0
} else {
    $delaySeconds = [double]$delayMatch.Groups[1].Value
}
if (-not $client.Contains('task.delay(HAPPY_SECOND_INTENT_DELAY_SECONDS, sendNext)', [StringComparison]::Ordinal)) {
    $failures.Add('TODO11_HAPPY_SECOND_INTENT_DELAY_NOT_USED')
}
$delayTicks = [int][Math]::Round($delaySeconds * 60)
if ($delayTicks -le $armTicks) {
    $failures.Add("TODO11_HAPPY_SECOND_INTENT_BEFORE_VINE_ARM:delayTicks=$delayTicks armTicks=$armTicks")
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    vineArmTicks = $armTicks
    secondIntentDelaySeconds = $delaySeconds
    secondIntentDelayTicks = $delayTicks
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO11_HAPPY_TRIGGER_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
