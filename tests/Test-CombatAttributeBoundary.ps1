[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$servicePath = Join-Path $root "src/ServerScriptService/Services/CombatService.luau"
$service = Get-Content -LiteralPath $servicePath -Raw
$accountingStart = $service.IndexOf("local function countInstances()")
$accountingEnd = $service.IndexOf("local function modelUserIdForPlayer", $accountingStart)
$accounting = $service.Substring($accountingStart, $accountingEnd - $accountingStart)
$countEnd = $service.IndexOf("return total, owned", $accountingStart)
$count = $service.Substring($accountingStart, $countEnd - $accountingStart)
$addedStart = $service.IndexOf("game.DescendantAdded:Connect", $accountingStart)
$addedEnd = $service.IndexOf("game.DescendantRemoving:Connect", $addedStart)
$added = $service.Substring($addedStart, $addedEnd - $addedStart)
$removingStart = $addedEnd
$removingEnd = $service.IndexOf("local function modelUserIdForPlayer", $removingStart)
$removing = $service.Substring($removingStart, $removingEnd - $removingStart)
$checks = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
    if (-not $Passed) { $failures.Add($Name) }
}

$getAttributeCall = 'instance:GetAttribute\("OwnedBy"\) ~= nil'
$silentSuppression = $accounting -match 'pcall\(function\(.*?GetAttribute'
$startupPath = $count -match $getAttributeCall
$addedPath = $added -match $getAttributeCall
$removingPath = $removing -match $getAttributeCall

Add-Check "invalid-descendant-error-propagates" (-not $silentSuppression) "GetAttribute errors are not converted to an unowned result"
Add-Check "startup-count-uses-direct-attribute" $startupPath "startup descendant accounting calls GetAttribute directly"
Add-Check "added-count-uses-direct-attribute" $addedPath "DescendantAdded accounting calls GetAttribute directly"
Add-Check "removing-count-uses-direct-attribute" $removingPath "DescendantRemoving accounting calls GetAttribute directly"

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    suite = "combat-attribute-boundary"
    servicePath = $servicePath
    checks = @($checks)
    failures = @($failures)
    capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "COMBAT_BOUNDARY_REPORT_OUTSIDE_ROOT") -Depth 20
}
$result | ConvertTo-Json -Depth 20
if ($result.status -cne "PASS") { exit 1 }
