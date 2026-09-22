[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$servicePath = Join-Path $root "src/ServerScriptService/Services/CombatService.luau"
$service = Get-Content -LiteralPath $servicePath -Raw
$checks = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()
$fixturePath = Join-Path ([IO.Path]::GetTempPath()) "combat-attribute-boundary-$([guid]::NewGuid().ToString('N')).luau"

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
    if (-not $Passed) { $failures.Add($Name) }
}

function Write-Result([string]$Status, [object]$Execution) {
    $result = [ordered]@{
        schemaVersion = 2
        status = $Status
        suite = "combat-attribute-boundary"
        servicePath = $servicePath
        checks = @($checks)
        failures = @($failures)
        execution = $Execution
        capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
    }
    if ($ReportPath) {
        Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "COMBAT_BOUNDARY_REPORT_OUTSIDE_ROOT") -Depth 20
    }
    $result | ConvertTo-Json -Depth 20
}

$helperMatch = [regex]::Match(
    $service,
    '(?s)(local function isOwnedInstance\(instance: Instance\): boolean.*?end)\s*(?=local function countInstances\(\))'
)
$countMatch = [regex]::Match(
    $service,
    '(?s)(local function countInstances\(\): \(number, number\).*?return total, owned\s*end)'
)
$accountingStart = $service.IndexOf("local function countInstances()")
$accountingEnd = $service.IndexOf("local function modelUserIdForPlayer", $accountingStart)
$accounting = if ($accountingStart -ge 0 -and $accountingEnd -gt $accountingStart) {
    $service.Substring($accountingStart, $accountingEnd - $accountingStart)
} else {
    ""
}

Add-Check "production-helper-present" $helperMatch.Success "capability-safe OwnedBy helper is present in CombatService"
Add-Check "startup-count-uses-helper" ($countMatch.Success -and $countMatch.Value -match 'isOwnedInstance\(instance\)') "countInstances delegates ownership metric to the helper"
Add-Check "lifecycle-count-uses-helper" (
    ([regex]::Matches($accounting, 'if isOwnedInstance\(instance\) then').Count -eq 3) -and
    ($accounting -notmatch 'instance:GetAttribute\("OwnedBy"\)')
) "startup, DescendantAdded, and DescendantRemoving share the capability-safe ownership metric"

$execution = $null
try {
    if (-not $countMatch.Success) {
        throw "COMBAT_INSTANCE_COUNTER_MISSING"
    }
    $helperSource = if ($helperMatch.Success) { $helperMatch.Value } else { "" }
    $fixture = @"
$helperSource

$($countMatch.Value)

local function equal(actual, expected, label)
	if actual ~= expected then
		error(label .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
	end
end

local readableOwned = {
	GetAttribute = function(_, attribute)
		equal(attribute, "OwnedBy", "readable owned attribute")
		return "FoodChainCombatService"
	end,
}
local readableUnowned = {
	GetAttribute = function(_, attribute)
		equal(attribute, "OwnedBy", "readable unowned attribute")
		return nil
	end,
}
local restrictedLookup = setmetatable({}, {
	__index = function(_, key)
		if key == "GetAttribute" then
			error("RESTRICTED_ATTRIBUTE_LOOKUP")
		end
		return nil
	end,
})
local restrictedCall = {
	GetAttribute = function()
		error("RESTRICTED_ATTRIBUTE_CALL")
	end,
}

local descendants = { readableOwned, readableUnowned }
game = {
	GetDescendants = function()
		return descendants
	end,
}

local total, owned = countInstances()
equal(total, 2, "readable descendants remain in the total metric")
equal(owned, 1, "readable owned descendants remain in the owned metric")

for _, instance in { restrictedLookup, restrictedCall } do
	total += 1
	if isOwnedInstance(instance) then
		owned += 1
	end
end
equal(total, 4, "restricted additions remain in the total metric")
equal(owned, 1, "restricted additions do not change the owned metric")

for _, instance in { restrictedCall, restrictedLookup } do
	total -= 1
	if isOwnedInstance(instance) then
		owned -= 1
	end
end
equal(total, 2, "restricted removals restore the total metric")
equal(owned, 1, "restricted removals preserve the owned metric")

descendants = { readableOwned, readableUnowned, restrictedLookup, restrictedCall }
local countedTotal, countedOwned = countInstances()
equal(countedTotal, 4, "restricted descendants remain in startup total metric")
equal(countedOwned, 1, "restricted descendants remain unowned in startup owned metric")
print("COMBAT_ATTRIBUTE_METRICS_PASS baseline=2/1 added=4/1 removed=2/1 counted=4/1 restrictedLookup=handled restrictedCall=handled")
"@
    Set-Content -LiteralPath $fixturePath -Value $fixture -NoNewline
    $luau = (Get-Command luau -ErrorAction Stop).Source
    $execution = Invoke-FoodChainProcess -FileName $luau -Arguments @($fixturePath) -WorkingDirectory $root
    $expectedOutput = "COMBAT_ATTRIBUTE_METRICS_PASS baseline=2/1 added=4/1 removed=2/1 counted=4/1 restrictedLookup=handled restrictedCall=handled"
    Add-Check "production-count-preserves-readable-and-total-metrics" (
        $execution.exitCode -eq 0 -and $execution.stdout.Trim() -ceq $expectedOutput
    ) "exit=$($execution.exitCode) stdout=$($execution.stdout.Trim()) stderr=$($execution.stderr.Trim())"
} catch {
    $execution = [ordered]@{
        exitCode = 1
        stdout = ""
        stderr = $_.Exception.Message
    }
    Add-Check "production-count-preserves-readable-and-total-metrics" $false "error=$($_.Exception.Message)"
} finally {
    if (Test-Path -LiteralPath $fixturePath) { Remove-Item -LiteralPath $fixturePath -Force }
}

$status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
Write-Result -Status $status -Execution $execution
if ($status -cne "PASS") { exit 1 }
